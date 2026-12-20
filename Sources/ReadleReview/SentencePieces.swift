import Foundation
import ReadleModel
import ReadleDesign

/// Why a word of a laid-out sentence stands out.
enum WordTone {
    /// Said or written correctly.
    case correct
    /// The word to look at: an answer just revealed, or one that was not said correctly.
    case focus
}

/// Where a blanked word goes, with the punctuation written around it.
struct SentenceGap: Hashable {
    /// How many letters the word has.
    let letters: Int
    /// Punctuation right before the gap, such as `(`.
    let prefix: String
    /// Punctuation right after it, such as `).`.
    let suffix: String

    /// The answer written back in its place.
    func filled(with answer: String) -> String {
        prefix + answer + suffix
    }
}

/// One piece of a sentence laid out by `FlowLayout`.
enum SentencePiece: Hashable {
    /// A word as written, punctuation included.
    case word(String)
    /// A word that stands out.
    case marked(String, tone: WordTone)
    /// A blanked word.
    case gap(SentenceGap)
}

enum SentencePieces {
    /// Splits `prompt`, which holds one blank, into its words and a gap the size of `answer`.
    static func blanked(_ prompt: String, answer: String) -> [SentencePiece] {
        guard let blank = prompt.range(of: ReviewQuestionOutput.blank) else { return plain(prompt) }
        let before = prompt[..<blank.lowerBound]
        let after = prompt[blank.upperBound...]
        var pieces = words(in: before)
        var prefix = ""

        if let last = before.last, !last.isWhitespace, case .word(let text)? = pieces.last {
            if let end = text.lastIndex(where: { !isPunctuation($0) }) {
                prefix = String(text[text.index(after: end)...])
                pieces[pieces.count - 1] = .word(String(text[...end]))
            } else {
                prefix = text
                pieces.removeLast()
            }
        }

        let suffix = after.prefix(while: isPunctuation)
        let gap = SentenceGap(letters: letterCount(of: answer), prefix: prefix, suffix: String(suffix))
        return pieces + [.gap(gap)] + words(in: after.dropFirst(suffix.count))
    }

    /// The words of `sentence` as written.
    static func plain(_ sentence: String) -> [SentencePiece] {
        words(in: sentence)
    }

    /// `pieces` with the gap filled by `answer`.
    static func filled(_ pieces: [SentencePiece], with answer: String, tone: WordTone) -> [SentencePiece] {
        pieces.map { piece in
            if case .gap(let gap) = piece { return .marked(gap.filled(with: answer), tone: tone) }
            return piece
        }
    }

    /// The words of `sentence`, with the first occurrence of `target` standing out.
    static func marking(_ target: String, in sentence: String, tone: WordTone) -> [SentencePiece] {
        guard let targetRange = sentence.range(of: target, options: .caseInsensitive) else {
            return plain(sentence)
        }
        return sentence.split(whereSeparator: \.isWhitespace).map { word in
            let range = word.startIndex..<word.endIndex
            return range.overlaps(targetRange) ? .marked(String(word), tone: tone) : .word(String(word))
        }
    }

    /// The words of `sentence`, each standing out as said correctly or not, the way `result` scored them.
    static func shadowing(_ sentence: String, result: SpeechComparisonResult) -> [SentencePiece] {
        var matched = result.targetWordMatched[...]
        return sentence.split(whereSeparator: \.isWhitespace).map { token in
            let own = matched.prefix(SpeechComparison.words(in: String(token)).count)
            matched = matched.dropFirst(own.count)
            if own.isEmpty { return .word(String(token)) }
            return .marked(String(token), tone: own.allSatisfy { $0 } ? .correct : .focus)
        }
    }

    /// What VoiceOver reads for the sentence: its words, and each gap with its letter count.
    static func speechLabel(for pieces: [SentencePiece]) -> String {
        pieces.map { piece in
            switch piece {
            case .word(let word), .marked(let word, _): word
            case .gap(let gap): "\(gap.prefix)空缺，\(gap.letters) 个字母\(gap.suffix)"
            }
        }.joined(separator: " ")
    }

    private static func words(in text: some StringProtocol) -> [SentencePiece] {
        text.split(whereSeparator: \.isWhitespace).map { .word(String($0)) }
    }

    private static func letterCount(of word: some StringProtocol) -> Int {
        word.unicodeScalars.filter { CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0) }.count
    }

    private static func isPunctuation(_ character: Character) -> Bool {
        !character.isLetter && !character.isNumber && !character.isWhitespace
    }
}
