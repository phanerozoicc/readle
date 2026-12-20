import CryptoKit
import Foundation

public struct SourceDocument: Hashable, Sendable {
    public let title: String
    public let author: String?
    public let url: URL?
    public let published: Date?
    public let feedTitle: String?
    public let paragraphs: [String]
    public let html: String?
    public let contentHash: String

    public init(
        title: String,
        author: String? = nil,
        url: URL? = nil,
        published: Date? = nil,
        feedTitle: String? = nil,
        paragraphs: [String],
        html: String? = nil
    ) {
        self.title = Self.normalize(title)
        self.author = Self.nonEmpty(author)
        self.url = url
        self.published = published
        self.feedTitle = Self.nonEmpty(feedTitle)
        self.paragraphs = paragraphs.map(Self.normalize).filter { !$0.isEmpty }
        self.html = Self.nonEmpty(html, normalized: false)
        self.contentHash = Hashing.sha256Hex(self.paragraphs.joined(separator: "\n"))
    }

    /// The paragraphs joined by line feeds. This is the exact text `contentHash` is derived from.
    public var normalizedText: String {
        paragraphs.joined(separator: "\n")
    }

    /// NFC form, every run of whitespace collapsed to one space, ends trimmed.
    public static func normalize(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    static func nonEmpty(_ text: String?, normalized: Bool = true) -> String? {
        guard let text else { return nil }
        let value = normalized ? normalize(text) : text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

enum Hashing {
    static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
