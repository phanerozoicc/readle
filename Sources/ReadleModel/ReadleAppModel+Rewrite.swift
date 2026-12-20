import ReadleCore
import ReadleLLM

// MARK: - Rewrite, confirmed before anything is sent

extension ReadleAppModel {
    /// The stage a rewrite targets: the one the vocabulary estimate puts the learner in.
    var recommendedLevel: ReaderLevel {
        ReaderLevel(rawValue: LearningPathCatalog.stage(forKnownWords: vocabularyEstimate?.estimate ?? 0).id.rawValue) ?? .skeleton
    }

    /// Records what would be sent and waits for the learner's confirmation. Nothing leaves the Mac yet.
    public func requestRewrite() {
        guard let article = currentArticle else { return }
        guard model != nil else {
            toast = "模型服务没有启用，暂时不能改写"
            return
        }
        if let existing = article.rewrite, existing.targetLevel == recommendedLevel {
            toast = "这篇已经有适合当前阶段的改写版"
            Task { await showVariant(.rewritten) }
            return
        }
        rewrite = RewriteFlow(
            articleID: article.id,
            title: article.title,
            wordCount: article.difficulty.wordCount,
            targetLevel: recommendedLevel,
            vocabularyCeiling: knownWordCeiling,
            phase: .awaitingConfirmation
        )
    }

    /// Sends the article once, measures the result, and sends once more only while it is above 5% unknown.
    public func confirmRewrite() async {
        guard let flow = rewrite, flow.phase == .awaitingConfirmation, let article = currentArticle, let model else { return }
        let task = Task { await performRewrite(flow, article: article, model: model) }
        rewriteTask = task
        await task.value
    }

    /// Sends nothing and forgets the request.
    public func cancelRewrite() {
        rewriteTask?.cancel()
        rewriteTask = nil
        rewrite = nil
    }

    private func performRewrite(_ flow: RewriteFlow, article: Article, model: any LLMService) async {
        let ceiling = knownWordCeiling
        let dictionary = dictionary
        let vocabulary = ArticleRewriteRequest.VocabularyLimit.frequencyCeiling(rank: flow.vocabularyCeiling)
        var best: PreparedText?
        for attempt in 1...2 {
            rewrite = flow.with(phase: .generating(attempt: attempt))
            let output: RewrittenText
            do {
                output = try await model.rewrite(text: article.text, level: flow.targetLevel, vocabulary: vocabulary)
            } catch {
                if Task.isCancelled {
                    return
                }
                rewrite = flow.with(phase: .failed(Self.message(for: error)))
                return
            }
            let prepared = await Task.detached(priority: .userInitiated) {
                PreparedText.prepare(output.text, variant: .rewritten, dictionary: dictionary, states: [:], ceiling: ceiling)
            }.value
            let isBetter = best.map { prepared.difficulty.unknownRate < $0.difficulty.unknownRate } ?? true
            if isBetter {
                best = prepared
            }
            if Task.isCancelled {
                return
            }
            if prepared.difficulty.band == .readable {
                break
            }
        }
        guard let rewritten = best, let original = preparedVariants[.original] ?? preparedVariants[.rewritten] else { return }
        let savedRewrite = ArticleRewrite(
            text: rewritten.text,
            targetLevel: flow.targetLevel,
            modelTag: model.modelTag,
            keptWords: Self.keptWords(original: original, rewritten: rewritten),
            difficulty: rewritten.difficulty
        )
        do {
            let updated = try await store.articles.saveRewrite(savedRewrite, for: article.id)
            currentArticle = updated
            await reloadLibrary()
            preparedVariants[.rewritten] = nil
            await showVariant(.rewritten)
            self.rewrite = flow.with(phase: .done(savedRewrite))
            toast = rewritten.difficulty.band == .readable ? "改写完成" : "改写后还是有点难，建议换一篇文章"
        } catch {
            self.rewrite = flow.with(phase: .failed(Self.message(for: error)))
        }
    }
}

extension RewriteFlow {
    func with(phase: RewritePhase) -> RewriteFlow {
        var copy = self
        copy.phase = phase
        return copy
    }
}
