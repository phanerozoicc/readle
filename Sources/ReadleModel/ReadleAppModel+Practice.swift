import ReadleCore
import ReadleSpeech

// MARK: - Dictation (PRD §15)

extension ReadleAppModel {
    /// A sentence of the current article with one new word blanked, read aloud.
    public func startDictation() async {
        guard let article = currentArticle, let prepared else {
            toast = "先打开一篇文章"
            return
        }
        _ = article
        stopListening()
        dictationUsedSentences = []
        await presentDictationItem(prepared: prepared, typed: "", verdict: nil, done: 0, correct: 0)
    }

    private func presentDictationItem(prepared: PreparedText, typed: String, verdict: DictationVerdict?, done: Int, correct: Int) async {
        let candidates = prepared.sentences.filter { !dictationUsedSentences.contains($0.id) && $0.unknownWordCount > 0 }
        guard let sentence = candidates.first else {
            dictation = nil
            toast = "这篇的听写练完了"
            return
        }
        dictationUsedSentences.insert(sentence.id)
        dictation = DictationSession(
            item: await makeDictationItem(sentence: sentence, in: prepared),
            typed: typed, verdict: verdict, done: done, correct: correct
        )
        replayDictation()
    }

    /// The blanked word: the first unknown content word of the sentence.
    private func makeDictationItem(sentence: ReaderSentence, in prepared: PreparedText) async -> DictationItem {
        let content: Set<PartOfSpeech> = [.noun, .verb, .adjective, .adverb]
        let unknown = sentence.tokenRange.filter { prepared.tokens[$0].isUnknown }
        let target = unknown.first { content.contains(prepared.tokens[$0].partOfSpeech) && !prepared.tokens[$0].isProperNoun }
            ?? unknown.first
            ?? sentence.tokenRange.first { prepared.tokens[$0].isWord }
            ?? sentence.tokenRange.lowerBound
        let token = prepared.tokens[target]
        let meaning = (try? await dictionary?.lookup(token.headword)).flatMap { Self.meaning(of: $0.entry) }
        return DictationItem(
            id: sentence.id,
            sentence: sentence.text,
            prompt: TextBlanking.blank(token.range.lowerBound - sentence.range.lowerBound..<token.range.upperBound - sentence.range.lowerBound, in: sentence.text),
            answer: token.text,
            headword: token.headword,
            meaning: meaning
        )
    }

    /// Plays the whole sentence again.
    public func replayDictation() {
        guard let dictation else { return }
        applySpeechSettings()
        follow(speech.speak(dictation.item.sentence, from: 0), scope: .dictation, onFinish: nil)
    }

    public func typeDictation(_ text: String) {
        dictation?.typed = text
    }

    /// Right when the typed word matches ignoring case and surrounding whitespace.
    public func checkDictation() {
        guard var session = dictation, session.verdict == nil else { return }
        let typed = session.typed.trimmingCharacters(in: .whitespacesAndNewlines)
        session.verdict = typed.caseInsensitiveCompare(session.item.answer) == .orderedSame ? .correct : .wrong
        dictation = session
    }

    public func nextDictation() async {
        guard var session = dictation, let prepared else { return }
        if session.verdict != nil {
            session.done += 1
            if session.verdict == .correct {
                session.correct += 1
            }
        }
        dictationUsedSentences.insert(session.item.id)
        await presentDictationItem(prepared: prepared, typed: "", verdict: nil, done: session.done, correct: session.correct)
    }

    public func endDictation() {
        stopListening()
        dictation = nil
    }
}

// MARK: - Shadowing (PRD §15)

extension ReadleAppModel {
    /// Plays the sentence; `recordShadowing()` then compares what was read aloud with it.
    public func startShadowing(sentence: String) {
        stopListening()
        shadowing = ShadowingSession(sentence: sentence, status: .playing)
        applySpeechSettings()
        follow(speech.speak(sentence, from: 0), scope: .sentence(currentSentenceIndex), onFinish: { [weak self] in
            self?.shadowing?.status = .ready
        })
    }

    public func replayShadowing() {
        guard let shadowing else { return }
        startShadowing(sentence: shadowing.sentence)
    }

    /// Microphone, system recognition, then the word-by-word comparison.
    public func recordShadowing() async {
        guard let session = shadowing else { return }
        switch session.status {
        case .playing, .recording:
            return
        case .ready, .compared, .failed:
            break
        }
        guard let transcription = services.transcription else {
            shadowing?.status = .failed("这台 Mac 没有语音识别服务")
            return
        }
        guard transcription.isAvailable else {
            shadowing?.status = .failed("这台 Mac 目前无法使用语音识别")
            return
        }
        stopListening()
        shadowing?.status = .recording(isStopping: false, heard: nil)
        guard await transcription.requestAuthorization() else {
            shadowing?.status = .failed("需要麦克风和语音识别权限，请在「系统设置 › 隐私与安全性」里允许")
            return
        }
        guard var current = shadowing, case .recording = current.status else { return }
        transcription.onTranscriptChange = { [weak self] heard in
            guard case .recording(let stopping, _)? = self?.shadowing?.status else { return }
            self?.shadowing?.status = .recording(isStopping: stopping, heard: heard)
        }
        do {
            let result = try await transcription.recordAndTranscribe()
            transcription.onTranscriptChange = nil
            guard var session = shadowing, case .recording = session.status else { return }
            session.status = .compared(SpeechComparison.score(target: session.sentence, recognized: result.text))
            shadowing = session
        } catch is CancellationError {
            transcription.onTranscriptChange = nil
        } catch {
            transcription.onTranscriptChange = nil
            guard var session = shadowing, case .recording = session.status else { return }
            session.status = .failed(Self.message(for: error))
            shadowing = session
        }
    }

    /// Ends the recording early; the recognition result so far still lands.
    public func stopShadowing() {
        guard let session = shadowing, case .recording(let stopping, let heard) = session.status, !stopping else { return }
        shadowing?.status = .recording(isStopping: true, heard: heard)
        services.transcription?.stop()
    }

    /// Leaves shadowing: stops the recording and the playback, forgets the session.
    public func endShadowing() {
        services.transcription?.stop()
        stopListening()
        shadowing = nil
    }
}
