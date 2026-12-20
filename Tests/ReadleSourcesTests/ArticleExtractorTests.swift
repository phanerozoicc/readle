import Foundation
import Testing
import ReadleSources

struct ArticleExtractorTests {
    private static let lighthouseParagraphs = [
        "For one hundred and thirty years, the white tower on Cape Merrow sent a beam of light across the sea every night. Sailors called it Old Steady, because it never missed a night, not even in the great storm of 1907.",
        "The light was never electric. Keepers carried oil up the ninety-one steps each evening and lit the lamp by hand. The last keeper, Ruth Calloway, climbed those steps for thirty-one years and wrote about every single night in her diary.",
        "A light that never slept",
        "Ships from three continents used the beam to find the harbour mouth. In fog, the keepers fired a cannon every hour so that the sound could lead boats in when the light could not.",
        "1846: the tower is built from local granite.",
        "1907: the storm; the lamp stays lit.",
        "1977: Ruth Calloway lights the lamp for the last time.",
        "Today the lighthouse is a museum. The lamp is still there, and on the first Saturday of each month a volunteer climbs the steps and lights it, just as Ruth did.",
        "The tower seen from the harbour.",
        "The volunteer this month was a young engineer from the city. She said the climb was harder than she expected, but that the view of the dark sea was worth every step.",
    ]

    private static let lighthouse = """
    <!DOCTYPE html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <title>The Lighthouse That Ships Guided Home - Coastal Journal</title>
    <meta property="og:title" content="The Lighthouse That Ships Guided Home">
    <meta name="author" content="Mara Ellison">
    <meta property="article:published_time" content="2026-11-02T09:15:00+00:00">
    <script>window.tracking = true;</script>
    <style>.ad { color: red; }</style>
    </head>
    <body>
    <header class="site-header"><a class="logo" href="/">Coastal Journal</a>
      <nav><ul><li><a href="/">Home</a></li><li><a href="/news">News</a></li><li><a href="/weather">Weather</a></li></ul></nav>
    </header>
    <div id="page">
      <aside class="sidebar">
        <div class="widget"><h4>Most read</h4><a href="/a">A storm in pictures</a><a href="/b">The ferry timetable</a></div>
        <div class="newsletter"><h4>Subscribe</h4><p>Sign up for our free newsletter and get the best coastal stories every Friday morning in your inbox.</p></div>
      </aside>
      <main>
        <article>
          <h1>The Lighthouse That Ships Guided Home</h1>
          <p class="byline">By Mara Ellison, 2 November 2026</p>
          <div class="share-buttons"><a href="#">Tweet</a><a href="#">Share</a><a href="#">Email</a></div>
          <div class="article-body">
            <p>For one hundred and thirty years, the white tower on Cape Merrow sent a beam of light across the sea every night. Sailors called it Old Steady, because it never missed a night, not even in the great storm of 1907.</p>
            <p>The light was never electric. Keepers carried oil up the ninety-one steps each evening and lit the lamp by hand. The last keeper, Ruth Calloway, climbed those steps for thirty-one years and wrote about every single night in her diary.</p>
            <h2>A light that never slept</h2>
            <p>Ships from three continents used the beam to find the harbour mouth. In fog, the keepers fired a cannon every hour so that the sound could lead boats in when the light could not.</p>
            <ul><li>1846: the tower is built from local granite.</li><li>1907: the storm; the lamp stays lit.</li><li>1977: Ruth Calloway lights the lamp for the last time.</li></ul>
            <div class="inline-ad"><a href="https://ads.example/x">Buy telescope lenses now: half price this week only!</a> <a href="https://ads.example/y">Click here</a></div>
            <p>Today the lighthouse is a museum. The lamp is still there, and on the first Saturday of each month a volunteer climbs the steps and lights it, just as Ruth did.</p>
            <figure><img src="/images/lighthouse.jpg" alt="The tower at dusk"><figcaption>The tower seen from the harbour.</figcaption></figure>
            <p>The volunteer this month was a young engineer from the city. She said the climb was harder than she expected, but that the view of the dark sea was worth every step.</p>
          </div>
          <div class="related"><a href="/r1">Related: Lighthouses of the north</a><a href="/r2">Related: The keeper's diary</a></div>
        </article>
        <section id="comments" class="comments"><h3>3 comments</h3><p>What a lovely story, my grandfather sailed past this light many times.</p></section>
      </main>
    </div>
    <footer class="site-footer"><p>© 2026 Coastal Journal. All rights reserved. <a href="/privacy">Privacy</a></p></footer>
    <script>analytics('pageview');</script>
    </body>
    </html>
    """

    private static let bare = """
    <!DOCTYPE html>
    <html><head><title>Notes From a Bare Harbour - Field Logs</title></head><body>
    <p>Keepers at the old station kept a written record of every ship that passed the point, and those logbooks are now kept in the town archive for anyone to read on Wednesday afternoons.</p>
    <p>Second entry: the fog horn failed at noon.<br><br>Third entry: repaired by four o'clock, with help from a passing fishing boat that lent us a spare rope and two willing sailors.</p>
    <p>Fourth entry follows the same slow rhythm of the coast, where nothing happens quickly and almost everything depends on the weather and the tide.</p>
    <p><a href="/more">Read more</a> <a href="/comments">Comments (2)</a></p>
    </body></html>
    """

    private static let structured = """
    <html><head><title>Old Boats - Museum Blog</title>
    <script type="application/ld+json">{"@context":"https://schema.org","@type":"NewsArticle","headline":"Old Boats","datePublished":"2026-10-05T08:00:00+02:00","author":[{"@type":"Person","name":"Nadia Rahim"}]}</script>
    </head><body>
    <article><h1>Old Boats</h1>
    <p>The museum has collected eleven wooden boats from the northern fleet, and each one still smells of tar and salt.</p>
    <p>Visitors can board three of them on Sundays, when volunteers raise the sails in the courtyard and explain how the rigging was worked by a crew of six.</p>
    </article>
    </body></html>
    """

    private static let routes: [String: StubHTTPServer.Response] = [
        "/lighthouse": .ok(lighthouse, type: "text/html; charset=utf-8"),
        "/bare": .ok(bare, type: "text/html"),
        "/structured": .ok(structured, type: "text/html"),
        "/short": .ok("<html><head><title>Soon</title></head><body><p>Coming soon.</p></body></html>", type: "text/html"),
        "/text": .ok("just a plain text file, nothing article like here", type: "text/plain"),
    ]

    private static func startedServer() async throws -> StubHTTPServer {
        let server = try StubHTTPServer(routes: routes)
        try await server.start()
        return server
    }

    @Test func extractsTheArticleAndDropsBoilerplate() async throws {
        let server = try await Self.startedServer()
        defer { server.stop() }
        let url = server.baseURL.appendingPathComponent("lighthouse")

        let document = try await ArticleExtractor().extract(from: url)

        #expect(document.title == "The Lighthouse That Ships Guided Home")
        #expect(document.author == "Mara Ellison")
        #expect(document.published == ISO8601DateFormatter().date(from: "2026-11-02T09:15:00Z"))
        #expect(document.url == url)
        #expect(document.paragraphs == Self.lighthouseParagraphs)
        let html = try #require(document.html)
        #expect(html.contains("<img src=\"\(server.baseURL.absoluteString)/images/lighthouse.jpg\" alt=\"The tower at dusk\" />"))
        #expect(html.contains("<li>1846: the tower is built from local granite.</li>"))
        for filler in ["script", "class=", "Subscribe", "Most read", "inline-ad", "Related:", "© 2026", "comments", "byline"] {
            #expect(!html.contains(filler), "unexpected \(filler) in cleaned HTML")
        }
    }

    @Test func keepsBareParagraphsAndSplitsDoubleBreaks() async throws {
        let server = try await Self.startedServer()
        defer { server.stop() }

        let document = try await ArticleExtractor().extract(from: server.baseURL.appendingPathComponent("bare"))

        #expect(document.title == "Notes From a Bare Harbour")
        #expect(document.author == nil)
        #expect(document.published == nil)
        #expect(document.paragraphs == [
            "Keepers at the old station kept a written record of every ship that passed the point, and those logbooks are now kept in the town archive for anyone to read on Wednesday afternoons.",
            "Second entry: the fog horn failed at noon.",
            "Third entry: repaired by four o'clock, with help from a passing fishing boat that lent us a spare rope and two willing sailors.",
            "Fourth entry follows the same slow rhythm of the coast, where nothing happens quickly and almost everything depends on the weather and the tide.",
        ])
        #expect(document.html?.contains("Read more") == false)
    }

    @Test func readsStructuredMetadataAndTakesTheHeadlineAsTitle() throws {
        let document = try ArticleExtractor.extract(
            html: Self.structured,
            url: URL(string: "https://museum.example/boats")
        )

        #expect(document.title == "Old Boats")
        #expect(document.author == "Nadia Rahim")
        #expect(document.published == ISO8601DateFormatter().date(from: "2026-10-05T06:00:00Z"))
        #expect(document.paragraphs == [
            "The museum has collected eleven wooden boats from the northern fleet, and each one still smells of tar and salt.",
            "Visitors can board three of them on Sundays, when volunteers raise the sails in the courtyard and explain how the rigging was worked by a crew of six.",
        ])
    }

    @Test func openGraphHeadlineWinsAndTheSiteNameLeavesThePageTitle() throws {
        let lead = "The museum has collected eleven wooden boats from the northern fleet, and each one still smells of tar and salt."
        let body = "Visitors can board three of them on Sundays, when volunteers raise the sails in the courtyard and explain how the rigging was worked by a crew of six."
        let withSiteHeading = try ArticleExtractor.extract(
            html: "<html><head><title>Old Boats Return - Museum Blog</title><meta property=\"og:title\" content=\"Old Boats Return\"></head>"
                + "<body><h1>Museum Blog</h1><p>\(lead)</p><p>\(body)</p></body></html>",
            url: nil
        )
        let siteNamed = try ArticleExtractor.extract(
            html: "<html><head><title>Old Boats - Museum Blog</title></head><body><p>\(lead)</p><p>\(body)</p></body></html>",
            url: nil
        )
        let shortHeadline = try ArticleExtractor.extract(
            html: "<html><head><title>Sleep - Simple English Wikipedia, the free encyclopedia</title></head>"
                + "<body><header><h1>Sleep</h1></header><main><div id=\"content\"><p>\(lead)</p><p>\(body)</p></div></main></body></html>",
            url: nil
        )

        #expect(withSiteHeading.title == "Old Boats Return")
        #expect(withSiteHeading.paragraphs == [lead, body])
        #expect(siteNamed.title == "Old Boats")
        #expect(shortHeadline.title == "Sleep")
        #expect(shortHeadline.paragraphs == [lead, body])
    }

    @Test func keepsTheArticleUnderAWrapperNamedFooterAndDropsTheRowsAroundIt() throws {
        let lead = "The museum has collected eleven wooden boats from the northern fleet, and each one still smells of tar and salt."
        let body = "Visitors can board three of them on Sundays, when volunteers raise the sails in the courtyard and explain how the rigging was worked by a crew of six."
        let document = try ArticleExtractor.extract(
            html: "<html><head><title>Old Boats - Museum Blog</title></head><body><div class=\"flex-wrap-footer\">"
                + "<header>Site name</header><main><div id=\"story\"><p class=\"dateline\">Published 16 December 2026</p>"
                + "<h2>Introduction</h2><p>Sleep is not lost time.</p><p>\(lead)</p><p>\(body)</p><p>The end.</p>"
                + "<h4>Related stories</h4><ul><li><a href=\"/a\">A long related headline about boats and harbours up the coast</a></li></ul>"
                + "</div></main><footer>© 2026</footer></div></body></html>",
            url: nil
        )

        #expect(document.title == "Old Boats")
        #expect(document.paragraphs == ["Introduction", "Sleep is not lost time.", lead, body, "The end."])
        #expect(document.html?.contains("Related") == false)
    }

    @Test func readsCitationTagsAndLooseDateTimes() throws {
        let body = String(
            repeating: "The museum has collected eleven wooden boats from the northern fleet, and each one still smells of tar and salt. ",
            count: 2
        )
        let cited = try ArticleExtractor.extract(
            html: "<html><head><title>Old Boats - Museum Blog</title><meta name=\"citation_title\" content=\"Old Boats\">"
                + "<meta name=\"citation_author\" content=\"Marsh, Owen\"><meta name=\"citation_author\" content=\"Wray, Tess\">"
                + "<meta name=\"citation_publication_date\" content=\"2026/12/16\"></head><body><p>\(body)</p></body></html>",
            url: nil
        )
        let dated = try ArticleExtractor.extract(
            html: "<html><head><title>Old Boats</title></head><body><time datetime=\"2026-11-02 09:15:00\"></time>"
                + "<p>\(body)</p></body></html>",
            url: nil
        )

        #expect(cited.title == "Old Boats")
        #expect(cited.author == "Marsh, Owen, Wray, Tess")
        #expect(cited.published == ISO8601DateFormatter().date(from: "2026-12-16T00:00:00Z"))
        #expect(dated.published == ISO8601DateFormatter().date(from: "2026-11-02T09:15:00Z"))
    }

    @Test func decodesTheCharsetTheServerDeclares() async throws {
        let page = "<html><head><meta charset=\"utf-8\"><title>Café</title></head><body><p>"
            + String(repeating: "Le petit café au bord du port ouvre tôt et sert du pain chaud aux marins. ", count: 4)
            + "</p></body></html>"
        let server = try StubHTTPServer(routes: [
            "/latin1": StubHTTPServer.Response(
                headers: ["Content-Type": "text/html; charset=iso-8859-1"],
                body: try #require(page.data(using: .isoLatin1))
            ),
        ])
        try await server.start()
        defer { server.stop() }

        let document = try await ArticleExtractor().extract(from: server.baseURL.appendingPathComponent("latin1"))

        #expect(document.title == "Café")
        #expect(document.paragraphs.first?.contains("café") == true)
    }

    @Test func refusesPagesWithoutAnArticle() async throws {
        let server = try await Self.startedServer()
        defer { server.stop() }
        let extractor = ArticleExtractor()

        await #expect(throws: SourceError.noArticle) {
            try await extractor.extract(from: server.baseURL.appendingPathComponent("short"))
        }
        await #expect(throws: SourceError.noArticle) {
            try await extractor.extract(from: server.baseURL.appendingPathComponent("text"))
        }
    }

    @Test func reportsHTTPFailures() async throws {
        let server = try await Self.startedServer()
        defer { server.stop() }

        await #expect(throws: SourceError.httpStatus(404)) {
            try await ArticleExtractor().extract(from: server.baseURL.appendingPathComponent("missing"))
        }
    }
}
