import ReadleModel
import ReadleDesign
/// A dictionary gloss as the model writes it, `vi. 去, 走`, or only the glosses when the part of speech is unknown.
struct DictionaryGloss: Equatable {
    /// The abbreviation in front, such as `n.` or `vt.`.
    let partOfSpeech: String?
    /// The meanings, without the part of speech.
    let gloss: String

    init(_ text: String) {
        let parts = text.split(separator: " ", maxSplits: 1)
        if parts.count == 2, parts[0].hasSuffix("."), parts[0].dropLast().allSatisfy({ $0.isASCII && $0.isLetter }) {
            partOfSpeech = String(parts[0])
            gloss = parts[1].trimmingCharacters(in: .whitespaces)
        } else {
            partOfSpeech = nil
            gloss = text
        }
    }
}
