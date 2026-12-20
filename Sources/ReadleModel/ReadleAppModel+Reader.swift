import ReadleCore
import ReadleSpeech

// MARK: - Selection, sentence mode, listening

extension ReadleAppModel {
    /// Opens the word card; a dictionary phrase that covers the token shows first.
    public func selectToken(_ index: Int) async {
        guard let prepared, prepared.tokens.indices.contains(index), prepared.tokens[index].isWord else { return }
        if isSentenceMode, let sentence = prepared.sentenceIndex(containingToken: index) {
            currentSentenceIndex = sentence
        }
        selection = .token(index)
        inspectorTab = .word
        selectionGeneration += 1
        let token = prepared.tokens[index]
        let wasNew = token.mark == .newWord
        if wasNew {
            // Opening the card is the lookup that turns an unseen word into one being learned.
            _ = try? await store.words.recordLookup(token.headword, at: now)
            await refreshMarks()
        }
        await loadWordPanel()
        if settings.autoSpeakOnTap, let wordPanel {
            await speakWord(wordPanel.word.headword)
        }
    }

    /// A selection of two or more tokens: a phrase card, or the sentence when it covers most of one.
    public func selectPhrase(_ range: Range<Int>) async {
        guard let prepared, range.lowerBound >= 0, range.lowerBound < range.upperBound, range.upperBound <= prepared.tokens.count else { return }
        if range.count == 1 {
            await selectToken(range.lowerBound)
            return
        }
        for (index, sentence) in prepared.sentences.enumerated() {
            let words = sentence.tokenRange.filter { prepared.tokens[$0].isWord }
            let covered = words.filter { range.contains($0) }.count
            if !words.isEmpty, Double(covered) / Double(words.count) >= 0.8 {
                await selectSentence(index)
                return
            }
        }
        selection = .phrase(range)
        inspectorTab = .word
        selectionGeneration += 1
        await loadWordPanel()
    }

    public func selectSentence(_ index: Int) async {
        guard let prepared, prepared.sentences.indices.contains(index) else { return }
        selection = .sentence(index)
        inspectorTab = .sentence
        currentSentenceIndex = index
        selectionGeneration += 1
        wordPanel = nil
        await loadSentencePanel(index)
    }

    public func clearSelection() {
        selection = nil
        wordPanel = nil
        sentencePanel = nil
        selectionGeneration += 1
    }

    /// The inspector's two views of the current selection (PRD §16.5).
    public func setInspectorTab(_ tab: InspectorTab) async {
        guard tab != inspectorTab else { return }
        switch tab {
        case .sentence:
            if let index = selectedSentenceIndex {
                await selectSentence(index)
            } else {
                inspectorTab = .sentence
            }
        case .word:
            if let index = selectedSentenceIndex, let prepared,
               let first = prepared.sentences[index].tokenRange.first(where: { prepared.tokens[$0].isWord }) {
                await selectToken(first)
            } else {
                inspectorTab = .word
            }
        }
    }

    /// The sentence the selection is in, or the one sentence mode shows.
    var selectedSentenceIndex: Int? {
        guard let prepared else { return nil }
        return switch selection {
        case .sentence(let index): index
        case .token(let token): prepared.sentenceIndex(containingToken: token)
        case .phrase(let range): prepared.sentenceIndex(containingToken: range.lowerBound)
        case nil: isSentenceMode ? currentSentenceIndex : nil
        }
    }

    // MARK: Sentence mode

    public func enterSentenceMode(at index: Int) async {
        isSentenceMode = true
        await selectSentence(index)
    }

    public func exitSentenceMode() {
        isSentenceMode = false
    }

    public func nextSentence() async {
        guard let prepared, currentSentenceIndex + 1 < prepared.sentences.count else { return }
        await selectSentence(currentSentenceIndex + 1)
    }

    public func previousSentence() async {
        guard currentSentenceIndex > 0 else { return }
        await selectSentence(currentSentenceIndex - 1)
    }

    // MARK: Listening

    /// Reads the article aloud from the current sentence; the spoken sentence follows along in `listening`.
    public func playArticle() {
        guard let prepared, prepared.sentences.indices.contains(currentSentenceIndex) else { return }
        applySpeechSettings()
        let start = prepared.sentences[currentSentenceIndex].range.lowerBound
        follow(speech.speak(prepared.text, from: start), scope: .article, onFinish: nil)
    }

    public func playSentence(_ index: Int) {
        guard let prepared, prepared.sentences.indices.contains(index) else { return }
        currentSentenceIndex = index
        applySpeechSettings()
        follow(speech.speak(prepared.sentences[index].text, from: 0), scope: .sentence(index), onFinish: nil)
    }

    public func pauseListening() {
        speech.pause()
    }

    public func resumeListening() {
        speech.resume()
    }

    public func stopListening() {
        listeningTask?.cancel()
        speech.stop()
        listening = .idle
    }

    /// The speaker button: one word, to its end.
    public func speakWord(_ text: String) async {
        applySpeechSettings()
        listening = ListeningState(phase: .speaking, scope: .word, sentenceIndex: nil, spokenRange: nil)
        do {
            try await speech.speak(text, voice: settings.voiceLocale, rate: settings.speechSpeed)
        } catch {
            toast = Self.message(for: error)
        }
        listening = .idle
    }

    /// Keeps `listening` in step with one speech request.
    func follow(_ events: AsyncStream<SpeechEvent>, scope: ListeningState.Scope, onFinish: (() -> Void)?) {
        listeningTask?.cancel()
        listening = ListeningState(phase: .speaking, scope: scope, sentenceIndex: sentenceIndex(for: scope), spokenRange: nil)
        listeningTask = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                self.handle(event, scope: scope, onFinish: onFinish)
            }
        }
    }

    private func sentenceIndex(for scope: ListeningState.Scope) -> Int? {
        switch scope {
        case .article, .word, .dictation, .review: currentSentenceIndex
        case .sentence(let index): index
        }
    }

    private func handle(_ event: SpeechEvent, scope: ListeningState.Scope, onFinish: (() -> Void)?) {
        switch event {
        case .willSpeak(let range):
            let sentence = scope == .article ? prepared?.sentenceIndex(atUTF16Offset: range.location) : sentenceIndex(for: scope)
            let spoken = scope == .article ? range.location..<(range.location + range.length) : nil
            listening = ListeningState(phase: .speaking, scope: scope, sentenceIndex: sentence, spokenRange: spoken)
            if scope == .article, let sentence {
                currentSentenceIndex = sentence
            }
        case .didPause:
            listening = ListeningState(phase: .paused, scope: scope, sentenceIndex: listening.sentenceIndex, spokenRange: listening.spokenRange)
        case .didResume:
            listening = ListeningState(phase: .speaking, scope: scope, sentenceIndex: listening.sentenceIndex, spokenRange: listening.spokenRange)
        case .didFinish, .didCancel:
            listening = .idle
            onFinish?()
        case .didFail(let error):
            listening = .idle
            toast = Self.message(for: error)
            onFinish?()
        }
    }
}
