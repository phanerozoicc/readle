import Foundation
import Testing
@testable import ReadleModel

private struct WorkflowClock: AppClock, Sendable {
    let now: Date
    var uptime: TimeInterval { 1_000 }
}

@MainActor
private final class WorkflowSpeech: Speaking {
    var accent = SpeechAccent.british
    var speed = 1.0
    private var continuation: AsyncStream<SpeechEvent>.Continuation?
    var spokenTexts: [String] = []

    func speak(_ text: String, from offset: Int) -> AsyncStream<SpeechEvent> {
        spokenTexts.append(text)
        return AsyncStream { continuation in self.continuation = continuation }
    }

    func speak(_ text: String, voice: VoiceLocale, rate: SpeechSpeed) async throws {}
    func pause() {}
    func resume() {}

    func stop() {
        continuation?.yield(.didCancel)
        continuation?.finish()
        continuation = nil
    }

    func finishPlayback() {
        continuation?.yield(.didFinish)
        continuation?.finish()
        continuation = nil
    }
}

@MainActor
private final class WorkflowTranscriber: Transcribing {
    let isAvailable = true
    var onTranscriptChange: (@MainActor (String) -> Void)?
    let result: TranscriptionResult
    var authorizationRequests = 0

    init(result: TranscriptionResult) {
        self.result = result
    }

    func requestAuthorization() async -> Bool {
        authorizationRequests += 1
        return true
    }

    func recordAndTranscribe() async throws -> TranscriptionResult {
        onTranscriptChange?(result.text)
        return result
    }

    func stop() {}
}
private struct WorkflowLLM: LLMService {
    var modelTag: String { "test/local" }

    func breakdown(sentence: String) async throws -> SentenceBreakdown { throw URLError(.unsupportedURL) }
    func translation(of sentence: String) async throws -> String { throw URLError(.unsupportedURL) }
    func memoryAid(for word: String, senses: [String], sentence: String) async throws -> MnemonicOutput { throw URLError(.unsupportedURL) }
    func rewrite(text: String, level: ReaderLevel, vocabulary: ArticleRewriteRequest.VocabularyLimit) async throws -> RewrittenText {
        RewrittenText(text: "A simple story.", keptWords: [])
    }
    func followUp(_ question: String, about sentence: String, breakdown: SentenceBreakdown, dictionarySenses: [WordSenses]) async throws -> String {
        throw URLError(.unsupportedURL)
    }
    func feedback(on request: ReadingFeedbackRequest) async throws -> FeedbackOutput {
        FeedbackOutput(summary: "你讲出了文章的主要内容。", corrections: [], encouragement: "继续练习。")
    }
}

private struct WorkflowDictionary: DictionaryService {
    var entryCount: Int { 2 }

    func lookup(_ word: String) async throws -> DictionaryMatch? { nil }
    func lookupPhrase(_ phrase: String) async throws -> DictionaryMatch? { nil }

    func words(ranked range: ClosedRange<Int>, limit: Int) async throws -> [WordEntry] {
        (0..<min(limit, range.count)).map { offset in
            WordEntry(headword: "word\(range.lowerBound + offset)", phonetic: nil, senses: [], frequencyRank: range.lowerBound + offset)
        }
    }

    func lookup(_ token: TaggedToken) -> WordLookup? { nil }
    func phrase(at index: Int, in tokens: [TaggedToken]) -> PhraseMatch? { nil }
    func inflectedForms(of word: String) -> [String] { [] }
}

private struct WorkflowSources: SourceFetching, Sendable {
    let articleURL: URL
    let feedURL: URL
    let fetchedArticle: FetchedArticle
    let fetchedFeed: FetchedFeed

    func fetchArticle(at url: URL) async throws -> FetchedArticle {
        guard url == articleURL else { throw URLError(.fileDoesNotExist) }
        return fetchedArticle
    }

    func fetchFeed(at url: URL) async throws -> FetchedFeed {
        guard url == feedURL else { throw URLError(.fileDoesNotExist) }
        return fetchedFeed
    }
}

@MainActor
private func makeWorkflowModel(
    sources: any SourceFetching = SourceFetcher(),
    dictionary: (any DictionaryService)? = nil,
    makeModel: @escaping LLMServiceFactory = LLMBackend.factory,
    speech: (any Speaking)? = nil,
    transcription: (any Transcribing)? = nil,
    suite: String = "ReadleModelWorkflow.\(UUID().uuidString)"
) throws -> (ReadleAppModel, UserDefaults, String) {
    let defaults = UserDefaults(suiteName: suite)!
    if defaults.object(forKey: "backend.baseURL") == nil {
        LLMBackendConfiguration(baseURL: URL(string: "http://127.0.0.1:3425/v1")!, model: "test", isEnabled: false).save(to: defaults)
    }
    let path = FileManager.default.temporaryDirectory
        .appendingPathComponent("ReadleModelWorkflow-\(UUID().uuidString)")
        .appendingPathExtension("sqlite").path
    let services = AppServices(
        store: try ReadleStore(path: path), dictionary: dictionary, makeModel: makeModel,
        speech: speech ?? SpeechService(), transcription: transcription, sources: sources,
        secrets: SecretStore(service: suite), defaults: defaults,
        clock: WorkflowClock(now: Date(timeIntervalSince1970: 1_700_000_000)), calendar: .current
    )
    return (ReadleAppModel(services: services), defaults, path)
}

struct AppWorkflowTests {
    @Test @MainActor func startSeedsCatalogAndIsIdempotent() async throws {
        let (model, defaults, path) = try makeWorkflowModel()
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }

        await model.start()
        let first = model.articles
        #expect(model.isStarted)
        #expect(!first.isEmpty)
        #expect(model.dailyPlan != nil)
        #expect(model.learningPath != nil)
        await model.start()
        #expect(model.articles.map(\.id) == first.map(\.id))
        #expect(model.articles.count == first.count)
    }

    @Test @MainActor func importingTextCreatesAssessmentAndPersistsArticle() async throws {
        let (model, defaults, path) = try makeWorkflowModel()
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }

        let first = try await model.importText("Imported title\n\nA short sentence for reading.")
        #expect(first.article.source == .imported)
        #expect(first.article.title == "Imported title")
        #expect(first.article.text.contains("A short sentence"))
        #expect(model.lastImport?.article.id == first.article.id)

        let duplicate = try await model.importText("Imported title\n\nA short sentence for reading.")
        #expect(duplicate.isDuplicate)
        let stored = try await model.store.articles.list(source: .imported, includingArchived: true)
        #expect(stored.count == 1)
    }

    @Test @MainActor func openingImportedArticlePreparesTextAndSelectionAddsReviewCard() async throws {
        let (model, defaults, path) = try makeWorkflowModel()
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }

        let assessment = try await model.importText("Reading lesson\n\nBright birds travel.")
        await model.openArticle(assessment.article.id)
        await model.selectSentence(0)
        #expect(model.sentencePanel?.status == .unavailable)
        let prepared = try #require(model.prepared)
        #expect(model.currentArticle?.id == assessment.article.id)
        #expect(!prepared.sentences.isEmpty)
        let firstWordIndex = prepared.tokens.firstIndex { $0.isWord }
        let index = try #require(firstWordIndex)
        await model.selectToken(index)
        #expect(model.selection == .token(index))
        let panel = try #require(model.wordPanel)
        #expect(panel.active.key == prepared.tokens[index].headword)
        await model.addToReview()
        let cards = try await model.store.reviews.all()
        #expect(cards.count == 1)
        #expect(cards[0].key == panel.active.key)
        #expect(cards[0].articleID == assessment.article.id)
    }

    @Test @MainActor func reviewRevealGradeAndCompletionPersistLearningOutcome() async throws {
        let (model, defaults, path) = try makeWorkflowModel()
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }

        let now = model.now
        let card = try await model.store.reviews.addCard(kind: .word, key: "travel", sentence: "Birds travel far.", articleID: nil, at: now)
        await model.startReview()
        let initial = try #require(model.review)
        #expect(initial.current?.id == card.id)
        #expect(!initial.isRevealed)
        model.revealAnswer()
        #expect(model.review?.isRevealed == true)
        await model.grade(.good)
        #expect(model.review?.isFinished == true)
        #expect(model.review?.answered == 1)
        let graded = try #require((try await model.store.reviews.all()).first)
        #expect(graded.lastGrade == .good)
        #expect(graded.firstStudiedAt != nil)
    }

    @Test @MainActor func savingSelectedSentenceCreatesAudibleSentenceReviewAndFinishes() async throws {
        let speech = WorkflowSpeech()
        let (model, defaults, path) = try makeWorkflowModel(speech: speech)
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }
        let source = "Bright birds travel beyond the quiet hills."
        let translation = "明亮的鸟儿飞过安静的山丘。"
        let assessment = try await model.importText("Sentence review\n\n\(source)")
        await model.openArticle(assessment.article.id)
        await model.selectSentence(0)
        let panel = try #require(model.sentencePanel)
        #expect(panel.sentence == source)
        _ = try await model.store.breakdowns.save(
            SentenceBreakdown(
                sentence: source, skeleton: [], pattern: nil, patternExplanation: "", modifiers: [], tense: nil,
                voice: .active, tenseVoiceExplanation: "", translation: translation, explanation: "", tips: [],
                modelTag: model.modelTag
            ), at: model.now
        )

        await model.addCurrentSentenceToReview()
        #expect(model.toast == "已加入句子复习")
        await model.addCurrentSentenceToReview()
        let cards = try await model.store.reviews.all()
        #expect(cards.count == 1)
        #expect(cards[0].kind == .sentence)
        #expect(cards[0].key == source)
        #expect(cards[0].sourceSentence == source)
        #expect(cards[0].articleID == assessment.article.id)

        await model.startReview()
        let item = try #require(model.review?.current)
        #expect(item.kind == .sentence)
        #expect(item.form == .listening)
        #expect(item.key == source)
        #expect(item.answer == source)
        #expect(item.prompt.isEmpty)
        #expect(item.translation == translation)
        #expect(speech.spokenTexts == [source])
        model.revealAnswer()
        await model.grade(.good)
        let summary = try #require(model.review?.summary)
        #expect(summary.itemKinds == [.sentence])
        #expect(summary.reviewed == 1)
        #expect(model.review?.isFinished == true)
        #expect(model.toast == "复习完成：1 个项目")
    }

    @Test @MainActor func feedRefreshAndHeadlineOpenSavesNewsArticle() async throws {
        let articleURL = URL(string: "https://example.test/story")!
        let feedURL = URL(string: "https://example.test/feed.xml")!
        let sources = WorkflowSources(
            articleURL: articleURL, feedURL: feedURL,
            fetchedArticle: FetchedArticle(title: "Headline story", subtitle: nil, author: "Author", url: articleURL, publishedAt: nil, text: "A useful news story."),
            fetchedFeed: FetchedFeed(title: "Example feed", items: [FetchedFeedItem(title: "Headline", url: articleURL, publishedAt: nil)])
        )
        let (model, defaults, path) = try makeWorkflowModel(sources: sources)
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }

        await model.addFeed(url: feedURL)
        #expect(model.feeds.count == 1)
        await model.refreshFeeds()
        #expect(model.lastFeedRefresh?.newHeadlines == 1)
        let headline = try #require(model.newsInbox.first)
        #expect(headline.title == "Headline")
        await model.openHeadline(headline)
        #expect(model.currentArticle?.source == .news)
        #expect(model.currentArticle?.title == "Headline story")
        #expect(model.savedHeadlineURLs.contains(articleURL.absoluteString))
        let feed = try #require(model.feeds.first)
        await model.setFeed(feed, isEnabled: false)
        #expect(model.feeds.first?.isEnabled == false)
        await model.removeFeed(feed)
        #expect(model.feeds.isEmpty)
    }

    @Test @MainActor func settingsUpdateIsImmediateAndBackendPersistsAcrossModelInstances() async throws {
        let suite = "ReadleModelWorkflowPersistence.\(UUID().uuidString)"
        let (model, defaults, path) = try makeWorkflowModel(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(atPath: path) }

        var settings = model.settings
        settings.dailyArticleEnabled = false
        model.updateSettings(settings)
        #expect(model.settings.dailyArticleEnabled == false)
        let backend = LLMBackendConfiguration(baseURL: URL(string: "http://localhost:9999/v1")!, model: "test-model", isEnabled: false)
        try model.updateBackend(backend, apiKey: nil)
        #expect(model.backend == backend)
        let (reloaded, _, _) = try makeWorkflowModel(suite: suite)
        #expect(reloaded.backend == backend)
        #expect(defaults.string(forKey: "backend.model") == "test-model")
    }

    @Test @MainActor func dictationChecksCorrectAndWrongAnswersThenFinishes() async throws {
        let speech = WorkflowSpeech()
        let (model, defaults, path) = try makeWorkflowModel(speech: speech)
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }

        let assessment = try await model.importText("Dictation\n\nZebras travel north swiftly. Turtles remain nearby.")
        await model.openArticle(assessment.article.id)
        await model.startDictation()
        let session = try #require(model.dictation)
        #expect(session.item.sentence == "Zebras travel north swiftly.")
        #expect(session.item.prompt.contains("____"))
        model.typeDictation("  \(session.item.answer.uppercased())  ")
        model.checkDictation()
        #expect(model.dictation?.verdict == .correct)
        await model.nextDictation()
        let second = try #require(model.dictation)
        #expect(second.done == 1)
        #expect(second.correct == 1)
        model.typeDictation("not the answer")
        model.checkDictation()
        #expect(model.dictation?.verdict == .wrong)
        await model.nextDictation()
        #expect(model.dictation == nil)
        #expect(model.toast == "这篇的听写练完了")
    }

    @Test @MainActor func shadowingCanStartRecordingAndCompareTheRecognizedSentence() async throws {
        let speech = WorkflowSpeech()
        let transcription = WorkflowTranscriber(result: TranscriptionResult(text: "zebras travel north", duration: 1.2))
        let (model, defaults, path) = try makeWorkflowModel(speech: speech, transcription: transcription)
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }

        model.startShadowing(sentence: "Zebras travel north.")
        #expect(model.shadowing?.status == .playing)
        speech.finishPlayback()
        for _ in 0..<10 where model.shadowing?.status != .ready { await Task.yield() }
        #expect(model.shadowing?.status == .ready)
        await model.recordShadowing()
        guard case .compared(let result)? = model.shadowing?.status else {
            Issue.record("Recording should finish with a sentence comparison")
            return
        }
        #expect(transcription.authorizationRequests == 1)
        #expect(result.matchedWords == 3)
        #expect(result.totalWords == 3)
        #expect(result.missing.isEmpty)
        #expect(result.extra.isEmpty)
    }

    @Test @MainActor func passingGrammarExercisePersistsVisibleProgress() async throws {
        let (model, defaults, path) = try makeWorkflowModel()
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }
        let node = try #require(GrammarMap.nodes.first)

        await model.passGrammarExercise(node)

        #expect(model.grammarProgress.state(of: node) == .practiced)
        #expect(model.grammarProgress.litCount == 1)
        let stored = try await model.store.grammar.progress()
        #expect(stored.first(where: { $0.nodeID == node.id })?.state == GrammarProgressState.practiced)
    }

    @Test @MainActor func rewriteRequiresConfirmationAndOutputFeedbackUsesModel() async throws {
        let (model, defaults, path) = try makeWorkflowModel(makeModel: { _, _ in WorkflowLLM() })
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }
        let assessment = try await model.importText("Simple story\n\nA curious bird learns a new thing.")
        await model.openArticle(assessment.article.id)
        try model.updateBackend(
            LLMBackendConfiguration(baseURL: URL(string: "http://localhost:9999/v1")!, model: "test", isEnabled: true),
            apiKey: nil
        )

        model.requestRewrite()
        #expect(model.rewrite?.phase == .awaitingConfirmation)
        #expect(model.currentArticle?.rewrite == nil)
        model.cancelRewrite()
        #expect(model.rewrite == nil)
        #expect(model.currentArticle?.rewrite == nil)

        model.requestRewrite()
        await model.confirmRewrite()
        #expect(model.currentArticle?.rewrite?.text == "A simple story.")
        #expect(model.variant == .rewritten)
        await model.finishReading()
        await model.submitOutput(retelling: "鸟学到了一件事。", sentences: [])
        #expect(model.outputFeedback?.summary == "你讲出了文章的主要内容。")
        #expect(model.outputFeedback?.encouragement == "继续练习。")
    }

    @Test @MainActor func placementEndsAfterFiveUnknownAnswersAndPersistsEstimate() async throws {
        let dictionary = WorkflowDictionary()
        let (model, defaults, path) = try makeWorkflowModel(dictionary: dictionary)
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }

        await model.startPlacement()
        #expect(model.placement?.word == "word1")
        for expected in 2...5 {
            await model.answerPlacement(known: false)
            if expected < 5 { #expect(model.placement?.word == "word\(expected)") }
        }
        await model.answerPlacement(known: false)
        #expect(model.placement?.test.askedCount == 5)
        #expect(model.placement?.isFinished == true)
        let estimate = try #require(await model.completePlacement())
        #expect(estimate.testedCount == 5)
        #expect(estimate.knownCount == 0)
        #expect(model.placement == nil)
        #expect(try await model.store.vocabulary.latest() == estimate)
    }

    @Test @MainActor func markingSelectedWordKnownPersistsMasteredState() async throws {
        let (model, defaults, path) = try makeWorkflowModel()
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }
        let assessment = try await model.importText("Known word\n\nBright birds travel.")
        await model.openArticle(assessment.article.id)
        let prepared = try #require(model.prepared)
        let index = try #require(prepared.tokens.firstIndex { $0.isWord })
        await model.selectToken(index)
        let headword = try #require(model.wordPanel).active.key

        await model.markKnown()

        #expect(try await model.store.words.record(for: headword)?.state == .mastered)
        #expect(model.toast == "记住了，以后不再标色")
    }

    @Test @MainActor func savingOwnMnemonicTrimsAndPersistsLearnerOverride() async throws {
        let (model, defaults, path) = try makeWorkflowModel()
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }
        let assessment = try await model.importText("Memory tip\n\nBright birds travel.")
        await model.openArticle(assessment.article.id)
        let prepared = try #require(model.prepared)
        let index = try #require(prepared.tokens.firstIndex { $0.isWord })
        await model.selectToken(index)
        let word = prepared.tokens[index].headword

        await model.saveOwnMnemonic("   Bright birds travel together.   ")

        let saved = try #require(try await model.store.mnemonics.mnemonic(for: word, kind: .tip))
        #expect(saved.text == "Bright birds travel together.")
        #expect(saved.source == .user)
        #expect(model.wordPanel?.word.memoryAid?.tip?.text == saved.text)
    }

    @Test @MainActor func finishingOpenedArticleMarksItReadAndBuildsSummary() async throws {
        let (model, defaults, path) = try makeWorkflowModel()
        defer { defaults.removePersistentDomain(forName: defaults.description); try? FileManager.default.removeItem(atPath: path) }

        let assessment = try await model.importText("Finish me\n\nLearners read this sentence.")
        await model.openArticle(assessment.article.id)
        await model.finishReading()
        #expect(model.currentArticle?.readAt != nil)
        #expect(model.readingSummary?.articleID == assessment.article.id)
        #expect(model.readingSummary?.title == "Finish me")
    }
}
