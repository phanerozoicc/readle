import Foundation
import Testing
@testable import ReadleReading
import ReadleModel

private func makePreparedText(_ text: String) -> PreparedText {
    PreparedText.prepare(text, variant: .original, dictionary: nil, states: [:], ceiling: Int.max)
}

@Test
func readerDocumentPreservesSentenceTextAndPunctuation() {
    let prepared = makePreparedText("First, word! Next?")
    let document = ReaderDocument(prepared)

    #expect(prepared.sentences.map(\.text) == ["First, word!", "Next?"])
    #expect(document.sentenceTexts == ["First, word!", "Next?"])
    #expect(document.sentenceItems.map { document.items(in: $0).map(\.text).joined() } == document.sentenceTexts)
    #expect(document.items.map(\.text).joined() == "First, word! Next?")
}

@Test
func readerDocumentMapsTokensToSentencesAndParagraphs() {
    let prepared = makePreparedText("Alpha beta. Gamma delta.\n\nEpsilon.")
    let document = ReaderDocument(prepared)

    #expect(prepared.tokens.map(\.text) == ["Alpha", "beta", ".", "Gamma", "delta", ".", "Epsilon", "."])
    #expect((0..<8).map { document.sentence(ofToken: $0) } == [0, 0, 0, 1, 1, 1, 2, 2])
    #expect(document.paragraphOfSentence == [0, 0, 1])
    #expect(document.paragraphs.count == 2)
    #expect(document.paragraphs.map { document.items(in: $0.itemRange).map(\.text).joined() } == [
        "Alpha beta. Gamma delta.", "Epsilon."
    ])
}

@Test
func readerDocumentMapsSelectionRangesToWordsInEitherDirection() {
    let prepared = makePreparedText("Read this now.")
    let document = ReaderDocument(prepared)
    let firstWord = document.items.first { $0.tokenIndex == 0 }!
    let lastWord = document.items.first { $0.tokenIndex == 2 }!
    let punctuation = document.items.first { $0.text == "." }!

    #expect(document.wordTokens == [0, 1, 2])
    #expect(document.wordTokenRange(from: firstWord, to: punctuation) == 0..<3)
    #expect(document.wordTokenRange(from: lastWord, to: firstWord) == 0..<3)
    #expect(document.text(ofTokens: 0..<3) == "Read this now")
    #expect(document.text(ofTokens: 0..<4) == "Read this now.")
    #expect(document.wordToken(after: 0) == 1)
    #expect(document.wordToken(before: 2) == 1)
}

@Test
func readerDocumentUsesUTF16RangesForNonASCIIText() {
    let text = "Hi 🙂 world."
    let prepared = makePreparedText(text)
    let document = ReaderDocument(prepared)
    let emoji = prepared.tokens.first { $0.text == "🙂" }!
    let world = prepared.tokens.first { $0.text == "world" }!
    let worldOffset = (text as NSString).range(of: "world").location

    #expect(emoji.range == 3..<5)
    #expect(prepared.tokenIndex(atUTF16Offset: worldOffset + 1) == world.id)
    #expect(prepared.sentenceIndex(atUTF16Offset: worldOffset) == 0)
    #expect(document.items.map(\.text).joined() == text)
    #expect(document.text(ofTokens: emoji.id..<(world.id + 1)) == "🙂 world")
}

@Test
func emptyPreparedTextProducesAnEmptyReaderDocument() {
    let document = ReaderDocument(makePreparedText(""))

    #expect(document == .empty)
    #expect(document.sentenceCount == 0)
    #expect(document.items.isEmpty)
    #expect(document.paragraphs.isEmpty)
    #expect(document.wordTokens.isEmpty)
}
