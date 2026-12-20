import Foundation
import Testing
import ReadleSources

struct RSSServiceTests {
    private static let iso = ISO8601DateFormatter()

    private static let rss = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/" xmlns:dc="http://purl.org/dc/elements/1.1/">
      <channel>
        <title>Coastal Journal</title>
        <link>https://journal.example/</link>
        <description>News from the coast</description>
        <item>
          <title>Spring Tides Arrive Early</title>
          <link>https://journal.example/tides</link>
          <guid isPermaLink="false">cj-1042</guid>
          <pubDate>Mon, 15 Dec 2026 08:30:00 GMT</pubDate>
          <dc:creator>Mara Ellison</dc:creator>
          <description>&lt;p&gt;The tide came in two hours early.&lt;/p&gt;</description>
          <content:encoded><![CDATA[<p>The spring tide arrived two hours early. <strong>Ferry services</strong> ran on time.</p>]]></content:encoded>
        </item>
        <item>
          <title>Harbour Market Reopens</title>
          <link>/news/harbour-market</link>
          <author>desk@journal.example (Tom Okafor)</author>
          <pubDate>Tue, 16 Dec 2026 17:45:00 +0000</pubDate>
          <description>&lt;p&gt;Stalls are back after the storm.&lt;/p&gt;</description>
        </item>
      </channel>
    </rss>
    """

    private static let atom = """
    <?xml version="1.0" encoding="utf-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <title>Field Notes</title>
      <id>tag:fieldnotes.example,2026:feed</id>
      <updated>2026-12-18T10:00:00Z</updated>
      <author><name>Field Notes Desk</name></author>
      <entry>
        <id>tag:fieldnotes.example,2026:post-7</id>
        <title>Frost on the Salt Marsh</title>
        <link rel="self" href="https://fieldnotes.example/7.atom"/>
        <link rel="alternate" type="text/html" href="https://fieldnotes.example/frost"/>
        <published>2026-12-18T06:20:00Z</published>
        <updated>2026-12-18T09:00:00Z</updated>
        <author><name>Ines Duarte</name></author>
        <author><name>Kenji Mori</name></author>
        <content type="html">&lt;p&gt;Ice formed on the pools at dawn.&lt;/p&gt;</content>
      </entry>
      <entry>
        <title>No Post This Week</title>
        <link href="/notes/break"/>
        <updated>2026-12-10T12:00:00+01:00</updated>
        <summary type="text">We are taking a short break.</summary>
      </entry>
      <entry>
        <title>Untitled Announcement</title>
        <updated>2026-12-01T00:00:00Z</updated>
        <content type="text">The archive is open again.</content>
      </entry>
    </feed>
    """

    private static let json = #"""
    {
      "version": "https://jsonfeed.org/version/1.1",
      "title": "Harbour Radio",
      "authors": [{ "name": "Harbour Radio" }],
      "items": [
        {
          "id": "hr-301",
          "url": "https://harbour.example/shows/301",
          "title": " episode three hundred one ",
          "content_html": "<p>We talk about <a href=\"https://harbour.example/lights\">lighthouses</a>.</p>",
          "date_published": "2026-12-19T20:05:00-05:00",
          "authors": [{ "name": "Lena Shaw" }]
        },
        {
          "id": 302,
          "title": "Short note",
          "content_text": "The studio is closed on Friday. 5 < 6",
          "summary": "A short note.",
          "external_url": "https://elsewhere.example/post"
        }
      ]
    }
    """#

    private static let routes: [String: StubHTTPServer.Response] = [
        "/rss.xml": .ok(rss, type: "application/rss+xml; charset=utf-8"),
        "/atom.xml": .ok(atom, type: "application/atom+xml; charset=utf-8"),
        "/feed.json": .ok(json, type: "application/feed+json; charset=utf-8"),
        "/html": .ok("<html><body><p>Not a feed, just a page.</p></body></html>", type: "text/html"),
        "/gone": StubHTTPServer.Response(status: 404, body: Data("gone".utf8)),
    ]

    @Test func refreshReadsRSSItemsWithFullContent() async throws {
        let server = try StubHTTPServer(routes: Self.routes)
        try await server.start()
        defer { server.stop() }

        let items = try await RSSService().refresh(feedURL: server.baseURL.appendingPathComponent("rss.xml"))

        #expect(items.count == 2)
        let first = try #require(items.first)
        #expect(first.id == "cj-1042")
        #expect(first.title == "Spring Tides Arrive Early")
        #expect(first.link == URL(string: "https://journal.example/tides"))
        #expect(first.published.map(Self.iso.string(from:)) == "2026-12-15T08:30:00Z")
        #expect(first.author == "Mara Ellison")
        #expect(first.feedTitle == "Coastal Journal")
        #expect(first.content == .html("<p>The spring tide arrived two hours early. <strong>Ferry services</strong> ran on time.</p>"))

        let second = try #require(items.last)
        #expect(second.title == "Harbour Market Reopens")
        #expect(second.author == "Tom Okafor")
        #expect(second.published.map(Self.iso.string(from:)) == "2026-12-16T17:45:00Z")
        #expect(second.content == .html("<p>Stalls are back after the storm.</p>"))
        #expect(second.link == server.baseURL.appendingPathComponent("news").appendingPathComponent("harbour-market"))
    }

    @Test func refreshReadsAtomEntries() async throws {
        let server = try StubHTTPServer(routes: Self.routes)
        try await server.start()
        defer { server.stop() }

        let items = try await RSSService().refresh(feedURL: server.baseURL.appendingPathComponent("atom.xml"))

        #expect(items.count == 3)
        let first = try #require(items.first)
        #expect(first.id == "tag:fieldnotes.example,2026:post-7")
        #expect(first.title == "Frost on the Salt Marsh")
        #expect(first.link == URL(string: "https://fieldnotes.example/frost"))
        #expect(first.published.map(Self.iso.string(from:)) == "2026-12-18T06:20:00Z")
        #expect(first.author == "Ines Duarte, Kenji Mori")
        #expect(first.feedTitle == "Field Notes")
        #expect(first.content == .html("<p>Ice formed on the pools at dawn.</p>"))

        let second = try #require(items.dropFirst().first)
        #expect(second.link == server.baseURL.appendingPathComponent("notes").appendingPathComponent("break"))
        #expect(second.id == second.link?.absoluteString)
        #expect(second.published.map(Self.iso.string(from:)) == "2026-12-10T11:00:00Z")
        #expect(second.author == "Field Notes Desk")
        #expect(second.content == .text("We are taking a short break."))

        let third = try #require(items.last)
        #expect(third.link == nil)
        #expect(third.content == .text("The archive is open again."))
        let reparsed = try RSSService.items(from: Data(Self.atom.utf8), feedURL: server.baseURL)
        #expect(third.id.count == 64)
        #expect(third.id == reparsed.last?.id)
    }

    @Test func refreshReadsJSONFeedItems() async throws {
        let server = try StubHTTPServer(routes: Self.routes)
        try await server.start()
        defer { server.stop() }

        let items = try await RSSService().refresh(feedURL: server.baseURL.appendingPathComponent("feed.json"))

        #expect(items.count == 2)
        let first = try #require(items.first)
        #expect(first.id == "hr-301")
        #expect(first.title == "episode three hundred one")
        #expect(first.link == URL(string: "https://harbour.example/shows/301"))
        #expect(first.published.map(Self.iso.string(from:)) == "2026-12-20T01:05:00Z")
        #expect(first.author == "Lena Shaw")
        #expect(first.feedTitle == "Harbour Radio")
        #expect(first.content == .html("<p>We talk about <a href=\"https://harbour.example/lights\">lighthouses</a>.</p>"))

        let second = try #require(items.last)
        #expect(second.id == "302")
        #expect(second.link == URL(string: "https://elsewhere.example/post"))
        #expect(second.published == nil)
        #expect(second.author == "Harbour Radio")
        #expect(second.content == .text("The studio is closed on Friday. 5 < 6"))
    }

    @Test func relativeLinksResolveAgainstTheFeedAddress() throws {
        let feedURL = try #require(URL(string: "https://journal.example/2026/rss.xml"))

        let items = try RSSService.items(from: Data(Self.rss.utf8), feedURL: feedURL)

        #expect(items.count == 2)
        #expect(items.last?.link == URL(string: "https://journal.example/news/harbour-market"))
    }

    @Test func rejectsPagesThatAreNotFeeds() async throws {
        let server = try StubHTTPServer(routes: Self.routes)
        try await server.start()
        defer { server.stop() }
        let service = RSSService()

        await #expect(throws: SourceError.notFeed) {
            try await service.refresh(feedURL: server.baseURL.appendingPathComponent("html"))
        }
    }

    @Test func reportsHTTPFailures() async throws {
        let server = try StubHTTPServer(routes: Self.routes)
        try await server.start()
        defer { server.stop() }

        await #expect(throws: SourceError.httpStatus(404)) {
            try await RSSService().refresh(feedURL: server.baseURL.appendingPathComponent("gone"))
        }
    }
}
