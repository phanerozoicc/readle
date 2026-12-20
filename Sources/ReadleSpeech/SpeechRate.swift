import AVFAudio

/// Maps the speeds the player offers onto `AVSpeechUtterance` rates.
public enum SpeechRate {
    /// Each UI speed and the utterance rate that sounds like it, measured on the built-in English
    /// voices of macOS 26. Rates 0.25 and 0.54 sound about 75% and 125% of a voice's pace at the
    /// default rate, which sounds like 1.0.
    private static let anchors: [(speed: Double, rate: Float)] = [
        (0.75, 0.25),
        (1, AVSpeechUtteranceDefaultSpeechRate),
        (1.25, 0.54),
    ]

    /// The speeds the player cycles through, slowest first.
    public static let speeds: [Double] = anchors.map(\.speed)

    /// The `AVSpeechUtterance.rate` for a UI speed, a multiple of the voice's normal pace.
    /// Speeds outside `speeds` sound like the nearest of them.
    public static func map(_ speed: Double) -> Float {
        let speed = min(max(speed, anchors[0].speed), anchors[2].speed)
        let (from, to) = speed < anchors[1].speed ? (anchors[0], anchors[1]) : (anchors[1], anchors[2])
        let progress = Float((speed - from.speed) / (to.speed - from.speed))
        return from.rate + (to.rate - from.rate) * progress
    }
}
