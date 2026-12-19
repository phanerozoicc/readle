import Foundation

/// An RSS feed the user subscribed to. Only titles and links of its items are stored.
public struct Feed: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: Int64
    public var url: URL
    public var title: String
    public let createdAt: Date
    public var lastFetchedAt: Date?
    public var isEnabled: Bool
}

/// A feed headline. The article body is fetched only when the user picks the item.
public struct FeedHeadline: Codable, Sendable, Equatable, Hashable, Identifiable {
    public internal(set) var id: Int64 = 0
    public var feedID: Int64
    public var url: URL
    public var title: String
    public var publishedAt: Date?
    public internal(set) var fetchedAt: Date = Date()

    public init(feedID: Int64, url: URL, title: String, publishedAt: Date?) {
        self.feedID = feedID
        self.url = url
        self.title = title
        self.publishedAt = publishedAt
    }
}
