import Foundation
import SwiftSoup

public enum PlainTextFormat: Hashable, Sendable {
    case plain
    case markdown
}

public enum PlainTextImporter {
    public static func importText(_ text: String, format: PlainTextFormat = .markdown) throws -> SourceDocument {
        var reader = TextReader(format: format)
        reader.read(text)
        guard !reader.paragraphs.isEmpty else { throw SourceError.emptyText }
        return SourceDocument(title: reader.title, paragraphs: reader.paragraphs)
    }

    public static func importFile(at url: URL) throws -> SourceDocument {
        let markdown: Set<String> = ["md", "markdown", "mdown", "mkd"]
        let format: PlainTextFormat = markdown.contains(url.pathExtension.lowercased()) ? .markdown : .plain
        return try importText(String(contentsOf: url, encoding: .utf8), format: format)
    }
}

/// Paragraphs are separated by blank lines; a text without any blank line has one paragraph per line.
private struct TextReader {
    private static let titleLimit = 80
    private static let paragraphBreak = "\u{2029}"

    private let format: PlainTextFormat
    private var splitsOnBlankLines = true
    private var buffer: [String] = []
    private var inFence = false
    private var inQuote = false
    private var titleHeading: String?
    private var firstLine: String?
    private var firstLineCount = 0
    private(set) var paragraphs: [String] = []
    private(set) var title = ""

    init(format: PlainTextFormat) {
        self.format = format
    }

    mutating func read(_ text: String) {
        var lines = Self.lines(text)
        if format == .markdown { lines = Self.afterFrontMatter(lines) }
        splitsOnBlankLines = format == .markdown
            || lines.contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        for line in lines { ingest(line) }
        flush()
        chooseTitle()
    }

    private static func lines(_ text: String) -> [Substring] {
        let body = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        return body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
    }

    private static func afterFrontMatter(_ lines: [Substring]) -> [Substring] {
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return lines }
        guard let end = lines.indices.dropFirst().first(where: {
            ["---", "..."].contains(lines[$0].trimmingCharacters(in: .whitespaces))
        }) else { return lines }
        return Array(lines[(end + 1)...])
    }

    private mutating func ingest(_ raw: Substring) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if inFence {
            if Self.isFence(line) {
                inFence = false
                flush()
            } else {
                buffer.append(line)
            }
            return
        }
        if line.isEmpty {
            flush()
            return
        }
        guard format == .markdown else {
            if !splitsOnBlankLines { flush() }
            buffer.append(line)
            return
        }
        if Self.isFence(line) {
            flush()
            inFence = true
        } else if let text = Self.atxHeading(line) {
            flush()
            noteHeading(text)
        } else if !inQuote, buffer.count == 1, Self.isSetextUnderline(line) {
            noteHeading(buffer.removeLast())
        } else if Self.isRule(line) {
            flush()
        } else if line.hasPrefix(">") {
            if !inQuote { flush() }
            inQuote = true
            appendPieces(Self.inline(String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
        } else {
            if inQuote { flush() }
            inQuote = false
            if let item = Self.listItem(line) {
                flush()
                appendPieces(Self.inline(item))
            } else if line.hasPrefix("|") {
                flush()
                if let cells = Self.tableCells(line) { emit(cells) }
            } else {
                appendPieces(Self.inline(line))
            }
        }
    }

    private mutating func noteHeading(_ text: String) {
        let cleaned = Self.inline(text)
        if titleHeading == nil {
            titleHeading = cleaned
        } else {
            flush()
            emit(cleaned)
        }
    }

    private mutating func appendPieces(_ text: String) {
        for (index, piece) in text.split(separator: Self.paragraphBreak, omittingEmptySubsequences: true).enumerated() {
            if index > 0 || text.hasPrefix(Self.paragraphBreak) { flush() }
            buffer.append(String(piece))
        }
    }

    private mutating func flush() {
        guard !buffer.isEmpty else { return }
        emit(Self.join(buffer))
        buffer = []
    }

    private mutating func emit(_ paragraph: String) {
        if firstLine == nil {
            firstLine = buffer.first ?? paragraph
            firstLineCount = buffer.count
        }
        paragraphs.append(paragraph)
    }

    /// The first heading is the title. Without one, a lone short opening line is, and it leaves the body;
    /// a longer opening paragraph stays and lends its first line.
    private mutating func chooseTitle() {
        if let heading = titleHeading {
            title = heading
        } else if let first = paragraphs.first, let opening = firstLine {
            if paragraphs.count > 1, firstLineCount == 1, first.count <= Self.titleLimit {
                paragraphs.removeFirst()
                title = first
            } else {
                title = opening.count <= 120 ? opening : String(opening.prefix(120)) + "…"
            }
        }
    }

    private static func join(_ lines: [String]) -> String {
        var result = ""
        for line in lines {
            if !result.isEmpty, needsSpace(result.last, line.first) { result += " " }
            result += line
        }
        return result
    }

    private static func needsSpace(_ previous: Character?, _ next: Character?) -> Bool {
        guard let previous, let next else { return false }
        return !(isCJK(previous) && isCJK(next))
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        return switch scalar.value {
        case 0x2E80...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFF00...0xFFEF, 0x20000...0x2FA1F: true
        default: false
        }
    }

    private static func isFence(_ line: String) -> Bool {
        line.prefixMatch(of: #/^\u{60}{3,}|~{3,}/#) != nil
    }

    private static func atxHeading(_ line: String) -> String? {
        line.wholeMatch(of: #/^\#{1,6}(?:[ \t]+(.*?))?[ \t]*\#*[ \t]*$/#).map { String($0.1 ?? "") }
    }

    private static func isSetextUnderline(_ line: String) -> Bool {
        line.wholeMatch(of: #/(?:=+|-+)/#) != nil
    }

    private static func isRule(_ line: String) -> Bool {
        guard let mark = line.first, "-*_".contains(mark) else { return false }
        let marks = line.filter { $0 != " " }
        return marks.count >= 3 && marks.allSatisfy { $0 == mark }
    }

    private static func listItem(_ line: String) -> String? {
        line.wholeMatch(of: #/(?:[-*+]|\d{1,9}[.)])[ \t]+(.*)/#).map { String($0.1) }
    }

    private static func tableCells(_ line: String) -> String? {
        let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if cells.isEmpty || cells.allSatisfy({ $0.wholeMatch(of: #/:?-+:?/#) != nil }) { return nil }
        return cells.joined(separator: ", ")
    }

    /// Markdown inline syntax and HTML tags reduced to their text. Block-level tags become paragraph breaks.
    static func inline(_ line: String) -> String {
        var text = line
        text.replace(#/<!--.*?-->/#, with: "")
        text.replace(#/<(https?://[^>\s]+)>/#) { String($0.1) }
        text.replace(#/<\/?(?i:p|div|br|hr|h[1-6]|li|ul|ol|blockquote|pre|tr|td|table|section|article|header|footer|figure|figcaption)\b[^>]*>/#, with: paragraphBreak)
        text.replace(#/<[^>]+>/#, with: "")
        text.replace(#/!\[([^\]]*)\]\([^)]*\)/#) { String($0.1) }
        text.replace(#/!\[([^\]]*)\]\[[^\]]*\]/#) { String($0.1) }
        text.replace(#/\[([^\]]+)\]\([^)]*\)/#) { String($0.1) }
        text.replace(#/\[([^\]]+)\]\[[^\]]*\]/#) { String($0.1) }
        text.replace(#/\[\^[^\]]*\]/#, with: "")
        text.replace(#/\u{60}+([^\u{60}]*)\u{60}+/#) { String($0.1) }
        text.replace(#/\*\*\*(.+?)\*\*\*/#) { String($0.1) }
        text.replace(#/___(.+?)___/#) { String($0.1) }
        text.replace(#/\*\*(.+?)\*\*/#) { String($0.1) }
        text.replace(#/(^|[^A-Za-z0-9])\*(?=\S)(.+?)\*(?![A-Za-z0-9])/#) { String($0.1) + String($0.2) }
        text.replace(#/(^|[^A-Za-z0-9])_(?=\S)(.+?)_(?![A-Za-z0-9])/#) { String($0.1) + String($0.2) }
        text.replace(#/~~(.+?)~~/#) { String($0.1) }
        text.replace(#/\\([\\\u{60}_*{}\[\]()\#+\-.!>~|])/#) { String($0.1) }
        return (try? Parser.unescapeEntities(text, false)) ?? text
    }
}
