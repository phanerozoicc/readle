import Foundation
import Testing
import ReadleSources

struct PlainTextImporterTests {
    private static let markdown = """
    ---
    title: Harbour Lights
    tags: travel
    ---
    # Harbour Lights

    A **short** guide to the *small* harbours of the north coast, written after [three weeks](https://example.com/trip) of slow travel.

    ## Getting there

    - Take the *morning* ferry from _Northport_.
    - Bring `warm` clothes and a good map.

    > The harbour is small, but the light is good.

    | Harbour | Slips |
    | ------- | ----- |
    | Ardlie | 12 |
    | Cransie | 8 |

    ```swift
    let harbour = "Ardlie"
    ```

    An image: ![A red buoy](buoy.jpg) and a bare link <https://example.com>. Fish &amp; chips cost 5 &lt; 10.

    ---

    That is all.
    """

    private static let plain = """
    The Old Pier

    Workers finished repairs on the old pier on Friday. The pier had been
    closed since February, when a winter storm broke two of its
    wooden piles.

    Visitors can walk to the end again from Saturday.
    A small café will open there next month.
    """

    private static func withTemporaryFile(_ text: String, extension ext: String, _ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("readle-\(UUID().uuidString)")
            .appendingPathExtension(ext)
        try text.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }

    @Test func markdownBecomesPlainParagraphsTitledByTheFirstHeading() throws {
        let document = try PlainTextImporter.importText(Self.markdown)

        #expect(document.title == "Harbour Lights")
        #expect(document.paragraphs == [
            "A short guide to the small harbours of the north coast, written after three weeks of slow travel.",
            "Getting there",
            "Take the morning ferry from Northport.",
            "Bring warm clothes and a good map.",
            "The harbour is small, but the light is good.",
            "Harbour, Slips",
            "Ardlie, 12",
            "Cransie, 8",
            "let harbour = \"Ardlie\"",
            "An image: A red buoy and a bare link https://example.com. Fish & chips cost 5 < 10.",
            "That is all.",
        ])
        #expect(document.html == nil)
    }

    @Test func plainTextKeepsItsCharactersAndTakesAShortOpeningLineAsTitle() throws {
        let document = try PlainTextImporter.importText(Self.plain, format: .plain)

        #expect(document.title == "The Old Pier")
        #expect(document.paragraphs == [
            "Workers finished repairs on the old pier on Friday. The pier had been closed since February, when a winter storm broke two of its wooden piles.",
            "Visitors can walk to the end again from Saturday. A small café will open there next month.",
        ])
    }

    @Test func plainTextLeavesMarkdownCharactersAlone() throws {
        let document = try PlainTextImporter.importText(
            "Pier notes\n\nCost: 5 * 3 = 15, and _the_ #1 rule is # not a heading. &lt; stays.\n\nThat is all.",
            format: .plain
        )

        #expect(document.title == "Pier notes")
        #expect(document.paragraphs == [
            "Cost: 5 * 3 = 15, and _the_ #1 rule is # not a heading. &lt; stays.",
            "That is all.",
        ])
    }

    @Test func textWithoutBlankLinesHasOneParagraphPerLine() throws {
        let document = try PlainTextImporter.importText("First line is short enough to be a title.\nSecond line stands alone.\nThird line, too.", format: .plain)

        #expect(document.title == "First line is short enough to be a title.")
        #expect(document.paragraphs == ["Second line stands alone.", "Third line, too."])
    }

    @Test func chineseLinesJoinWithoutSpaces() throws {
        let document = try PlainTextImporter.importText(
            "海边的一天\n\n今天天气很好，\n我们一起去了海边，\n还吃了一碗面。\n\n明天再写。",
            format: .plain
        )

        #expect(document.title == "海边的一天")
        #expect(document.paragraphs == ["今天天气很好，我们一起去了海边，还吃了一碗面。", "明天再写。"])
    }

    @Test func aLongOpeningParagraphStaysAndLendsItsFirstLineAsTitle() throws {
        let opening = String(repeating: "The harbour wall was rebuilt last year and the new stones are already home to crabs. ", count: 3)
        let document = try PlainTextImporter.importText(opening + "\n\nSecond paragraph.", format: .plain)

        #expect(document.title == String(opening.prefix(120)) + "…")
        #expect(document.paragraphs.first == opening.trimmingCharacters(in: .whitespaces))
        #expect(document.paragraphs.count == 2)
    }

    @Test func filesAreImportedByExtension() throws {
        let fromMarkdown = try PlainTextImporter.importText(Self.markdown)
        try Self.withTemporaryFile(Self.markdown, extension: "md") { url in
            let imported = try PlainTextImporter.importFile(at: url)
            #expect(imported == fromMarkdown)
        }
        let fromPlain = try PlainTextImporter.importText(Self.plain, format: .plain)
        try Self.withTemporaryFile(Self.plain, extension: "txt") { url in
            let imported = try PlainTextImporter.importFile(at: url)
            #expect(imported == fromPlain)
        }
    }

    @Test func emptyTextIsRejected() throws {
        #expect(throws: SourceError.emptyText) {
            try PlainTextImporter.importText(" \n\t\n", format: .plain)
        }
        #expect(throws: SourceError.emptyText) {
            try PlainTextImporter.importText("# Only a title\n\n", format: .markdown)
        }
    }
}
