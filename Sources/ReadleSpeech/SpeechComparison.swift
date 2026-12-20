import Foundation

/// A word as `SpeechComparison` compares it, and where it is in the text it came from.
public struct SpeechWord: Sendable, Equatable {
    /// The word lowercased and without accents or punctuation, the form that is compared.
    public let text: String
    /// Where the word is in its text: a UTF-16 range from its first to its last character.
    public let range: NSRange

    public init(text: String, range: NSRange) {
        self.text = text
        self.range = range
    }
}

/// How well a read-aloud matches its sentence.
public struct SpeechComparisonResult: Sendable, Equatable {
    /// Words of the target that were said correctly.
    public let matchedWords: Int
    /// Words in the target.
    public let totalWords: Int
    /// For each target word, in the order `SpeechComparison.words(in:)` lists it, whether it was said correctly.
    public let targetWordMatched: [Bool]
    /// `matchedWords` out of `totalWords`, in whole percent.
    public let percent: Int
    /// Target words that were not said correctly, in target order. A word said in place of another is missing.
    public let missing: [String]
    /// Said words that the target does not have, in the order said. A word said in place of another is extra.
    public let extra: [String]

    public init(matchedWords: Int, totalWords: Int, targetWordMatched: [Bool], percent: Int, missing: [String], extra: [String]) {
        self.matchedWords = matchedWords
        self.totalWords = totalWords
        self.targetWordMatched = targetWordMatched
        self.percent = percent
        self.missing = missing
        self.extra = extra
    }
}

public enum SpeechComparison {
    /// Compares what was recognized with the target word by word. Both are lowercased, stripped of accents
    /// and punctuation, with dashes and slashes splitting a word and apostrophes joining it. The words are
    /// then aligned in order by edit distance, which pairs each said word with the target word at its place
    /// or with none.
    public static func score(target: String, recognized: String) -> SpeechComparisonResult {
        let targetWords = words(in: target)
        let saidWords = words(in: recognized)
        let aligned = align(targetWords.map(\.text), saidWords.map(\.text))
        let percent = targetWords.isEmpty ? 0 : Int((Double(aligned.matched) / Double(targetWords.count) * 100).rounded())
        return SpeechComparisonResult(
            matchedWords: aligned.matched,
            totalWords: targetWords.count,
            targetWordMatched: aligned.targetMatched,
            percent: percent,
            missing: aligned.missing.reversed(),
            extra: aligned.extra.reversed()
        )
    }

    /// The words of `text` in text order, in the form `score` compares them: lowercased, without accents,
    /// with dashes and slashes splitting a word and apostrophes joining it.
    public static func words(in text: String) -> [SpeechWord] {
        var words: [SpeechWord] = []
        var word = String.UnicodeScalarView()
        var start = 0
        var end = 0
        var offset = 0
        for character in text {
            let width = character.utf16.count
            let folded = character.isASCII ? character.lowercased()
                : character.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            for scalar in folded.unicodeScalars {
                if separates(scalar) {
                    closeWord()
                } else if wordCharacters.contains(scalar) {
                    if word.isEmpty {
                        start = offset
                    }
                    word.append(scalar)
                    end = offset + width
                }
            }
            offset += width
        }
        closeWord()
        return words

        func closeWord() {
            guard !word.isEmpty else { return }
            words.append(SpeechWord(text: String(word), range: NSRange(location: start, length: end - start)))
            word.removeAll(keepingCapacity: true)
        }
    }

    /// Characters that form a word: letters, digits and the marks that complete them. Every other character
    /// either separates words or drops out.
    private static let wordCharacters = CharacterSet.letters.union(.decimalDigits).union(.nonBaseCharacters)

    /// Whether `scalar` separates the word before it from the one after.
    private static func separates(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace || scalar == "/" || scalar.properties.generalCategory == .dashPunctuation
    }

    /// Pairs `target` with `said` by edit distance: each paired word that differs, each unpaired target word and
    /// each unpaired said word costs one. `missing` and `extra` come back in reverse order.
    private static func align(_ target: [String], _ said: [String]) -> (matched: Int, targetMatched: [Bool], missing: [String], extra: [String]) {
        let columns = said.count + 1
        // distance[i * columns + j] is the cost of aligning target[..<i] with said[..<j].
        var distance = [Int](repeating: 0, count: (target.count + 1) * columns)
        for i in 1..<target.count + 1 {
            distance[i * columns] = i
        }
        for j in 1..<columns {
            distance[j] = j
        }
        for i in 1..<target.count + 1 {
            for j in 1..<columns {
                distance[i * columns + j] = min(
                    distance[(i - 1) * columns + j - 1] + (target[i - 1] == said[j - 1] ? 0 : 1),
                    distance[(i - 1) * columns + j] + 1,
                    distance[i * columns + j - 1] + 1
                )
            }
        }

        var i = target.count
        var j = said.count
        var targetMatched = [Bool](repeating: false, count: target.count)
        var missing: [String] = []
        var extra: [String] = []
        while i > 0 || j > 0 {
            let here = distance[i * columns + j]
            let above = i > 0 ? distance[(i - 1) * columns + j] : nil
            let before = j > 0 ? distance[i * columns + j - 1] : nil
            let same = i > 0 && j > 0 && target[i - 1] == said[j - 1]
            if same, here == distance[(i - 1) * columns + j - 1] {
                targetMatched[i - 1] = true
                i -= 1
                j -= 1
            } else if let above, here == above + 1 {
                missing.append(target[i - 1])
                i -= 1
            } else if let before, here == before + 1 {
                extra.append(said[j - 1])
                j -= 1
            } else {
                missing.append(target[i - 1])
                extra.append(said[j - 1])
                i -= 1
                j -= 1
            }
        }
        let matched = targetMatched.reduce(0) { $0 + ($1 ? 1 : 0) }
        return (matched, targetMatched, missing, extra)
    }
}
