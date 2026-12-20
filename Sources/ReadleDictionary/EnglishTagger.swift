import Foundation
import NaturalLanguage

/// One word, number or punctuation mark in a tagged text.
public struct TaggedToken: Sendable, Hashable {
    /// The text as it appears in the article.
    public var text: String
    /// The base form according to NaturalLanguage; "children" gives "child". Falls back to the lowercased text.
    public var lemma: String
    public var partOfSpeech: PartOfSpeech
    /// UTF-16 offsets into the tagged text, the same units an NSRange uses.
    public var range: Range<Int>

    public init(text: String, lemma: String, partOfSpeech: PartOfSpeech, range: Range<Int>) {
        self.text = text
        self.lemma = lemma
        self.partOfSpeech = partOfSpeech
        self.range = range
    }

    public var isWord: Bool { partOfSpeech.isWord }
}

/// One sentence in a tagged text.
public struct SentenceSpan: Sendable, Hashable {
    /// The sentence without leading or trailing whitespace.
    public var text: String
    /// UTF-16 offsets of `text` into the tagged text.
    public var range: Range<Int>
    /// Indices into `TaggedText.tokens`.
    public var tokenRange: Range<Int>

    public init(text: String, range: Range<Int>, tokenRange: Range<Int>) {
        self.text = text
        self.range = range
        self.tokenRange = tokenRange
    }
}

/// The sentences and tokens of one text, all offsets in UTF-16 code units from the start of `text`.
public struct TaggedText: Sendable, Hashable {
    public var text: String
    public var tokens: [TaggedToken]
    public var sentences: [SentenceSpan]

    public init(text: String, tokens: [TaggedToken], sentences: [SentenceSpan]) {
        self.text = text
        self.tokens = tokens
        self.sentences = sentences
    }

    /// The token covering a UTF-16 offset, for hit testing a click.
    public func tokenIndex(atUTF16Offset offset: Int) -> Int? {
        let index = tokens.lastIndex { $0.range.lowerBound <= offset } ?? -1
        guard tokens.indices.contains(index), tokens[index].range.contains(offset) else { return nil }
        return index
    }

    /// The token covering a UTF-16 offset, for hit testing a click.
    public func token(atUTF16Offset offset: Int) -> TaggedToken? {
        tokenIndex(atUTF16Offset: offset).map { tokens[$0] }
    }

    /// The sentence containing a UTF-16 offset.
    public func sentenceIndex(atUTF16Offset offset: Int) -> Int? {
        let index = sentences.lastIndex { $0.range.lowerBound <= offset } ?? -1
        guard sentences.indices.contains(index), sentences[index].range.contains(offset) else { return nil }
        return index
    }
}

/// Splits English text into sentences and words and labels each word, using the system NaturalLanguage models.
public struct EnglishTagger: Sendable {
    public init() {}

    public func tag(_ text: String) -> TaggedText {
        guard !text.isEmpty else { return TaggedText(text: text, tokens: [], sentences: []) }
        let sentences = Self.splitSentences(in: text)
        let tokens = Self.joinSplitWords(Self.tagTokens(in: text))
        return TaggedText(text: text, tokens: tokens, sentences: Self.assignTokens(tokens, to: sentences))
    }

    private static func splitSentences(in text: String) -> [(text: String, range: Range<Int>)] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.setLanguage(.english)
        tokenizer.string = text
        var sentences: [(text: String, range: Range<Int>)] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            var start = range.lowerBound
            var end = range.upperBound
            while start < end, text[start].isWhitespace { start = text.index(after: start) }
            while end > start, text[text.index(before: end)].isWhitespace { end = text.index(before: end) }
            guard start < end else { return true }
            let lower = start.utf16Offset(in: text)
            let upper = end.utf16Offset(in: text)
            sentences.append((String(text[start..<end]), lower..<upper))
            return true
        }
        return sentences
    }

    private static func tagTokens(in text: String) -> [TaggedToken] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = text
        tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
        var tokens: [TaggedToken] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass, options: []) { tag, range in
            guard let tag, tag != .whitespace, tag != .paragraphBreak else { return true }
            let surface = String(text[range])
            let (lemma, _) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma)
            tokens.append(TaggedToken(
                text: surface,
                lemma: lemma?.rawValue ?? surface.lowercased(),
                partOfSpeech: PartOfSpeech(lexicalClass: tag, surface: surface),
                range: range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text)
            ))
            return true
        }
        return tokens
    }

    /// NaturalLanguage splits "well-known" and "doesn't" into pieces a reader sees as one word. Hyphen-joined words become one token of unknown part of speech, so the dictionary decides what it is. A verb clitic such as 's or 're, and "n't", join the word before them.
    private static func joinSplitWords(_ tokens: [TaggedToken]) -> [TaggedToken] {
        var joined: [TaggedToken] = []
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            let next = index + 1 < tokens.count ? tokens[index + 1] : nil
            let previous = joined.last
            let continuesPrevious = previous.map { $0.isWord && $0.range.upperBound == token.range.lowerBound } ?? false
            if continuesPrevious, let previous, isClitic(token) {
                let contraction = previous.text + token.text
                joined[joined.count - 1] = TaggedToken(
                    text: contraction,
                    lemma: contraction.lowercased(),
                    partOfSpeech: previous.partOfSpeech,
                    range: previous.range.lowerBound..<token.range.upperBound
                )
            } else if token.text == "-", let next, continuesPrevious, let previous,
                      next.isWord, token.range.upperBound == next.range.lowerBound {
                let compound = previous.text + "-" + next.text
                joined[joined.count - 1] = TaggedToken(
                    text: compound,
                    lemma: compound.lowercased(),
                    partOfSpeech: .other,
                    range: previous.range.lowerBound..<next.range.upperBound
                )
                index += 1
            } else {
                joined.append(token)
            }
            index += 1
        }
        return joined
    }

    /// Whether the token is a contraction ending that NaturalLanguage cut off, such as 's in it's or n't in doesn't. A possessive 's is tagged as a particle and stays separate.
    private static func isClitic(_ token: TaggedToken) -> Bool {
        token.text == "n't" || token.text == "n\u{2019}t"
            || (token.partOfSpeech == .verb && token.text.first.map(apostrophes.contains) == true)
    }

    private static let apostrophes: Set<Character> = ["'", "\u{2019}"]

    private static func assignTokens(_ tokens: [TaggedToken], to sentences: [(text: String, range: Range<Int>)]) -> [SentenceSpan] {
        var spans: [SentenceSpan] = []
        var next = 0
        for sentence in sentences {
            while next < tokens.count, tokens[next].range.lowerBound < sentence.range.lowerBound { next += 1 }
            let start = next
            while next < tokens.count, sentence.range.contains(tokens[next].range.lowerBound) { next += 1 }
            spans.append(SentenceSpan(text: sentence.text, range: sentence.range, tokenRange: start..<next))
        }
        return spans
    }
}
