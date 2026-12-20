import Foundation
import Testing
import ReadleSources

struct SourceDocumentTests {
    @Test func contentHashIsSHA256OfTheNormalizedText() {
        let document = SourceDocument(title: "T", paragraphs: ["Alpha paragraph.", "Beta paragraph."])

        #expect(document.normalizedText == "Alpha paragraph.\nBeta paragraph.")
        #expect(document.contentHash == "3190d368cb9380b92c93e69a018f77258e4fe35eeb4f8bf3c752a81c05e5f809")
    }

    @Test func hashIgnoresWhitespaceLineEndingsAndUnicodeForm() throws {
        let messy = try PlainTextImporter.importText(
            "\u{FEFF}Pier\r\n\r\nThe   old  pier.\r\nIt opens   soon.  \n\nLast line.\t",
            format: .plain
        )
        let tidy = try PlainTextImporter.importText("Pier\n\nThe old pier. It opens soon.\n\nLast line.", format: .plain)
        let decomposed = SourceDocument(title: "Cafe\u{301}", paragraphs: ["cafe\u{301} au lait"])

        #expect(messy == tidy)
        #expect(messy.contentHash == tidy.contentHash)
        #expect(messy.paragraphs == ["The old pier. It opens soon.", "Last line."])
        #expect(decomposed == SourceDocument(title: "Café", paragraphs: ["café au lait"]))
        #expect(decomposed.contentHash == SourceDocument(title: "Café", paragraphs: ["café au lait"]).contentHash)
        #expect(decomposed.title == "Café")
    }

    @Test func differentTextGetsADifferentHash() throws {
        let first = try PlainTextImporter.importText("Pier\n\nThe old pier opens soon.", format: .plain)
        let second = try PlainTextImporter.importText("Pier\n\nThe new pier opens soon.", format: .plain)

        #expect(first.title == second.title)
        #expect(first.contentHash != second.contentHash)
    }

    @Test func optionalFieldsDropBlankValues() {
        let document = SourceDocument(title: "  Spaced  title ", author: "  ", feedTitle: "\n", paragraphs: [" Body "], html: "  ")

        #expect(document.title == "Spaced title")
        #expect(document.author == nil)
        #expect(document.feedTitle == nil)
        #expect(document.html == nil)
        #expect(document.paragraphs == ["Body"])
    }

    @Test func errorsCarryChineseMessages() {
        #expect(SourceError.noArticle.errorDescription == "这个页面找不到可读的正文（少于 200 个字符）。")
        #expect(SourceError.httpStatus(503).errorDescription == "服务器返回了 503，没有拿到内容。")
        #expect(SourceError.notFeed.errorDescription == "这个地址不是 RSS、Atom 或 JSON Feed 订阅源。")
        #expect(SourceError.emptyText.errorDescription == "没有可以导入的文字。")
        #expect(SourceError.notHTTP.errorDescription == "这个地址不是 http 或 https 链接。")
    }
}
