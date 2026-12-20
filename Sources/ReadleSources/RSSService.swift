import FeedKit
import Foundation

public struct RSSService: Sendable {
    private let fetch: WebFetch

    public init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.fetch = WebFetch(session: session)
    }

    public func refresh(feedURL: URL) async throws -> [FeedItem] {
        let payload = try await fetch.get(feedURL)
        return try Self.items(from: payload.data, feedURL: payload.url)
    }

    public static func items(from data: Data, feedURL: URL) throws -> [FeedItem] {
        let feed: Feed
        do {
            feed = try Feed(data: data)
        } catch {
            throw SourceError.notFeed
        }
        switch feed {
        case .rss(let rss):
            return (rss.channel?.items ?? []).map { rssItem($0, feedTitle: rss.channel?.title, feedURL: feedURL) }
        case .rdf(let rdf):
            return (rdf.items ?? []).map { rssItem($0, feedTitle: rdf.channel?.title, feedURL: feedURL) }
        case .atom(let atom):
            let feedAuthors = (atom.authors ?? []).compactMap(\.name)
            return (atom.entries ?? []).map {
                atomItem($0, feedTitle: atom.title?.text, feedAuthors: feedAuthors, feedURL: feedURL)
            }
        case .json(let json):
            let feedAuthors = (json.authors ?? json.author.map { [$0] } ?? []).compactMap(\.name)
            return (json.items ?? []).map { jsonItem($0, feedTitle: json.title, feedAuthors: feedAuthors, feedURL: feedURL) }
        }
    }

    private static func rssItem(_ item: RSSFeedItem, feedTitle: String?, feedURL: URL) -> FeedItem {
        let link = absolute(item.link, base: feedURL)
        let content = html(item.content?.encoded) ?? html(item.description)
        let published = item.pubDate ?? item.dublinCore?.date
        return FeedItem(
            id: itemID(item.guid?.text, link: link, title: item.title, published: published, content: content),
            title: item.title ?? "",
            link: link,
            published: published,
            author: SourceDocument.nonEmpty(item.dublinCore?.creator) ?? rssAuthor(item.author),
            feedTitle: feedTitle ?? "",
            content: content
        )
    }

    private static func atomItem(
        _ entry: AtomFeedEntry,
        feedTitle: String?,
        feedAuthors: [String],
        feedURL: URL
    ) -> FeedItem {
        let links = entry.links?.compactMap(\.attributes) ?? []
        let alternate = links.first { $0.rel == nil || $0.rel == "alternate" }?.href
        let link = absolute(alternate ?? links.compactMap(\.href).first, base: feedURL)
        let content = atomContent(entry.content?.text, type: entry.content?.attributes?.type)
            ?? atomContent(entry.summary?.text, type: entry.summary?.attributes?.type)
        let published = entry.published ?? entry.updated
        let authors = (entry.authors ?? []).compactMap(\.name)
        return FeedItem(
            id: itemID(entry.id, link: link, title: entry.title, published: published, content: content),
            title: entry.title ?? "",
            link: link,
            published: published,
            author: SourceDocument.nonEmpty((authors.isEmpty ? feedAuthors : authors).joined(separator: ", ")),
            feedTitle: feedTitle ?? "",
            content: content
        )
    }

    private static func jsonItem(
        _ item: JSONFeedItem,
        feedTitle: String?,
        feedAuthors: [String],
        feedURL: URL
    ) -> FeedItem {
        let link = absolute(item.url ?? item.externalURL, base: feedURL)
        let content = html(item.contentHtml) ?? text(item.contentText) ?? text(item.summary)
        let published = item.datePublished ?? item.dateModified
        let itemAuthors = (item.authors ?? item.author.map { [$0] } ?? []).compactMap(\.name)
        let authors = itemAuthors.isEmpty ? feedAuthors : itemAuthors
        return FeedItem(
            id: itemID(item.id, link: link, title: item.title, published: published, content: content),
            title: item.title ?? "",
            link: link,
            published: published,
            author: SourceDocument.nonEmpty(authors.joined(separator: ", ")),
            feedTitle: feedTitle ?? "",
            content: content
        )
    }

    private static func text(_ string: String?) -> FeedItemContent? {
        SourceDocument.nonEmpty(string).map(FeedItemContent.text)
    }

    /// Atom defaults a missing `type` to plain text.
    private static func atomContent(_ string: String?, type: String?) -> FeedItemContent? {
        guard let text = SourceDocument.nonEmpty(string) else { return nil }
        let type = type?.lowercased()
        return (type == nil || type == "text") ? .text(text) : .html(text)
    }

    private static func html(_ string: String?) -> FeedItemContent? {
        SourceDocument.nonEmpty(string).map(FeedItemContent.html)
    }

    /// RSS 2.0 writes `<author>` as `user@host (Real Name)`.
    private static func rssAuthor(_ raw: String?) -> String? {
        guard var author = SourceDocument.nonEmpty(raw) else { return nil }
        if
            let open = author.lastIndex(of: "("),
            let close = author.lastIndex(of: ")"),
            close > open,
            author[..<open].contains("@")
        {
            author = SourceDocument.normalize(String(author[author.index(after: open)..<close]))
        }
        return author.isEmpty ? nil : author
    }

    private static func itemID(
        _ identifier: String?,
        link: URL?,
        title: String?,
        published: Date?,
        content: FeedItemContent?
    ) -> String {
        if let identifier = SourceDocument.nonEmpty(identifier) { return identifier }
        if let link { return link.absoluteString }
        let stamp = published.map { String(Int($0.timeIntervalSince1970)) } ?? ""
        return Hashing.sha256Hex([title ?? "", stamp, content?.value ?? ""].joined(separator: "\u{1F}"))
    }

    /// Feed links are often relative or contain characters a strict parser rejects; those get percent-encoded.
    private static func absolute(_ string: String?, base: URL) -> URL? {
        guard let string = SourceDocument.nonEmpty(string) else { return nil }
        if let url = URL(string: string, relativeTo: base) { return url.absoluteURL }
        guard let lenient = URL(string: string, encodingInvalidCharacters: false) else { return nil }
        return URL(string: lenient.absoluteString, relativeTo: base)?.absoluteURL
    }
}
