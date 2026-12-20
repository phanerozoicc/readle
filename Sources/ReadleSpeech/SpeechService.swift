import AVFAudio
import Observation

/// What happened to a speech request, in the order it happened.
public enum SpeechEvent: Sendable, Equatable {
    /// The synthesizer is about to speak `range`, a UTF-16 range in the text passed to `speak`.
    case willSpeak(NSRange)
    case didPause
    case didResume
    /// The whole text was spoken.
    case didFinish
    /// `stop()` ended the request, or another request replaced it.
    case didCancel
    case didFail(SpeechError)
}

public enum SpeechError: Error, Sendable, Equatable {
    /// The text to speak is blank, or `from` is at or past its end.
    case nothingToSpeak
    /// The system stopped the speech before the text ended.
    case interrupted
}

/// Whether speech is idle, playing or paused.
public enum SpeechPhase: Sendable, Equatable {
    case idle, speaking, paused
}

public struct SpeechRequestID: Hashable, Sendable {
    fileprivate let value: Int
}

/// One `SpeechService.speak` call.
public struct SpeechRequest: Sendable {
    /// Equal to `SpeechService.activeRequestID` while this request is the one speaking.
    public let id: SpeechRequestID
    /// The request's events, ending with `didFinish`, `didCancel` or `didFail`.
    public let events: AsyncStream<SpeechEvent>
}

/// Speaks text with the installed English system voices and reports each range as it is about to be spoken.
@MainActor
@Observable
public final class SpeechService: NSObject, AVSpeechSynthesizerDelegate {
    /// Accent used by `speak` when its call passes none. British by default.
    public var accent: SpeechAccent = .british
    /// Speed of new speech as a multiple of the voice's normal pace, one of `SpeechRate.speeds`.
    public var speed: Double = 1
    /// Identifier of the voice to prefer for each accent. An identifier that is not installed
    /// falls back to the best installed voice.
    public var preferredVoiceIdentifiers: [SpeechAccent: String] = [:]

    public private(set) var phase: SpeechPhase = .idle
    /// The request that is speaking or paused.
    public private(set) var activeRequestID: SpeechRequestID?
    /// The range of the active request's text that is being spoken.
    public private(set) var spokenRange: NSRange?

    private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var voiceListObserver: (any NSObjectProtocol)?
    /// Nil until first used and whenever the system reports that its voices changed; loading takes about 100 ms.
    @ObservationIgnored private var installedVoices: [AVSpeechSynthesisVoice]?
    @ObservationIgnored private var active: Active?
    @ObservationIgnored private var lastRequestID = 0

    private struct Active {
        let utterance: AVSpeechUtterance
        let utf16Length: Int
        /// UTF-16 offset of the utterance text inside the text passed to `speak`.
        let offset: Int
        let continuation: AsyncStream<SpeechEvent>.Continuation
    }

    public override init() {
        super.init()
        synthesizer.delegate = self
        voiceListObserver = NotificationCenter.default.addObserver(
            forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.installedVoices = nil }
        }
    }

    deinit {
        if let voiceListObserver {
            NotificationCenter.default.removeObserver(voiceListObserver)
        }
    }

    /// Speaks `text` from UTF-16 offset `from` up to its end, replacing any speech in progress.
    /// An offset inside a character starts at that character. Ranges reported for the request are UTF-16 offsets in `text`.
    @discardableResult
    public func speak(_ text: String, from offset: Int = 0, accent: SpeechAccent? = nil) -> SpeechRequest {
        stop()
        lastRequestID += 1
        let id = SpeechRequestID(value: lastRequestID)
        let (events, continuation) = AsyncStream.makeStream(of: SpeechEvent.self)

        let start = min(max(offset, 0), text.utf16.count)
        let rest = Range(NSRange(location: start, length: text.utf16.count - start), in: text).map { text[$0] } ?? text[..<text.startIndex]
        guard rest.contains(where: { !$0.isWhitespace }) else {
            continuation.yield(.didFail(.nothingToSpeak))
            continuation.finish()
            return SpeechRequest(id: id, events: events)
        }

        let accent = accent ?? self.accent
        let utterance = AVSpeechUtterance(string: String(rest))
        utterance.rate = SpeechRate.map(speed)
        utterance.voice = systemVoice(for: accent) ?? AVSpeechSynthesisVoice(language: accent.rawValue)

        active = Active(
            utterance: utterance,
            utf16Length: rest.utf16.count,
            offset: text[..<rest.startIndex].utf16.count,
            continuation: continuation
        )
        phase = .speaking
        activeRequestID = id
        synthesizer.speak(utterance)
        return SpeechRequest(id: id, events: events)
    }

    /// Pauses right away. `resume()` continues from the same point.
    public func pause() {
        guard phase == .speaking, let active, synthesizer.pauseSpeaking(at: .immediate) else { return }
        phase = .paused
        active.continuation.yield(.didPause)
    }

    /// Continues speech paused with `pause()`.
    public func resume() {
        guard phase == .paused, let active, synthesizer.continueSpeaking() else { return }
        phase = .speaking
        active.continuation.yield(.didResume)
    }

    /// Ends the active request, if any.
    public func stop() {
        guard let current = active else { return }
        active = nil
        synthesizer.stopSpeaking(at: .immediate)
        conclude(current, with: .didCancel)
    }

    /// The system voices installed for `accent`, the best first.
    public func voices(for accent: SpeechAccent) -> [SpeechVoice] {
        systemVoices(for: accent).map { SpeechVoice($0, accent: accent) }
    }

    /// The voice `speak` uses for `accent`.
    public func voice(for accent: SpeechAccent) -> SpeechVoice? {
        systemVoice(for: accent).map { SpeechVoice($0, accent: accent) }
    }

    private func systemVoice(for accent: SpeechAccent) -> AVSpeechSynthesisVoice? {
        let ranked = systemVoices(for: accent)
        if let preferred = preferredVoiceIdentifiers[accent], let voice = ranked.first(where: { $0.identifier == preferred }) {
            return voice
        }
        return ranked.first
    }

    private func systemVoices(for accent: SpeechAccent) -> [AVSpeechSynthesisVoice] {
        let installed: [AVSpeechSynthesisVoice]
        if let installedVoices {
            installed = installedVoices
        } else {
            installed = AVSpeechSynthesisVoice.speechVoices()
            self.installedVoices = installed
        }
        return SpeechVoice.bestFirst(installed.filter { $0.language == accent.rawValue })
    }

    /// Ends the active request when it is the one speaking `utterance`.
    private func endActive(matching utterance: AVSpeechUtterance, with event: SpeechEvent) {
        guard let current = active, current.utterance === utterance else { return }
        active = nil
        conclude(current, with: event)
    }

    /// Sends `event` as the last event of `request`, which is no longer the active request.
    private func conclude(_ request: Active, with event: SpeechEvent) {
        phase = .idle
        activeRequestID = nil
        spokenRange = nil
        request.continuation.yield(event)
        request.continuation.finish()
    }

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        MainActor.assumeIsolated {
            guard let active, active.utterance === utterance else { return }
            let upper = characterRange.location + characterRange.length
            guard characterRange.location >= 0, characterRange.length > 0, upper <= active.utf16Length else { return }
            let range = NSRange(location: characterRange.location + active.offset, length: characterRange.length)
            spokenRange = range
            active.continuation.yield(.willSpeak(range))
        }
    }

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        MainActor.assumeIsolated {
            endActive(matching: utterance, with: .didFinish)
        }
    }

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        MainActor.assumeIsolated {
            endActive(matching: utterance, with: .didFail(.interrupted))
        }
    }
}
