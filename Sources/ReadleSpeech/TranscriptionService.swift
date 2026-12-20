import AVFAudio
import Speech

/// What one read-aloud came to.
public struct TranscriptionResult: Sendable, Equatable {
    /// What was said, as the system recognized it.
    public let text: String
    /// Seconds of speech, from the first to the last word, without the silence around it.
    public let duration: TimeInterval

    public init(text: String, duration: TimeInterval) {
        self.text = text
        self.duration = duration
    }
}

/// Why a read-aloud could not be transcribed.
public enum TranscriptionError: LocalizedError, Sendable, Equatable {
    /// The system cannot recognize speech on this Mac now.
    case notAvailable
    /// The system does not let Readle recognize speech.
    case denied
    /// No microphone is connected, or the system does not let Readle use it.
    case noMicrophone
    /// The recording ended before any speech was recognized.
    case noSpeechDetected
    /// Recording or recognition stopped for the reason given.
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .notAvailable:
            "这台 Mac 目前无法使用语音识别。"
        case .denied:
            "Readle 没有语音识别权限，请在「系统设置 › 隐私与安全性 › 语音识别」中允许。"
        case .noMicrophone:
            "没有可用的麦克风，或 Readle 没有麦克风权限。请连接麦克风，并在「系统设置 › 隐私与安全性 › 麦克风」中允许。"
        case .noSpeechDetected:
            "没有听到你读的内容，请再读一次。"
        case .failed(let reason):
            "语音识别失败：\(reason)"
        }
    }
}

/// Records the microphone until the reader falls silent and returns what the system recognized.
@MainActor
public final class TranscriptionService: NSObject, SFSpeechRecognitionTaskDelegate {
    /// Whether the system can recognize English speech on this Mac now.
    public nonisolated static var canRecognize: Bool {
        SFSpeechRecognizer(locale: Locale(identifier: "en-US"))?.isAvailable == true
    }

    /// Time without a transcript change that ends a recording once speech was recognized.
    private static let silenceLimit: TimeInterval = 1.5
    /// Loud input this recent keeps the recording going, because the transcript follows speech with a delay.
    private static let loudInput: TimeInterval = 0.3
    /// Longest recording, whether or not speech was recognized.
    private static let durationLimit: TimeInterval = 12

    private let engine = AVAudioEngine()
    private var active: Session?

    /// Asks the system for speech recognition and microphone access. True once it granted both.
    public func requestAuthorization() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        let microphone = await AVAudioApplication.requestRecordPermission()
        return speech && microphone
    }

    /// Called with the transcript so far whenever the system revises it during a recording, the final one
    /// included. Never called with an empty transcript, nor when a recording starts or ends.
    public var onTranscriptChange: (@MainActor (String) -> Void)?

    /// Records until about 1.5 seconds of silence follow recognized speech, or for 12 seconds, and returns what
    /// was recognized. Throws `noSpeechDetected` when that is nothing. `stop()` ends the recording sooner, and
    /// cancelling the calling task ends it and throws `CancellationError`. A new recording ends the one in progress.
    public func recordAndTranscribe(locale: Locale = Locale(identifier: "en-US")) async throws -> TranscriptionResult {
        let session = try start(locale: locale)
        while active === session {
            do {
                try await Task.sleep(for: .milliseconds(100))
            } catch {
                break
            }
            check(session)
        }
        end(session)
        try Task.checkCancellation()
        return try outcome(of: session).get()
    }

    /// Ends the recording in progress, if any, so that `recordAndTranscribe` returns what was recognized so far.
    public func stop() {
        if let active {
            end(active)
        }
    }

    private func start(locale: Locale) throws -> Session {
        stop()
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw TranscriptionError.denied }
        guard AVAudioApplication.shared.recordPermission == .granted else { throw TranscriptionError.noMicrophone }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw TranscriptionError.notAvailable
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw TranscriptionError.noMicrophone }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        recognizer.queue = .main
        let task = recognizer.recognitionTask(with: request, delegate: self)
        let level = InputLevel()
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            level.measure(buffer, at: ProcessInfo.processInfo.systemUptime)
            request.append(buffer)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            task.cancel()
            throw TranscriptionError.failed("无法开始录音：\(error.localizedDescription)")
        }
        let session = Session(
            task: task,
            recognizer: recognizer,
            level: level,
            startedAt: ProcessInfo.processInfo.systemUptime
        )
        active = session
        return session
    }

    /// Ends `session` once the transcript stopped changing and the input grew quiet, or when time ran out.
    private func check(_ session: Session) {
        let now = ProcessInfo.processInfo.systemUptime
        let silent = session.speechDetected
            && now - session.lastUpdate >= Self.silenceLimit
            && now - session.lastLoudInput >= Self.loudInput
        if silent || now - session.startedAt >= Self.durationLimit {
            end(session)
        }
    }

    /// Stops recording. `failure` is the error the recognizer ended it with, if it did.
    private func end(_ session: Session, failure: TranscriptionError? = nil) {
        guard active === session else { return }
        active = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        session.task.cancel()
        session.failure = failure
    }

    private func outcome(of session: Session) -> Result<TranscriptionResult, TranscriptionError> {
        if let failure = session.failure {
            return .failure(failure)
        }
        guard !session.text.isEmpty else { return .failure(.noSpeechDetected) }
        return .success(TranscriptionResult(text: session.text, duration: session.spokenDuration))
    }

    /// The recording that `task` recognizes for, while it is in progress.
    private func session(for task: SFSpeechRecognitionTask) -> Session? {
        guard let active, active.task === task else { return nil }
        return active
    }

    /// Keeps `text` as the transcript so far when it says anything.
    private func receive(_ text: String, in session: Session) {
        let heard = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        session.text = heard
        session.speechDetected = true
        if session.firstUpdate == nil {
            session.firstUpdate = now
        }
        session.lastUpdate = now
        onTranscriptChange?(heard)
    }

    /// The error the recognizer reported, by the domains and codes its SDK documents.
    private static func failure(_ error: (any Error)?) -> TranscriptionError {
        guard let error = error as NSError? else { return .failed("系统没有说明原因") }
        return switch (error.domain, error.code) {
        case ("kLSRErrorDomain", 102): .notAvailable
        case ("kAFAssistantErrorDomain", 1110): .noSpeechDetected
        case ("kAFAssistantErrorDomain", 1700): .denied
        case ("kLSRErrorDomain", 201): .failed("系统听写未开启，请在「系统设置 › 键盘 › 听写」中打开后重试")
        default: .failed("\(error.localizedDescription)（\(error.domain) \(error.code)）")
        }
    }

    public nonisolated func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didHypothesizeTranscription transcription: SFTranscription) {
        MainActor.assumeIsolated {
            if let session = session(for: task) {
                receive(transcription.formattedString, in: session)
            }
        }
    }

    public nonisolated func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishRecognition recognitionResult: SFSpeechRecognitionResult) {
        MainActor.assumeIsolated {
            guard let session = session(for: task) else { return }
            receive(recognitionResult.bestTranscription.formattedString, in: session)
            end(session)
        }
    }

    public nonisolated func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishSuccessfully successfully: Bool) {
        MainActor.assumeIsolated {
            guard let session = session(for: task) else { return }
            end(session, failure: successfully ? nil : Self.failure(task.error))
        }
    }
}

/// One recording in progress.
@MainActor
private final class Session {
    let task: SFSpeechRecognitionTask
    /// Held so that the recognizer outlives `task`.
    private let recognizer: SFSpeechRecognizer
    private let level: InputLevel
    let startedAt: TimeInterval

    var text = ""
    /// The transcript said something.
    var speechDetected = false
    /// The error the recognizer ended the recording with.
    var failure: TranscriptionError?
    /// When the transcript first changed.
    var firstUpdate: TimeInterval?
    /// When the transcript last changed, or the recording started when it never did.
    var lastUpdate: TimeInterval

    init(task: SFSpeechRecognitionTask, recognizer: SFSpeechRecognizer, level: InputLevel, startedAt: TimeInterval) {
        self.task = task
        self.recognizer = recognizer
        self.level = level
        self.startedAt = startedAt
        lastUpdate = startedAt
    }

    /// The last loud input, or the start of the recording when there was none.
    var lastLoudInput: TimeInterval {
        level.interval?.last ?? startedAt
    }

    /// Seconds of speech. The input level times the words themselves when its loud stretch reaches the
    /// transcript. Otherwise the transcript's first and last update stand in: each follows the speech by a
    /// similar delay.
    var spokenDuration: TimeInterval {
        if let loud = level.interval, let firstUpdate, loud.last >= firstUpdate {
            return max(0, loud.last - loud.first)
        }
        guard let firstUpdate else { return 0 }
        return max(0, lastUpdate - firstUpdate)
    }
}

/// The loud moments of one recording's input. Measured on the audio thread, read on the main actor.
private final class InputLevel: @unchecked Sendable {
    private let lock = NSLock()
    private var quietest: Float = .infinity
    private var loud: (first: TimeInterval, last: TimeInterval)?

    /// RMS that counts as speech where there is no noise floor to compare with, about −50 dBFS.
    private static let leastSpeech: Float = 0.003

    /// Takes one buffer into account. Speech is at least `leastSpeech` and 9.5 dB above the quietest buffer so far.
    func measure(_ buffer: AVAudioPCMBuffer, at time: TimeInterval) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        var energy: Float = 0
        for i in 0..<Int(buffer.frameLength) {
            energy += samples[i] * samples[i]
        }
        let rms = (energy / Float(max(buffer.frameLength, 1))).squareRoot()

        lock.lock()
        defer { lock.unlock() }
        quietest = min(quietest, rms)
        guard rms > max(Self.leastSpeech, quietest * 3) else { return }
        loud = (loud?.first ?? time, time)
    }

    /// The first and last loud moment, once there was one.
    var interval: (first: TimeInterval, last: TimeInterval)? {
        lock.lock()
        defer { lock.unlock() }
        return loud
    }
}
