import Foundation
import ReadleCore
import ReadleDictionary

/// Which text of an article the reader shows.
public enum ArticleVariant: String, Sendable, Codable, CaseIterable, Identifiable {
    case original
    case rewritten

    public var id: String { rawValue }

    public var name: String {
        self == .original ? "原文" : "改写版"
    }
}

/// What the article draws on a word.
public enum WordMark: String, Sendable, Codable, Hashable {
    case none
    /// An unseen word beyond the learner's vocabulary: underlined.
    case newWord
    /// Looked up or in review: tinted.
    case learning
}

/// One word of a prepared article with everything the reader and the word card need.
public struct ReaderToken: Sendable, Equatable, Identifiable, Hashable {
    public let id: Int
    public let text: String
    public let lemma: String
    /// The dictionary headword behind the form; `went` gives `go`.
    public let headword: String
    public let partOfSpeech: PartOfSpeech
    /// UTF-16 offsets into `PreparedText.text`.
    public let range: Range<Int>
    /// Frequency rank of the headword; nil when the dictionary has none.
    public let rank: Int?
    public let isProperNoun: Bool
    public let isWord: Bool
    public internal(set) var isUnknown: Bool
    public internal(set) var state: WordState
    public internal(set) var mark: WordMark

    public var isContraction: Bool {
        text.contains("'") || text.contains("\u{2019}")
    }

    init(
        id: Int, text: String, lemma: String, headword: String, partOfSpeech: PartOfSpeech, range: Range<Int>,
        rank: Int?, isProperNoun: Bool, isWord: Bool, isUnknown: Bool, state: WordState, mark: WordMark
    ) {
        self.id = id
        self.text = text
        self.lemma = lemma
        self.headword = headword
        self.partOfSpeech = partOfSpeech
        self.range = range
        self.rank = rank
        self.isProperNoun = isProperNoun
        self.isWord = isWord
        self.isUnknown = isUnknown
        self.state = state
        self.mark = mark
    }
}

public struct ReaderSentence: Sendable, Equatable, Identifiable {
    public let id: Int
    public let text: String
    /// UTF-16 offsets into `PreparedText.text`.
    public let range: Range<Int>
    public let tokenRange: Range<Int>
    public let unknownWordCount: Int
}

/// One article text, tagged and marked against the learner's vocabulary.
public struct PreparedText: Sendable, Equatable {
    public let variant: ArticleVariant
    public let text: String
    public let tokens: [ReaderToken]
    public let sentences: [ReaderSentence]
    /// Measured against the vocabulary the learner had when the text was prepared or last remarked.
    public let difficulty: DifficultyReport
    /// The tagger's own tokens, for the dictionary's phrase and inflection lookups.
    let tagged: [TaggedToken]

    public var unknownWords: [ReaderToken] {
        var result: [ReaderToken] = []
        for token in tokens where token.isWord && token.isUnknown {
            result.append(token)
        }
        return result
    }

    /// Tags `text`, resolves every word through the dictionary, and marks words against `ceiling` known words.
    public static func prepare(
        _ text: String,
        variant: ArticleVariant,
        dictionary: (any DictionaryService)?,
        states: [String: WordState],
        ceiling: Int
    ) -> PreparedText {
        let tagged = EnglishTagger().tag(text)
        let sentenceStarts = Set(tagged.sentences.map { $0.tokenRange.lowerBound })
        var tokens: [ReaderToken] = []
        tokens.reserveCapacity(tagged.tokens.count)
        for (index, tag) in tagged.tokens.enumerated() {
            let lookup = tag.isWord ? dictionary?.lookup(tag) : nil
            let headword = (lookup?.entry.word ?? tag.lemma).lowercased()
            let capitalized = tag.text.first?.isUppercase == true
            let isProperNoun = tag.isWord && (lookup?.entry.word.first?.isUppercase == true || (lookup == nil && capitalized && !sentenceStarts.contains(index)))
            let rank = lookup?.entry.rank
            let state = states[headword] ?? .unseen
            let isUnknown = isUnknownWord(
                state: state, rank: rank, partOfSpeech: tag.partOfSpeech, isProperNoun: isProperNoun,
                isContraction: tag.text.contains("'") || tag.text.contains("\u{2019}"), ceiling: ceiling
            )
            tokens.append(ReaderToken(
                id: index, text: tag.text, lemma: tag.lemma, headword: headword, partOfSpeech: tag.partOfSpeech,
                range: tag.range, rank: rank, isProperNoun: isProperNoun, isWord: tag.isWord, isUnknown: isUnknown,
                state: state, mark: mark(for: state, isUnknown: isUnknown)
            ))
        }
        return PreparedText(
            variant: variant, text: text, tokens: tokens, sentences: tagged.sentences.enumerated().map { sentence($0, tokens: tokens) },
            difficulty: difficulty(of: tokens), tagged: tagged.tokens
        )
    }

    /// The same text after word states or the vocabulary estimate changed.
    public func remarked(states: [String: WordState], ceiling: Int) -> PreparedText {
        let tokens = self.tokens.map { token in
            let state = states[token.headword] ?? .unseen
            let isUnknown = Self.isUnknownWord(
                state: state, rank: token.rank, partOfSpeech: token.partOfSpeech, isProperNoun: token.isProperNoun,
                isContraction: token.isContraction, ceiling: ceiling
            )
            var copy = token
            copy.state = state
            copy.isUnknown = isUnknown
            copy.mark = Self.mark(for: state, isUnknown: isUnknown)
            return copy
        }
        return PreparedText(
            variant: variant, text: text, tokens: tokens,
            sentences: sentences.map { existing in
                ReaderSentence(
                    id: existing.id, text: existing.text, range: existing.range, tokenRange: existing.tokenRange,
                    unknownWordCount: tokens[existing.tokenRange].filter(\.isUnknown).count
                )
            },
            difficulty: Self.difficulty(of: tokens), tagged: tagged
        )
    }

    public func tokenIndex(atUTF16Offset offset: Int) -> Int? {
        tokens.firstIndex { $0.range.contains(offset) }
    }

    public func sentenceIndex(atUTF16Offset offset: Int) -> Int? {
        sentences.firstIndex { $0.range.contains(offset) }
    }

    public func sentenceIndex(containingToken index: Int) -> Int? {
        sentences.firstIndex { $0.tokenRange.contains(index) }
    }

    /// The article text between the starts of two token offsets, as written.
    public func text(from start: Int, to end: Int) -> String {
        guard let lower = text.utf16.index(text.utf16.startIndex, offsetBy: start, limitedBy: text.utf16.endIndex),
              let upper = text.utf16.index(text.utf16.startIndex, offsetBy: end, limitedBy: text.utf16.endIndex) else {
            return ""
        }
        return String(decoding: text.utf16[lower..<upper], as: UTF16.self)
    }

    /// A word is unknown when it is still being learned and lies beyond the learner's vocabulary by frequency rank,
    /// or has no rank at all, unless it is a proper noun, a number, or a contraction of a known auxiliary (PRD §4.1 A).
    static func isUnknownWord(
        state: WordState, rank: Int?, partOfSpeech: PartOfSpeech, isProperNoun: Bool, isContraction: Bool, ceiling: Int
    ) -> Bool {
        guard state != .mastered, state != .ignored else { return false }
        guard partOfSpeech.isWord, partOfSpeech != .number, !isProperNoun, !isContraction else { return false }
        if let rank {
            return rank > ceiling
        }
        return true
    }

    private static func mark(for state: WordState, isUnknown: Bool) -> WordMark {
        switch state {
        case .learning, .reviewing: .learning
        case .unseen: isUnknown ? .newWord : .none
        case .mastered, .ignored: .none
        }
    }

    private static func difficulty(of tokens: [ReaderToken]) -> DifficultyReport {
        let words = tokens.filter(\.isWord)
        return DifficultyReport(
            wordCount: words.count,
            uniqueWordCount: Set(words.map(\.headword)).count,
            unknownWordCount: words.filter(\.isUnknown).count
        )
    }

    private static func sentence(_ position: (offset: Int, element: SentenceSpan), tokens: [ReaderToken]) -> ReaderSentence {
        makeSentence(position.element, id: position.offset, tokens: tokens)
    }

    private static func makeSentence(_ span: SentenceSpan, id: Int, tokens: [ReaderToken]) -> ReaderSentence {
        ReaderSentence(
            id: id, text: span.text, range: span.range, tokenRange: span.tokenRange,
            unknownWordCount: tokens[span.tokenRange].filter(\.isUnknown).count
        )
    }
}
