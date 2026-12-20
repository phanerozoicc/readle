import ReadleModel
import ReadleDesign
import Foundation

/// One word, punctuation mark, or stretch of spacing in the article as it is laid out and tapped.
struct ReaderItem: Hashable, Identifiable {
    let id: Int
    let text: String
    /// Index of the tagged token, or nil for spacing the tagger leaves out, such as the space between two words.
    let tokenIndex: Int?
    let isWord: Bool
    let mark: WordMark
    let sentenceIndex: Int
    /// Reading order: the token index, or halfway between two tokens for spacing.
    let order: Double
    /// The line never breaks before this item, because it is written glued to the item on its left.
    let isBoundToLeft: Bool

    var isSpacing: Bool { tokenIndex == nil }
}

/// The prepared article split into what the reading page lays out: items, paragraphs, and the lookups the reader needs.
struct ReaderDocument: Hashable {
    struct Paragraph: Hashable, Identifiable {
        let id: Int
        /// Items of the paragraph, as indices into `ReaderDocument.items`.
        let itemRange: Range<Int>
    }

    let items: [ReaderItem]
    let paragraphs: [Paragraph]
    let sentenceTexts: [String]
    /// Items of each sentence: its tokens and the spacing inside it, as indices into `items`.
    let sentenceItems: [Range<Int>]
    let sentenceOfToken: [Int]
    let paragraphOfSentence: [Int]
    let wordTokens: [Int]

    init(
        items: [ReaderItem], paragraphs: [Paragraph], sentenceTexts: [String], sentenceItems: [Range<Int>],
        sentenceOfToken: [Int], paragraphOfSentence: [Int], wordTokens: [Int]
    ) {
        self.items = items
        self.paragraphs = paragraphs
        self.sentenceTexts = sentenceTexts
        self.sentenceItems = sentenceItems
        self.sentenceOfToken = sentenceOfToken
        self.paragraphOfSentence = paragraphOfSentence
        self.wordTokens = wordTokens
    }

    static let empty = ReaderDocument(
        items: [], paragraphs: [], sentenceTexts: [], sentenceItems: [], sentenceOfToken: [], paragraphOfSentence: [], wordTokens: []
    )

    var sentenceCount: Int { sentenceTexts.count }

    func sentence(ofToken index: Int) -> Int? {
        sentenceOfToken.indices.contains(index) ? sentenceOfToken[index] : nil
    }

    func wordToken(after index: Int) -> Int? {
        wordTokens.first { $0 > index }
    }

    func wordToken(before index: Int) -> Int? {
        wordTokens.last { $0 < index }
    }

    /// The word tokens from `start` to `end` in reading order, whichever came first.
    func wordTokenRange(from start: ReaderItem, to end: ReaderItem) -> Range<Int>? {
        let low = min(start.order, end.order)
        let high = max(start.order, end.order)
        guard let first = wordTokens.first(where: { Double($0) >= low }),
              let last = wordTokens.last(where: { Double($0) <= high }), first <= last else { return nil }
        return first..<(last + 1)
    }

    /// The words and punctuation between two token indices, as written in the article.
    func text(ofTokens range: Range<Int>) -> String {
        let low = Double(range.lowerBound)
        let high = Double(range.upperBound)
        return items.filter { $0.order >= low && $0.order < high }.map(\.text).joined()
    }

    func items(in range: Range<Int>) -> [ReaderItem] {
        range.compactMap { items.indices.contains($0) ? items[$0] : nil }
    }
}

extension ReaderDocument {
    private static let openers: Set<Character> = ["\u{201C}", "\u{2018}", "\"", "'", "(", "["]

    /// Splits the tagged article into items. A paragraph starts wherever the text between two sentences holds a line break.
    init(_ prepared: PreparedText) {
        let tokens = prepared.tokens
        let units = Array(prepared.text.utf16)
        var items: [ReaderItem] = []
        var paragraphs: [Paragraph] = []
        var sentenceItems: [Range<Int>] = []
        var sentenceOfToken = [Int](repeating: 0, count: tokens.count)
        var paragraphOfSentence: [Int] = []
        var paragraphStart = 0
        var cursor = 0
        var previousTokenEnd = 0

        func text(_ from: Int, _ to: Int) -> String {
            guard from >= 0, from < to, to <= units.count else { return "" }
            return String(decoding: units[from..<to], as: UTF16.self)
        }

        func closeParagraph() {
            guard items.count > paragraphStart else { return }
            paragraphs.append(Paragraph(id: paragraphs.count, itemRange: paragraphStart..<items.count))
            paragraphStart = items.count
        }

        func append(_ text: String, tokenIndex: Int?, isWord: Bool, mark: WordMark, sentence: Int, order: Double) {
            let boundToLeft: Bool
            if let tokenIndex {
                let glued = tokens[tokenIndex].range.lowerBound == previousTokenEnd
                let opened = items.last.map { Self.openers.contains($0.text.last ?? " ") } ?? false
                boundToLeft = glued && (!isWord || opened)
            } else {
                boundToLeft = false
            }
            items.append(ReaderItem(
                id: items.count, text: text, tokenIndex: tokenIndex, isWord: isWord, mark: mark,
                sentenceIndex: sentence, order: order, isBoundToLeft: boundToLeft
            ))
        }

        for (sentenceIndex, sentence) in prepared.sentences.enumerated() {
            let firstToken = sentence.tokenRange.lowerBound
            let leadEnd = min(sentence.tokenRange.isEmpty ? sentence.range.upperBound : tokens[firstToken].range.lowerBound, units.count)
            let lead = text(cursor, leadEnd)
            if sentenceIndex > 0 {
                sentenceItems[sentenceIndex - 1] = sentenceItems[sentenceIndex - 1].lowerBound..<items.count
            }
            // Spacing between two sentences belongs to the one before it, so a tap there opens that sentence.
            if sentenceIndex == 0 || lead.contains("\n") {
                closeParagraph()
            } else if !lead.isEmpty {
                append(lead, tokenIndex: nil, isWord: false, mark: .none, sentence: sentenceIndex - 1, order: Double(firstToken) - 0.5)
            }
            cursor = leadEnd
            sentenceItems.append(items.count..<items.count)
            paragraphOfSentence.append(paragraphs.count)

            for tokenIndex in sentence.tokenRange {
                let token = tokens[tokenIndex]
                let inner = text(cursor, token.range.lowerBound)
                if !inner.isEmpty {
                    append(inner, tokenIndex: nil, isWord: false, mark: .none, sentence: sentenceIndex, order: Double(tokenIndex) - 0.5)
                }
                append(token.text, tokenIndex: tokenIndex, isWord: token.isWord, mark: token.mark, sentence: sentenceIndex, order: Double(tokenIndex))
                sentenceOfToken[tokenIndex] = sentenceIndex
                previousTokenEnd = token.range.upperBound
                cursor = token.range.upperBound
            }
        }
        if !sentenceItems.isEmpty {
            sentenceItems[sentenceItems.count - 1] = sentenceItems[sentenceItems.count - 1].lowerBound..<items.count
        }
        closeParagraph()

        self.init(
            items: items,
            paragraphs: paragraphs,
            sentenceTexts: prepared.sentences.map(\.text),
            sentenceItems: sentenceItems,
            sentenceOfToken: sentenceOfToken,
            paragraphOfSentence: paragraphOfSentence,
            wordTokens: items.compactMap { $0.isWord ? $0.tokenIndex : nil }
        )
    }
}
