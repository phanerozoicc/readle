import Foundation
import ReadleCore
import ReadleDictionary

/// Why a model's skeleton was not trusted.
public enum BreakdownIssue: String, Sendable, Equatable, Error {
    /// A chunk starts or ends inside a word.
    case misalignedChunk
    case subjectMissing
    case subjectHasNoNounOrPronoun
    case predicateMissing
    case predicateHasNoVerb

    public var message: String {
        switch self {
        case .misalignedChunk: "拆出来的块没有落在单词边界上"
        case .subjectMissing: "没有找出主语（谁）"
        case .subjectHasNoNounOrPronoun: "标成主语的那一块里没有名词或代词"
        case .predicateMissing: "没有找出谓语（做了什么）"
        case .predicateHasNoVerb: "标成谓语的那一块里没有动词"
        }
    }
}

/// Cross-checks a model's skeleton against NaturalLanguage's reading of the sentence (PRD §14.2: structured data wins).
public enum BreakdownValidator {
    public static func validate(_ breakdown: SentenceBreakdown) -> Result<SentenceBreakdown, BreakdownIssue> {
        let sentence = breakdown.sentence
        let words = EnglishTagger().tag(sentence).tokens.filter(\.isWord)
        let starts = Set(words.map { $0.range.lowerBound })
        let ends = Set(words.map { $0.range.upperBound })

        var cursor = sentence.startIndex
        var cores: [Range<Int>] = []
        for chunk in breakdown.skeleton {
            guard let found = sentence.range(of: chunk.text, range: cursor..<sentence.endIndex) else {
                return .failure(.misalignedChunk)
            }
            cursor = found.upperBound
            let core = self.core(found, in: sentence)
            if core.lowerBound < core.upperBound, !starts.contains(core.lowerBound) || !ends.contains(core.upperBound) {
                return .failure(.misalignedChunk)
            }
            cores.append(core)
        }

        func tags(in core: Range<Int>) -> [PartOfSpeech] {
            words.filter { core.lowerBound <= $0.range.lowerBound && $0.range.upperBound <= core.upperBound }.map(\.partOfSpeech)
        }
        let labelled: [(GrammarTerm, Range<Int>)] = zip(breakdown.skeleton, cores).map { ($0.term, $1) }
        let subjects = labelled.filter { $0.0 == .subject }
        let predicates = labelled.filter { $0.0 == .predicate }
        let hasNounOrPronoun = words.contains { $0.partOfSpeech == .noun || $0.partOfSpeech == .pronoun }
        let hasVerb = words.contains { $0.partOfSpeech == .verb }
        // The tagger is trusted about a subject only when it found a noun or pronoun, and about a predicate when it
        // found a verb. An imperative has no subject chunk.
        if hasNounOrPronoun, words.first?.partOfSpeech != .verb {
            if subjects.isEmpty {
                return .failure(.subjectMissing)
            }
            let named = subjects.contains { pair in
                tags(in: pair.1).contains { $0 == .noun || $0 == .pronoun }
            }
            if !named {
                return .failure(.subjectHasNoNounOrPronoun)
            }
        }
        if hasVerb {
            if predicates.isEmpty {
                return .failure(.predicateMissing)
            }
            let acting = predicates.contains { pair in
                tags(in: pair.1).contains(.verb)
            }
            if !acting {
                return .failure(.predicateHasNoVerb)
            }
        }
        return .success(breakdown)
    }

    /// The chunk without the punctuation or quotes around it, in UTF-16 offsets.
    private static func core(_ range: Range<String.Index>, in sentence: String) -> Range<Int> {
        var start = range.lowerBound
        var end = range.upperBound
        while start < end, !isContent(sentence[start]) {
            start = sentence.index(after: start)
        }
        while end > start, !isContent(sentence[sentence.index(before: end)]) {
            end = sentence.index(before: end)
        }
        return sentence.utf16.distance(from: sentence.startIndex, to: start)..<sentence.utf16.distance(from: sentence.startIndex, to: end)
    }

    private static func isContent(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }
}
