import AVFAudio

/// The English accents Readle speaks in. The raw value is the language tag of their voices.
public enum SpeechAccent: String, Codable, Sendable, CaseIterable, Identifiable {
    /// British English, the default for pronunciation.
    case british = "en-GB"
    /// American English.
    case american = "en-US"

    public var id: String { rawValue }
}

/// A system voice installed for one accent.
public struct SpeechVoice: Identifiable, Hashable, Sendable {
    public let identifier: String
    public let name: String
    public let accent: SpeechAccent
    public let quality: AVSpeechSynthesisVoiceQuality

    public var id: String { identifier }

    init(_ voice: AVSpeechSynthesisVoice, accent: SpeechAccent) {
        identifier = voice.identifier
        name = voice.name
        self.accent = accent
        quality = voice.quality
    }

    /// Orders system voices installed for one accent, the best for learning pronunciation first:
    /// by quality, then standard voices before reduced, legacy and novelty ones.
    static func bestFirst(_ voices: [AVSpeechSynthesisVoice]) -> [AVSpeechSynthesisVoice] {
        voices.enumerated()
            .sorted { lhs, rhs in
                let (lhsRank, rhsRank) = (rank(lhs.element), rank(rhs.element))
                return lhsRank == rhsRank ? lhs.offset < rhs.offset : lhsRank > rhsRank
            }
            .map(\.element)
    }

    private static func rank(_ voice: AVSpeechSynthesisVoice) -> (quality: Int, fidelity: Int) {
        let identifier = voice.identifier
        let isLegacy = voice.voiceTraits.contains(.isNoveltyVoice)
            || identifier.hasPrefix("com.apple.eloquence.")
            || identifier.hasPrefix("com.apple.speech.synthesis.voice.")
        let isReduced = identifier.contains(".super-compact.")
        return (voice.quality.rawValue, isLegacy ? 0 : isReduced ? 1 : 2)
    }
}
