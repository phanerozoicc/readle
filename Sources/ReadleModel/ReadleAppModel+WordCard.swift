import ReadleCore
import ReadleDictionary
import ReadleLLM

// MARK: - Word card

extension ReadleAppModel {
    /// Builds the panel for the current selection; keeps showing the phrase when it already did.
    func loadWordPanel() async {
        guard let prepared, let range = selection?.tokenRange, range.lowerBound < prepared.tokens.count else {
            wordPanel = nil
            return
        }
        let generation = selectionGeneration
        let showsPhrase = wordPanel?.showsPhrase ?? true
        let panel = await makeWordPanel(range: range, in: prepared, showsPhrase: showsPhrase)
        guard generation == selectionGeneration else { return }
        wordPanel = panel
        if settings.autoGenerateMnemonics, model != nil, !isGeneratingMnemonic,
           case .word(let card) = panel.active, card.memoryAid?.tip == nil,
           !failedMnemonicWords.contains(card.headword),
           let senses = dictionary?.lookup(prepared.tagged[card.tokenIndex])?.entry.groups.flatMap(\.senses),
           !senses.isEmpty {
            await regenerateMnemonic()
        }
    }

    public func showPhrase() {
        guard wordPanel?.phrase != nil else { return }
        wordPanel?.showsPhrase = true
    }

    public func showWord() {
        wordPanel?.showsPhrase = false
    }

    private func makeWordPanel(range: Range<Int>, in prepared: PreparedText, showsPhrase: Bool) async -> WordPanel {
        let word = await makeWordCard(tokenIndex: range.lowerBound, in: prepared)
        var phrase: PhraseCard?
        if range.count == 1 {
            if let match = coveringPhrase(at: range.lowerBound, in: prepared) {
                phrase = await makePhraseCard(for: match, in: prepared)
            }
        } else {
            phrase = await makePhraseCard(for: range, in: prepared)
        }
        return WordPanel(phrase: phrase, word: word, showsPhrase: showsPhrase && phrase != nil)
    }

    private func makeWordCard(tokenIndex: Int, in prepared: PreparedText) async -> WordCard {
        let token = prepared.tokens[tokenIndex]
        let lookup = dictionary?.lookup(prepared.tagged[tokenIndex])
        let entry = lookup?.entry
        let headword = entry?.word ?? token.headword
        let part = token.partOfSpeech
        let labelled = part.isWord && part != .other ? part : nil
        let senses = SenseFormatting.split(entry?.groups(matching: labelled) ?? [])
        let sentenceIndex = prepared.sentenceIndex(containingToken: tokenIndex)
        let sentence = sentenceIndex.map { prepared.sentences[$0].text } ?? ""
        let translation = ((try? await store.breakdowns.cached(sentence: sentence, modelTag: modelTag)) ?? nil)?.translation
        let mnemonics = (try? await store.mnemonics.mnemonics(for: headword)) ?? []
        return WordCard(
            tokenIndex: tokenIndex,
            surface: token.text,
            headword: headword,
            inflectionNote: lookup?.inflection?.note,
            phonetic: entry?.ipa,
            partOfSpeech: labelled,
            partOfSpeechName: labelled?.name,
            partOfSpeechExplanation: labelled?.explanation,
            primarySenses: senses.primary,
            otherSenses: senses.others,
            forms: entry?.forms ?? [],
            frequencyRank: entry?.rank,
            state: token.state,
            contextSentence: sentence,
            contextTranslation: translation,
            memoryAid: mnemonics.isEmpty ? nil : MemoryAid(
                tip: mnemonics.first { $0.kind == .tip },
                etymology: mnemonics.first { $0.kind == .etymology }
            ),
            isUnknownToDictionary: entry == nil
        )
    }

    /// The longest dictionary phrase that covers `index`, wherever it starts.
    private func coveringPhrase(at index: Int, in prepared: PreparedText) -> PhraseMatch? {
        guard let dictionary else { return nil }
        var best: PhraseMatch?
        var bestLength = 1
        let earliest = max(0, index - ECDictStore.maximumPhraseLength + 1)
        for start in earliest...index {
            guard let match = dictionary.phrase(at: start, in: prepared.tagged), match.tokenRange.contains(index) else { continue }
            if match.length > bestLength {
                best = match
                bestLength = match.length
            }
        }
        return best
    }

    private func makePhraseCard(for match: PhraseMatch, in prepared: PreparedText) async -> PhraseCard {
        let senses = SenseFormatting.split(match.entry.groups)
        let headword = match.entry.word.lowercased()
        return PhraseCard(
            tokenRange: match.tokenRange,
            phrase: phraseText(match.tokenRange, in: prepared),
            headword: headword,
            isInflected: match.isInflected,
            primarySenses: senses.primary,
            otherSenses: senses.others,
            wordGlosses: wordGlosses(for: match.tokenRange, in: prepared),
            isInReview: phraseCardKeys.contains(headword),
            isDictionaryPhrase: true
        )
    }

    /// A selection of several words: the dictionary entry for the whole, else word-by-word glosses only.
    private func makePhraseCard(for range: Range<Int>, in prepared: PreparedText) async -> PhraseCard {
        let tokens = prepared.tagged[range]
        let surface = tokens.map(\.text).joined(separator: " ")
        let lemmas = tokens.map(\.lemma).joined(separator: " ")
        var match = (try? await dictionary?.lookupPhrase(surface)) ?? nil
        var isInflected = false
        if match == nil, lemmas != surface {
            match = (try? await dictionary?.lookupPhrase(lemmas)) ?? nil
            isInflected = match != nil
        }
        let senses = SenseFormatting.split(match.map { SenseFormatting.groups($0.entry.senses) } ?? [])
        let headword = match?.entry.headword.lowercased() ?? surface.lowercased()
        return PhraseCard(
            tokenRange: range,
            phrase: phraseText(range, in: prepared),
            headword: headword,
            isInflected: isInflected,
            primarySenses: senses.primary,
            otherSenses: senses.others,
            wordGlosses: wordGlosses(for: range, in: prepared),
            isInReview: phraseCardKeys.contains(headword),
            isDictionaryPhrase: match != nil
        )
    }

    private func phraseText(_ range: Range<Int>, in prepared: PreparedText) -> String {
        guard let first = range.first, let last = range.last else { return "" }
        return prepared.text(from: prepared.tokens[first].range.lowerBound, to: prepared.tokens[last].range.upperBound)
    }

    private func wordGlosses(for range: Range<Int>, in prepared: PreparedText) -> [WordGloss] {
        var glosses: [WordGloss] = []
        for index in range where prepared.tokens[index].isWord {
            let token = prepared.tokens[index]
            let entry = dictionary?.lookup(prepared.tagged[index])?.entry
            glosses.append(WordGloss(id: index, surface: token.text, headword: entry?.word ?? token.headword, meaning: entry?.summary))
        }
        return glosses
    }

    // MARK: Actions

    /// 「不认识，加入复习」: a card with the source sentence, due today.
    public func addToReview() async {
        guard let prepared, let panel = wordPanel, let sentenceIndex = selectedSentenceIndex else { return }
        let active = panel.active
        let sentence = prepared.sentences[sentenceIndex].text
        let wasInReview = active.isInReview
        do {
            _ = try await store.reviews.addCard(kind: active.kind, key: active.key, sentence: sentence, articleID: currentArticle?.id, at: now)
            if active.kind == .phrase {
                phraseCardKeys.insert(active.key)
            }
            toast = wasInReview ? "已经在复习里了，今天会再复习一次" : "已加入复习"
            await refreshMarks()
            await loadWordPanel()
            await refreshDaily()
        } catch {
            fail(error)
        }
    }

    /// 「认识了」: no longer marked in articles, never served for review.
    public func markKnown() async {
        guard let panel = wordPanel else { return }
        let words: [String] = switch panel.active {
        case .word(let card): [card.headword]
        case .phrase(let card): card.wordGlosses.map(\.headword)
        }
        do {
            for word in words {
                _ = try await store.words.markMastered(word, at: now)
            }
            toast = "记住了，以后不再标色"
            await refreshMarks()
            await loadWordPanel()
        } catch {
            fail(error)
        }
    }

    /// 「太简单，别再标」.
    public func ignoreWord() async {
        guard let panel = wordPanel else { return }
        guard case .word(let card) = panel.active else {
            toast = "词组只能加入复习"
            return
        }
        do {
            _ = try await store.words.markIgnored(card.headword, at: now)
            toast = "已忽略，以后不再标色"
            await refreshMarks()
            await loadWordPanel()
        } catch {
            fail(error)
        }
    }

    /// The learner's own text. It replaces any generated one for good.
    public func saveOwnMnemonic(_ text: String) async {
        guard case .word(let card) = wordPanel?.active else {
            toast = "词组还不能写助记"
            return
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            toast = "先写一句再保存"
            return
        }
        do {
            _ = try await store.mnemonics.save(Mnemonic(word: card.headword, kind: .tip, text: trimmed, source: .user), at: now)
            toast = "你的助记已保存，会一直保留"
            await loadWordPanel()
        } catch {
            fail(error)
        }
    }

    /// 「换一个」: asks the model, caches the answer, and never touches the learner's own text.
    public func regenerateMnemonic() async {
        guard let prepared, case .word(let card) = wordPanel?.active else {
            toast = "词组还不能生成助记"
            return
        }
        guard let model else {
            toast = "模型服务没有启用，暂时不能生成助记"
            return
        }
        if card.memoryAid?.tip?.isUserOverride == true {
            toast = "你自己写的助记会一直保留"
            return
        }
        let senses = dictionary?.lookup(prepared.tagged[card.tokenIndex])?.entry.groups.flatMap(\.senses) ?? []
        guard !senses.isEmpty else {
            toast = "词典里没有这个词，生成不了助记"
            return
        }
        isGeneratingMnemonic = true
        defer { isGeneratingMnemonic = false }
        do {
            let output = try await model.memoryAid(for: card.headword, senses: senses, sentence: card.contextSentence)
            let source = MnemonicSource.model(model.modelTag)
            _ = try await store.mnemonics.save(Mnemonic(word: card.headword, kind: .tip, text: Self.tipText(output), source: source), at: now)
            if let etymology = Self.etymologyText(output) {
                _ = try await store.mnemonics.save(Mnemonic(word: card.headword, kind: .etymology, text: etymology, source: source), at: now)
            }
            failedMnemonicWords.remove(card.headword)
            await loadWordPanel()
        } catch {
            failedMnemonicWords.insert(card.headword)
            fail(error)
        }
    }

    /// The hook, with the word family the model listed under it.
    static func tipText(_ output: MnemonicOutput) -> String {
        output.related.isEmpty ? output.tip : output.tip + "\n同族词：" + output.related.joined(separator: ", ")
    }

    /// Only what the model was sure about: the real word parts, and the origin when it is certain.
    static func etymologyText(_ output: MnemonicOutput) -> String? {
        var parts: [String] = []
        if !output.roots.isEmpty {
            parts.append("构词：" + output.roots.map { "\($0.part)（\($0.meaning)）" }.joined(separator: " + "))
        }
        if let etymology = output.etymology {
            parts.append("词源：" + etymology.text)
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }
}

extension ActiveWordCard {
    /// The kind of review card this makes.
    public var kind: ReviewCardKind {
        switch self {
        case .phrase: .phrase
        case .word: .word
        }
    }
}
