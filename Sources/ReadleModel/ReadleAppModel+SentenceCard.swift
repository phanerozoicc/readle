import ReadleCore
import ReadleLLM

// MARK: - Sentence card

extension ReadleAppModel {
    /// Cached first; then the model, cross-checked by the tagger; a translation when the skeleton cannot be trusted.
    func loadSentencePanel(_ index: Int) async {
        guard let prepared, prepared.sentences.indices.contains(index) else {
            sentencePanel = nil
            return
        }
        let sentence = prepared.sentences[index].text
        let generation = selectionGeneration
        let modelTag = modelTag
        if let cached = try? await store.breakdowns.cached(sentence: sentence, modelTag: modelTag) {
            guard generation == selectionGeneration else { return }
            sentencePanel = SentencePanel(
                sentenceIndex: index, sentence: sentence,
                status: cached.showsSkeleton ? .ready : .translationOnly,
                breakdown: cached, followUps: [], isAsking: false, isRegenerating: false
            )
            return
        }
        guard let model else {
            guard generation == selectionGeneration else { return }
            sentencePanel = SentencePanel(
                sentenceIndex: index, sentence: sentence, status: .unavailable,
                breakdown: nil, followUps: [], isAsking: false, isRegenerating: false
            )
            return
        }
        sentencePanel = SentencePanel(
            sentenceIndex: index, sentence: sentence, status: .loading,
            breakdown: nil, followUps: [], isAsking: false, isRegenerating: false
        )
        await generateBreakdown(index, sentence: sentence, model: model)
    }

    private func generateBreakdown(_ index: Int, sentence: String, model: any LLMService) async {
        let generation = selectionGeneration
        let issue: BreakdownIssue?
        do {
            let candidate = try await model.breakdown(sentence: sentence)
            switch BreakdownValidator.validate(candidate) {
            case .success(let trusted):
                let saved = try await store.breakdowns.save(trusted, at: now)
                guard generation == selectionGeneration else { return }
                sentencePanel = SentencePanel(
                    sentenceIndex: index, sentence: sentence, status: .ready,
                    breakdown: saved, followUps: [], isAsking: false, isRegenerating: false
                )
                await refreshProgress()
                return
            case .failure(let problem):
                issue = problem
            }
        } catch {
            issue = nil
        }
        // The skeleton was rejected or never arrived: a translation is still better than nothing.
        do {
            let translation = try await model.translation(of: sentence)
            let fallback = SentenceBreakdown(
                sentence: sentence, skeleton: [], pattern: nil, patternExplanation: "", modifiers: [], tense: nil,
                voice: .active, tenseVoiceExplanation: "", translation: translation, explanation: "", tips: [],
                modelTag: model.modelTag
            )
            let saved = try await store.breakdowns.save(fallback, at: now)
            guard generation == selectionGeneration else { return }
            sentencePanel = SentencePanel(
                sentenceIndex: index, sentence: sentence, status: .translationOnly,
                breakdown: saved, followUps: [], isAsking: false, isRegenerating: false
            )
            toast = issue.map { "这句的拆解没有通过核对（\($0.message)），先给你翻译" } ?? "模型没有拆好这句，先给你翻译"
        } catch {
            guard generation == selectionGeneration else { return }
            sentencePanel = SentencePanel(
                sentenceIndex: index, sentence: sentence,
                status: .failed(issue?.message ?? Self.message(for: error)),
                breakdown: nil, followUps: [], isAsking: false, isRegenerating: false
            )
        }
    }

    /// Asks again after a translation-only or failed result: the cached one is dropped first.
    public func retryBreakdown() async {
        guard let panel = sentencePanel else { return }
        guard let model else {
            toast = "模型服务没有启用，暂时不能拆解"
            return
        }
        if let breakdown = panel.breakdown {
            try? await store.breakdowns.delete(id: breakdown.id)
        }
        var retrying = panel
        retrying.status = .loading
        retrying.breakdown = nil
        retrying.isRegenerating = true
        sentencePanel = retrying
        let generation = selectionGeneration
        await generateBreakdown(panel.sentenceIndex, sentence: panel.sentence, model: model)
        if generation == selectionGeneration {
            sentencePanel?.isRegenerating = false
        }
    }

    /// 「这句拆错了」: recorded on the cached explanation, then a fresh attempt.
    public func reportWrongBreakdown() async {
        guard let panel = sentencePanel else { return }
        if let breakdown = panel.breakdown {
            do {
                try await store.breakdowns.setFeedback(.wrong, for: breakdown.id)
            } catch {
                fail(error)
                return
            }
        }
        toast = "已记录，谢谢你的反馈"
        if model != nil {
            await retryBreakdown()
        }
    }

    /// 「再问一句」: the question and the checked breakdown are the only context the model gets.
    public func ask(question: String) async {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let panel = sentencePanel, !question.isEmpty, !panel.isAsking else { return }
        guard let model else {
            toast = "模型服务没有启用，暂时不能追问"
            return
        }
        guard let breakdown = panel.breakdown, breakdown.showsSkeleton else {
            toast = "这句还没有可靠的拆解，先重试拆解再追问"
            return
        }
        var asked = panel
        asked.followUps.append(FollowUp(id: panel.followUps.count, question: question))
        asked.isAsking = true
        sentencePanel = asked
        let generation = selectionGeneration
        let position = panel.followUps.count
        let senses = dictionarySenses(for: panel.sentenceIndex)
        let answer: String
        do {
            answer = try await model.followUp(question, about: panel.sentence, breakdown: breakdown, dictionarySenses: senses)
        } catch {
            guard generation == selectionGeneration, sentencePanel?.sentenceIndex == panel.sentenceIndex else { return }
            sentencePanel?.followUps[position].failure = Self.message(for: error)
            sentencePanel?.isAsking = false
            return
        }
        guard generation == selectionGeneration, sentencePanel?.sentenceIndex == panel.sentenceIndex else { return }
        sentencePanel?.followUps[position].answer = answer
        sentencePanel?.isAsking = false
    }

    /// The dictionary glosses of a sentence's words, so the model only quotes meanings the dictionary has.
    private func dictionarySenses(for sentenceIndex: Int) -> [WordSenses] {
        guard let prepared, prepared.sentences.indices.contains(sentenceIndex) else { return [] }
        var result: [WordSenses] = []
        var seen: Set<String> = []
        for index in prepared.sentences[sentenceIndex].tokenRange where prepared.tokens[index].isWord {
            guard let entry = dictionary?.lookup(prepared.tagged[index])?.entry, seen.insert(entry.word.lowercased()).inserted else {
                continue
            }
            let senses = entry.groups.flatMap(\.senses)
            if !senses.isEmpty {
                result.append(WordSenses(word: entry.word, senses: Array(senses.prefix(4))))
            }
        }
        return result
    }
}
