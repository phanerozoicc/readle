import Foundation
import Observation
import ReadleCore
import ReadleDictionary
import ReadleLLM
import ReadleScheduler
import ReadleSources
import ReadleSpeech

@_exported import ReadleCore
@_exported import ReadleScheduler
@_exported import ReadleLLM
@_exported import ReadleDictionary
@_exported import ReadleSpeech
@_exported import ReadleSources

/// Accumulates study time per activity and hands out whole minutes as they are earned.
struct StudyTimer {
    private(set) var activity: StudyActivity?
    private var startedAt: TimeInterval?
    private var remainders: [StudyActivity: TimeInterval] = [:]

    /// Starts timing `new` and returns the whole minutes the activity that ended has earned since the last switch.
    mutating func transition(to new: StudyActivity?, uptime: TimeInterval) -> [(activity: StudyActivity, minutes: Int)] {
        var logs: [(activity: StudyActivity, minutes: Int)] = []
        if let activity, let startedAt, uptime > startedAt {
            logs += accrue(activity, uptime - startedAt)
        }
        activity = new
        startedAt = new == nil ? nil : uptime
        return logs
    }

    private mutating func accrue(_ activity: StudyActivity, _ seconds: TimeInterval) -> [(activity: StudyActivity, minutes: Int)] {
        remainders[activity, default: 0] += seconds
        let minutes = Int(remainders[activity]! / 60)
        remainders[activity]! -= Double(minutes) * 60
        return minutes > 0 ? [(activity, minutes)] : []
    }
}

/// The one owner of app state. Screens read its properties and call its methods; services and the store stay behind it.
@MainActor
@Observable
public final class ReadleAppModel {
    static let catalogModelTag = "catalog"
    private static let readingSizeKey = "readingSizePoints"

    // MARK: Services

    let services: AppServices
    let store: ReadleStore
    /// The dictionary, once opened.
    var dictionary: (any DictionaryService)?
    @ObservationIgnored var model: (any LLMService)?
    @ObservationIgnored var scheduler = FSRSScheduler()
    @ObservationIgnored var listeningTask: Task<Void, Never>?
    @ObservationIgnored var rewriteTask: Task<Void, Never>?
    @ObservationIgnored var studyLogTask: Task<Void, Never>?
    @ObservationIgnored var studyTimer = StudyTimer()
    @ObservationIgnored var activityBeforeBackground: StudyActivity?
    @ObservationIgnored var phraseCardKeys: Set<String> = []
    /// Automatic generation tries a failed word once per launch. The manual button can still retry it.
    @ObservationIgnored var failedMnemonicWords: Set<String> = []
    @ObservationIgnored var widgetCards: [KnowledgeCard] = []
    @ObservationIgnored var widgetCardIndex = 0
    @ObservationIgnored var selectionGeneration = 0
    @ObservationIgnored var dictationUsedSentences: Set<Int> = []

    var now: Date { services.clock.now }
    var calendar: Calendar { services.calendar }
    var modelTag: String { model?.modelTag ?? "" }

    // MARK: Lifecycle

    public internal(set) var isStarted = false
    /// A short status line; the toast clears it.
    public var toast: String?
    public internal(set) var dictionaryStatus: DictionaryStatus = .notInstalled
    public internal(set) var isInstallingDictionary = false
    public internal(set) var dictionaryInstallProgress: Double?

    // MARK: Settings and backend

    public internal(set) var settings: AppSettings = .default
    /// Article type size in points, 17 to 27.
    public var readingSizePoints = 21 {
        didSet {
            let clamped = min(max(readingSizePoints, 17), 27)
            if clamped != readingSizePoints {
                readingSizePoints = clamped
                return
            }
            services.defaults.set(readingSizePoints, forKey: Self.readingSizeKey)
        }
    }
    public internal(set) var backend: LLMBackendConfiguration
    public internal(set) var hasAPIKey: Bool
    public internal(set) var backendCheck: BackendCheck = .idle

    /// True while a backend is configured and enabled.
    public var isModelConfigured: Bool { model != nil }

    // MARK: Progress

    public internal(set) var vocabularyEstimate: VocabularyEstimate?
    public internal(set) var vocabularyCurve: [VocabularyEstimate] = []
    public internal(set) var needsOnboarding = false
    public internal(set) var dailyPlan: DailyPlan?
    public internal(set) var dueCount = 0
    public internal(set) var weekly: WeeklyStatistics?
    public internal(set) var grammarProgress = GrammarMapProgress.empty
    public internal(set) var learningPath: LearningPathProgress?
    public internal(set) var wordCounts: [WordState: Int] = [:]
    public internal(set) var totalMinutes = 0
    public internal(set) var widgetSnapshot: WidgetSnapshot?

    /// Words by frequency rank the learner is assumed to know. Before any estimate, the first placement band.
    public var knownWordCeiling: Int {
        vocabularyEstimate?.estimate ?? VocabularyBand.all[0].estimate
    }

    // MARK: Placement

    public internal(set) var placement: PlacementSession?

    // MARK: Library and reading

    public internal(set) var articles: [Article] = []
    public internal(set) var currentArticle: Article?
    public internal(set) var prepared: PreparedText?
    public internal(set) var variant: ArticleVariant = .original
    public internal(set) var isLoadingArticle = false
    public internal(set) var readingSummary: ReadingSummary?
    public internal(set) var outputFeedback: FeedbackOutput?
    @ObservationIgnored var preparedVariants: [ArticleVariant: PreparedText] = [:]

    // MARK: Reader

    public internal(set) var selection: ReaderSelection?
    public internal(set) var inspectorTab: InspectorTab = .word
    public internal(set) var isSentenceMode = false
    public internal(set) var currentSentenceIndex = 0
    public internal(set) var listening: ListeningState = .idle

    // MARK: Word card

    public internal(set) var wordPanel: WordPanel?
    public internal(set) var isGeneratingMnemonic = false

    // MARK: Sentence card

    public internal(set) var sentencePanel: SentencePanel?

    // MARK: Rewrite

    public internal(set) var rewrite: RewriteFlow?

    // MARK: Review

    public internal(set) var review: ReviewSession?

    // MARK: Dictation and shadowing

    public internal(set) var dictation: DictationSession?
    public internal(set) var shadowing: ShadowingSession?

    // MARK: Feeds, inbox, import

    public internal(set) var feeds: [Feed] = []
    public internal(set) var newsInbox: [FeedHeadline] = []
    public internal(set) var savedHeadlineURLs: Set<String> = []
    public internal(set) var isRefreshingFeeds = false
    public internal(set) var lastFeedRefresh: FeedRefreshResult?
    public internal(set) var isImporting = false
    public internal(set) var lastImport: ImportAssessment?

    // MARK: Study time

    public internal(set) var visibleActivity: StudyActivity?

    // MARK: -

    public init(services: AppServices) {
        self.services = services
        store = services.store
        dictionary = services.dictionary
        backend = LLMBackendConfiguration.load(from: services.defaults)
        hasAPIKey = ((try? services.secrets.read(SecretStore.llmKeyAccount)) ?? nil) != nil
        readingSizePoints = services.defaults.object(forKey: Self.readingSizeKey) as? Int ?? 21
        rebuildModel()
    }

    /// The app as it ships: default store, system speech, Keychain, local Magpie backend. Call `start()` next.
    public static func live() throws -> ReadleAppModel {
        ReadleAppModel(services: try AppServices.live())
    }

    /// Opens the store's catalog, settings, dictionary, progress, library, and feeds. Safe to call twice.
    public func start() async {
        guard !isStarted else { return }
        isStarted = true
        if let stored = try? await store.settings.load() {
            settings = stored
        }
        scheduler = FSRSScheduler(parameters: FSRSParameters(requestRetention: settings.targetRetention))
        openDictionary()
        await seedCatalog()
        await refreshProgress()
        await reloadLibrary()
        await reloadFeeds()
        await archiveStaleNews()
        applySpeechSettings()
    }

    func fail(_ error: Error) {
        toast = Self.message(for: error)
    }

    static func message(for error: Error) -> String {
        if let speech = error as? SpeechError {
            return speech == .nothingToSpeak ? "没有可以朗读的内容" : "朗读被打断了"
        }
        if let localized = error as? LocalizedError, let text = localized.errorDescription {
            return text
        }
        return (error as NSError).localizedDescription
    }
}

// MARK: - Settings and backend

extension ReadleAppModel {
    public func updateSettings(_ new: AppSettings) {
        settings = new
        scheduler = FSRSScheduler(parameters: FSRSParameters(requestRetention: new.targetRetention))
        applySpeechSettings()
        Task {
            try? await store.settings.save(new)
            await refreshDaily()
        }
    }

    /// Persists the base URL and model. A non-nil key goes to the Keychain; an empty string deletes it.
    public func updateBackend(_ new: LLMBackendConfiguration, apiKey: String?) throws {
        if let apiKey {
            if apiKey.isEmpty {
                try services.secrets.delete(SecretStore.llmKeyAccount)
            } else {
                try services.secrets.write(apiKey, to: SecretStore.llmKeyAccount)
            }
            hasAPIKey = !apiKey.isEmpty
        }
        backend = new
        new.save(to: services.defaults)
        backendCheck = .idle
        rebuildModel()
    }

    public func deleteAPIKey() throws {
        try services.secrets.delete(SecretStore.llmKeyAccount)
        hasAPIKey = false
    }

    /// One small translation request, to confirm the configured backend answers.
    public func testBackend() async {
        guard let model else {
            backendCheck = .failed("模型服务没有启用，或地址和模型还没填完整")
            return
        }
        backendCheck = .checking
        do {
            _ = try await model.translation(of: "I went home yesterday.")
            backendCheck = .ok(modelTag: model.modelTag)
        } catch {
            backendCheck = .failed(Self.message(for: error))
        }
    }

    func rebuildModel() {
        guard backend.isConfigured else {
            model = nil
            return
        }
        let secrets = services.secrets
        let account = SecretStore.llmKeyAccount
        model = services.makeModel(backend) { (try? secrets.read(account)) ?? "" }
    }

    func applySpeechSettings() {
        speech.accent = SpeechAccent(rawValue: settings.voiceLocale.rawValue) ?? .british
        speech.speed = settings.speechSpeed.rawValue
    }

    var speech: any Speaking { services.speech }
}

// MARK: - Dictionary

extension ReadleAppModel {
    func openDictionary() {
        if let dictionary {
            dictionaryStatus = .ready(entryCount: dictionary.entryCount, path: dictionaryPath(dictionary))
            return
        }
        do {
            let lookup = ECDictLookup(store: try ECDictStore.openDefault())
            dictionary = lookup
            dictionaryStatus = .ready(entryCount: lookup.entryCount, path: lookup.store.path)
        } catch DictionaryError.fileNotFound {
            dictionaryStatus = .notInstalled
        } catch {
            dictionaryStatus = .failed(Self.message(for: error))
        }
    }

    private func dictionaryPath(_ dictionary: any DictionaryService) -> String {
        (dictionary as? ECDictLookup)?.store.path ?? ""
    }

    /// Installs an ecdict.csv or stardict.db the learner picked, then opens it.
    public func installDictionary(from url: URL) async {
        let source: DictionaryInstaller.Source = url.pathExtension.lowercased() == "csv" ? .csv(url) : .database(url)
        isInstallingDictionary = true
        dictionaryInstallProgress = 0
        let destination = ECDictStore.preferredURL
        let progress: @Sendable (Double) -> Void = { fraction in
            Task { @MainActor in self.dictionaryInstallProgress = fraction }
        }
        do {
            try await Task.detached(priority: .userInitiated) {
                try DictionaryInstaller.install(source, to: destination, progress: progress)
            }.value
            let lookup = ECDictLookup(store: try ECDictStore(url: destination))
            dictionary = lookup
            dictionaryStatus = .ready(entryCount: lookup.entryCount, path: lookup.store.path)
            toast = "词典装好了，共 \(lookup.entryCount) 个词条"
            if let article = currentArticle {
                preparedVariants = [:]
                await open(article)
            }
        } catch {
            dictionaryStatus = .failed(Self.message(for: error))
            toast = Self.message(for: error)
        }
        dictionaryInstallProgress = nil
        isInstallingDictionary = false
    }
}

// MARK: - Backup

extension ReadleAppModel {
    public func exportBackup() async throws -> Data {
        try await store.exportJSON()
    }

    @discardableResult
    public func importBackup(_ data: Data) async throws -> ImportSummary {
        let summary = try await store.importJSON(data)
        await reloadAll()
        toast = "备份已导入：\(summary.words) 个词、\(summary.reviewCards) 张复习卡"
        return summary
    }

    /// Reloads everything the store holds, after an import or a backend change.
    func reloadAll() async {
        await refreshProgress()
        await reloadLibrary()
        await reloadFeeds()
        if let article = currentArticle {
            preparedVariants = [:]
            await open(article)
        }
    }
}

// MARK: - Progress, plan, path

extension ReadleAppModel {
    public func refreshProgress() async {
        do {
            vocabularyEstimate = try await store.vocabulary.latest()
            vocabularyCurve = try await store.vocabulary.all()
            let nodes = try await store.grammar.progress()
            grammarProgress = GrammarMapProgress(states: Dictionary(uniqueKeysWithValues: nodes.map { ($0.nodeID, $0.state) }))
            wordCounts = try await store.words.counts()
            totalMinutes = try await store.study.totalMinutes()
            needsOnboarding = vocabularyEstimate == nil
            try await refreshLearningPath(nodes: nodes)
        } catch {
            fail(error)
        }
        await refreshDaily()
    }

    func refreshDaily() async {
        do {
            let plan = try await store.dailyPlan(at: now)
            dailyPlan = plan
            dueCount = plan.dueReviewCount
            widgetCards = try await makeKnowledgeCards()
            widgetCardIndex = min(widgetCardIndex, max(widgetCards.count - 1, 0))
            widgetSnapshot = makeWidgetSnapshot(plan)
        } catch {
            fail(error)
        }
    }

    private func refreshLearningPath(nodes: [GrammarProgress]) async throws {
        let today = now
        let week = calendar.dateInterval(of: .weekOfYear, for: today)
        let weekStart = week?.start ?? today
        let library = try await store.articles.list(includingArchived: true)
        let readThisWeek = library.filter { ($0.readAt ?? .distantPast) >= weekStart }
        let mastered = wordCounts[.mastered] ?? 0
        let stage = LearningPathCatalog.stage(forKnownWords: vocabularyEstimate?.estimate ?? 0)
        let target = stage.targetKnownWords
        learningPath = LearningPathProgress(
            stage: stage,
            level: ReaderLevel(rawValue: stage.id.rawValue) ?? .skeleton,
            nextStage: stage.id.next.map { LearningPathCatalog.stages[$0.rawValue - LearningStageID.skeleton.rawValue] },
            masteredWords: mastered,
            targetWords: target.upperBound == Int.max ? target.lowerBound : target.upperBound,
            progress: target.upperBound == Int.max ? 1 : Double(mastered) / Double(max(target.upperBound, 1))
        )
        let weeklyMastered = try await store.words.masteredCount(since: weekStart)
        let lit = Set(nodes.filter { $0.updatedAt >= weekStart }.map(\.nodeID))
        let minutes = try await store.study.minutes(inWeekOf: today)
        weekly = WeeklyStatistics(
            weekStart: weekStart,
            minutes: minutes,
            daysStudied: try await store.study.daysStudied(inWeekOf: today),
            masteredWords: weeklyMastered,
            articlesRead: readThisWeek.count,
            newsRead: readThisWeek.filter { $0.source == .news }.count,
            grammarNodesLit: lit.count,
            grammarNodes: GrammarMap.nodes.filter { lit.contains($0.id) },
            summary: Self.weeklySummary(minutes: minutes, days: readThisWeek.count, mastered: weeklyMastered, nodes: lit.count)
        )
    }

    /// Good news only (PRD §2.6): what went well this week, never what did not.
    static func weeklySummary(minutes: Int, days: Int, mastered: Int, nodes: Int) -> String {
        var parts: [String] = []
        if days > 0 {
            parts.append("读了 \(days) 篇")
        }
        if mastered > 0 {
            parts.append("新掌握 \(mastered) 个词")
        }
        if nodes > 0 {
            parts.append("点亮了 \(nodes) 个语法点")
        }
        if parts.isEmpty {
            return "这一周刚开始，读一篇就算开门红。"
        }
        return "这周" + parts.joined(separator: "，") + "。"
    }

    func makeKnowledgeCards() async throws -> [KnowledgeCard] {
        let cards = try await store.reviews.queue(newLimit: 0, dueLimit: settings.reviewsPerDay, at: now).dueCards
        var result: [KnowledgeCard] = []
        for card in cards {
            let item = await makeReviewItem(for: card, position: 0)
            result.append(KnowledgeCard(cardID: card.id, word: card.key, meaning: item.meaning, prompt: item.form == .context ? item.prompt : item.sentence, sentence: item.sentence))
        }
        return result
    }

    private func makeWidgetSnapshot(_ plan: DailyPlan) -> WidgetSnapshot {
        WidgetSnapshot(
            date: now,
            minutesDone: plan.doneMinutes,
            minutesGoal: plan.targetMinutes,
            remainingMinutes: plan.remainingMinutes,
            progress: plan.targetMinutes == 0 ? 0 : Double(plan.doneMinutes) / Double(plan.targetMinutes),
            tasks: plan.tasks,
            dueCount: plan.dueReviewCount,
            stageName: learningPath?.stage.name ?? "",
            articleTitle: recommendedArticle?.title,
            cards: widgetCards,
            cardIndex: widgetCardIndex
        )
    }

    public func nextWidgetCard() async {
        guard widgetCardIndex + 1 < widgetCards.count else { return }
        widgetCardIndex += 1
        if let plan = dailyPlan {
            widgetSnapshot = makeWidgetSnapshot(plan)
        }
    }

    public func previousWidgetCard() async {
        guard widgetCardIndex > 0 else { return }
        widgetCardIndex -= 1
        if let plan = dailyPlan {
            widgetSnapshot = makeWidgetSnapshot(plan)
        }
    }

    /// Up to three sentences from the learner's own cached breakdowns that cover `node`.
    public func grammarExamples(for node: GrammarNode) async -> [GrammarExample] {
        let breakdowns: [SentenceBreakdown]
        do {
            breakdowns = try await store.database.read { db in
                try SentenceBreakdown.fetchAll(db, sql: "SELECT * FROM sentence_breakdowns ORDER BY id DESC")
            }
        } catch {
            fail(error)
            return []
        }
        let library = (try? await store.articles.list(includingArchived: true)) ?? []
        var seen: Set<String> = []
        var examples: [GrammarExample] = []
        for breakdown in breakdowns where breakdown.showsSkeleton && breakdown.feedback != .wrong {
            guard breakdown.grammarNodeIDs.contains(node.id), seen.insert(breakdown.sentence).inserted else { continue }
            let title = library.first { $0.text.contains(breakdown.sentence) || $0.rewrite?.text.contains(breakdown.sentence) == true }?.title
            examples.append(GrammarExample(sentence: breakdown.sentence, translation: breakdown.translation, articleTitle: title))
            if examples.count == 3 {
                break
            }
        }
        return examples
    }

    /// Records a passed exercise on `node`.
    public func passGrammarExercise(_ node: GrammarNode) async {
        do {
            _ = try await store.grammar.markPracticed(node.id, at: now)
            await refreshProgress()
        } catch {
            fail(error)
        }
    }
}

// MARK: - Placement (PRD §4.1 B)

extension ReadleAppModel {
    public func startPlacement() async {
        guard let dictionary else {
            toast = "请先在设置里安装词典"
            return
        }
        placement = await PlacementSession.start(date: now, dictionary: dictionary)
    }

    /// 认识 or 不认识.
    public func answerPlacement(known: Bool) async {
        guard var session = placement, session.word != nil, !session.isFinished else { return }
        await session.record(known: known, date: now, dictionary: dictionary)
        placement = session
    }

    /// Ends onboarding with the first band assumed, so reading can start without the quiz.
    public func skipPlacement() async {
        let band = VocabularyBand.all[0]
        let estimate = VocabularyEstimate(date: now, estimate: band.estimate, lowerBound: band.lowerBound, upperBound: band.upperBound, testedCount: 0, knownCount: 0)
        _ = try? await store.vocabulary.record(estimate)
        placement = nil
        await refreshProgress()
        await remarkOpenArticle()
        toast = "先按最简单的难度开始，以后可以在进度页重新测"
    }

    /// Records the result, ends onboarding.
    @discardableResult
    public func completePlacement() async -> VocabularyEstimate? {
        guard let session = placement, let result = session.result else { return nil }
        let recorded = try? await store.vocabulary.record(result)
        placement = nil
        await refreshProgress()
        await remarkOpenArticle()
        toast = "估算完成：大约 \(result.lowerBound)–\(result.upperBound) 个词"
        return recorded
    }

    /// The open article is measured against the old estimate; prepare it again against the new one.
    private func remarkOpenArticle() async {
        guard let article = currentArticle else { return }
        await open(article)
    }
}

// MARK: - Study time

extension ReadleAppModel {
    /// The activity the learner is doing now; nil when nothing is in front of them.
    public func setVisibleActivity(_ activity: StudyActivity?) {
        guard activity != visibleActivity else { return }
        visibleActivity = activity
        log(studyTimer.transition(to: activity, uptime: services.clock.uptime))
    }

    public func appDidEnterBackground() {
        activityBeforeBackground = visibleActivity
        setVisibleActivity(nil)
    }

    public func appDidBecomeActive() {
        guard let activity = activityBeforeBackground else { return }
        activityBeforeBackground = nil
        setVisibleActivity(activity)
    }

    /// Waits for the minutes that were just logged.
    public func settleStudyTime() async {
        await studyLogTask?.value
    }

    private func log(_ logs: [(activity: StudyActivity, minutes: Int)]) {
        guard !logs.isEmpty else { return }
        let now = now
        let previous = studyLogTask
        studyLogTask = Task {
            await previous?.value
            for log in logs {
                try? await store.study.add(log.minutes, to: log.activity, on: now)
            }
            await refreshDaily()
        }
    }
}
