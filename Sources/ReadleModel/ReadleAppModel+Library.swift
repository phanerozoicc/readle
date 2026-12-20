import ReadleCore
import ReadleSources

// MARK: - Library, opening, finishing

extension ReadleAppModel {
    public func articles(in source: ArticleSourceKind) -> [Article] {
        articles.filter { $0.source == source }
    }

    /// The first unread catalog article in catalog order, else the first article there is.
    public var recommendedArticle: Article? {
        let order = Dictionary(uniqueKeysWithValues: GradedContentCatalog.articles.enumerated().map { ($0.element.title, $0.offset) })
        let catalog = articles.filter { $0.source == .path }.sorted { (order[$0.title] ?? .max) < (order[$1.title] ?? .max) }
        return catalog.first { $0.readAt == nil } ?? catalog.first ?? articles.first
    }

    func reloadLibrary() async {
        do {
            articles = try await store.articles.list()
        } catch {
            fail(error)
        }
    }

    /// Puts the built-in graded reader into the library: the plain version is each article's rewrite, the richer one its text.
    /// Inserting the same article again changes nothing, so this is safe on every start.
    func seedCatalog() async {
        do {
            let existing = try await store.articles.list(source: .path, includingArchived: true)
            guard existing.count < GradedContentCatalog.articles.count else { return }
            let ceiling = knownWordCeiling
            let dictionary = dictionary
            let catalogTag = Self.catalogModelTag
            let seeds = await Task.detached(priority: .userInitiated) { () -> [(draft: Article.Draft, rewrite: ArticleRewrite)] in
                var seeds: [(draft: Article.Draft, rewrite: ArticleRewrite)] = []
                for graded in GradedContentCatalog.articles {
                    let harder = graded.document(at: .harder).normalizedText
                    let easier = graded.document(at: .easier).normalizedText
                    let original = PreparedText.prepare(harder, variant: .original, dictionary: dictionary, states: [:], ceiling: ceiling)
                    let rewritten = PreparedText.prepare(easier, variant: .rewritten, dictionary: dictionary, states: [:], ceiling: ceiling)
                    seeds.append((
                        draft: Article.Draft(
                            title: graded.title, text: harder, source: .path, difficulty: original.difficulty,
                            subtitle: graded.chineseTitle, author: graded.attribution, url: graded.url, publishedAt: graded.published
                        ),
                        rewrite: ArticleRewrite(
                            text: easier, targetLevel: .skeleton, modelTag: catalogTag,
                            keptWords: Self.keptWords(original: original, rewritten: rewritten), difficulty: rewritten.difficulty
                        )
                    ))
                }
                return seeds
            }.value
            let now = now
            for seed in seeds {
                if case .inserted(let article) = try await store.articles.insert(seed.draft, at: now) {
                    _ = try await store.articles.saveRewrite(seed.rewrite, for: article.id)
                }
            }
        } catch {
            fail(error)
        }
    }

    /// Real words worth learning that a rewrite kept: content words of the original that are still in it, most frequent first.
    nonisolated static func keptWords(original: PreparedText, rewritten: PreparedText) -> [String] {
        let content: Set<PartOfSpeech> = [.noun, .verb, .adjective, .adverb]
        let kept = Set(rewritten.tokens.filter(\.isWord).map(\.headword))
        var counts: [String: Int] = [:]
        for token in original.tokens where token.isUnknown && content.contains(token.partOfSpeech) && kept.contains(token.headword) {
            counts[token.headword, default: 0] += 1
        }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(5).map(\.key)
    }

    public func openArticle(_ id: Int64) async {
        guard let article = try? await store.articles.article(id: id) else {
            toast = ReadleStoreError.articleNotFound(id).errorDescription
            return
        }
        await open(article)
    }

    public func openRecommendedArticle() async {
        if let article = recommendedArticle {
            await open(article)
        }
    }

    /// Opens the variant that fits the learner: the original when it is readable, otherwise its rewrite.
    func open(_ article: Article) async {
        stopListening()
        if preparedVariants[.original]?.text != article.text {
            preparedVariants = [:]
        } else if let rewrite = article.rewrite, preparedVariants[.rewritten]?.text != rewrite.text {
            preparedVariants[.rewritten] = nil
        }
        currentArticle = article
        readingSummary = nil
        outputFeedback = nil
        rewrite = nil
        selection = nil
        wordPanel = nil
        sentencePanel = nil
        isSentenceMode = false
        currentSentenceIndex = 0
        dictation = nil
        dictationUsedSentences = []
        shadowing = nil
        isLoadingArticle = true
        selectionGeneration += 1

        let original = await prepare(.original, of: article)
        guard currentArticle?.id == article.id else { return }
        if original.difficulty.band == .readable || article.rewrite == nil {
            show(.original, original)
        } else {
            show(.rewritten, await prepare(.rewritten, of: article))
        }
    }

    public func showVariant(_ variant: ArticleVariant) async {
        guard let article = currentArticle, self.variant != variant, variant == .original || article.rewrite != nil else { return }
        stopListening()
        isLoadingArticle = true
        let text = await prepare(variant, of: article)
        guard currentArticle?.id == article.id else { return }
        show(variant, text)
    }

    private func prepare(_ variant: ArticleVariant, of article: Article) async -> PreparedText {
        if let cached = preparedVariants[variant] {
            return cached
        }
        let text = variant == .original ? article.text : (article.rewrite?.text ?? article.text)
        let dictionary = dictionary
        let ceiling = knownWordCeiling
        let tagged = await Task.detached(priority: .userInitiated) {
            PreparedText.prepare(text, variant: variant, dictionary: dictionary, states: [:], ceiling: ceiling)
        }.value
        let states = (try? await store.words.states(of: tagged.tokens.filter(\.isWord).map(\.headword))) ?? [:]
        let prepared = tagged.remarked(states: states, ceiling: ceiling)
        preparedVariants[variant] = prepared
        return prepared
    }

    private func show(_ variant: ArticleVariant, _ prepared: PreparedText) {
        self.variant = variant
        self.prepared = prepared
        selection = nil
        wordPanel = nil
        sentencePanel = nil
        currentSentenceIndex = min(currentSentenceIndex, max(prepared.sentences.count - 1, 0))
        isLoadingArticle = false
    }

    /// Re-reads word states after one changed, so marks and the difficulty follow.
    func refreshMarks() async {
        guard let prepared else { return }
        let ceiling = knownWordCeiling
        let states = (try? await store.words.states(of: prepared.tokens.filter(\.isWord).map(\.headword))) ?? [:]
        let remarked = prepared.remarked(states: states, ceiling: ceiling)
        preparedVariants[prepared.variant] = remarked
        self.prepared = remarked
    }

    public func archiveArticle(_ id: Int64) async {
        do {
            _ = try await store.articles.archive(id, at: now)
            if currentArticle?.id == id {
                closeArticle()
            }
            await reloadLibrary()
        } catch {
            fail(error)
        }
    }

    public func closeArticle() {
        stopListening()
        currentArticle = nil
        prepared = nil
        preparedVariants = [:]
        selection = nil
        wordPanel = nil
        sentencePanel = nil
        readingSummary = nil
        outputFeedback = nil
        rewrite = nil
        dictation = nil
        shadowing = nil
        selectionGeneration += 1
    }

    /// News text leaves the library after 30 days; its review cards and records stay (PRD §18).
    func archiveStaleNews() async {
        guard let cutoff = calendar.date(byAdding: .day, value: -30, to: now) else { return }
        do {
            let news = try await store.articles.list(source: .news, includingArchived: false)
            for article in news where article.createdAt < cutoff {
                _ = try await store.articles.archive(article.id, at: now)
            }
            if news.contains(where: { $0.createdAt < cutoff }) {
                await reloadLibrary()
            }
        } catch {
            fail(error)
        }
    }

    // MARK: Finishing

    public func finishReading() async {
        guard let article = currentArticle, let prepared else { return }
        let modelTag = modelTag
        var newWords: [String] = []
        var count = 0
        var nodes: Set<String> = []
        do {
            let cards = try await store.reviews.all()
            newWords = cards.filter { $0.articleID == article.id && $0.kind == .word }.map(\.key)
            for sentence in prepared.sentences {
                if let breakdown = try await store.breakdowns.cached(sentence: sentence.text, modelTag: modelTag), breakdown.showsSkeleton {
                    count += 1
                    nodes.formUnion(breakdown.grammarNodeIDs)
                }
            }
            if article.readAt == nil {
                currentArticle = try await store.articles.markRead(article.id, at: now)
                await reloadLibrary()
            }
        } catch {
            fail(error)
        }
        readingSummary = ReadingSummary(
            articleID: article.id,
            title: article.title,
            newWords: newWords,
            breakdownCount: count,
            grammarNodes: GrammarMap.nodes.filter { nodes.contains($0.id) }
        )
        outputFeedback = nil
    }

    /// The optional output step: a Chinese retelling and sentences with the new words, judged by the model.
    public func submitOutput(retelling: String, sentences: [ReadingFeedbackRequest.LearnerSentence]) async {
        guard let model else {
            toast = "模型服务没有启用，暂时不能点评"
            return
        }
        let retelling = retelling.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !retelling.isEmpty || !sentences.isEmpty else {
            toast = "先写一点再提交"
            return
        }
        let request = ReadingFeedbackRequest(
            retelling: retelling,
            newWords: readingSummary?.newWords ?? [],
            learnerSentences: sentences
        )
        outputFeedback = nil
        do {
            outputFeedback = try await model.feedback(on: request)
        } catch {
            fail(error)
        }
    }

    public func closeSummary() {
        readingSummary = nil
        outputFeedback = nil
    }
}
