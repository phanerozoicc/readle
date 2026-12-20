import Foundation

/// What a feed published for one item. Feeds that declare no type carry markup by convention (RSS `description`).
public enum FeedItemContent: Hashable, Sendable {
    case html(String)
    case text(String)

    public var value: String {
        switch self {
        case .html(let string), .text(let string): string
        }
    }
}

public struct FeedItem: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let link: URL?
    public let published: Date?
    public let author: String?
    public let feedTitle: String
    /// Full content when the feed has it, otherwise the summary.
    public let content: FeedItemContent?

    public init(
        id: String,
        title: String,
        link: URL? = nil,
        published: Date? = nil,
        author: String? = nil,
        feedTitle: String,
        content: FeedItemContent? = nil
    ) {
        self.id = id
        self.title = SourceDocument.normalize(title)
        self.link = link
        self.published = published
        self.author = SourceDocument.nonEmpty(author)
        self.feedTitle = SourceDocument.normalize(feedTitle)
        self.content = content
    }
}
