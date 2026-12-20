import Foundation
import SwiftSoup

public struct ArticleExtractor: Sendable {
    private let fetch: WebFetch

    public init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.fetch = WebFetch(session: session)
    }

    public func extract(from url: URL) async throws -> SourceDocument {
        let payload = try await fetch.get(url)
        return try Self.extract(html: fetch.decode(payload), url: payload.url)
    }

    public static func extract(html: String, url: URL?) throws -> SourceDocument {
        let document = try Parser.htmlParser().parseInput(html, url?.absoluteString ?? "")
        return try Readability(document: document, url: url).extract()
    }
}

/// Readability-style extraction: the densest text subtree is the article, the thin and link-heavy boxes around it are not.
final class Readability {
    private struct Metrics {
        /// Position in document order; every descendant has a larger one.
        var index = 0
        var text = 0
        var linkText = 0
        var tags = 0
        var ownText = 0
        var ownLinkText = 0
        /// Paragraph-like blocks in the subtree, this element included.
        var units = 0
        var isUnit = false
        var firstUnit = -1
        var lastUnit = -1

        var linkDensity: Double { text == 0 ? 0 : Double(linkText) / Double(text) }

        /// Text length squared over tag count, discounted by the share of link text.
        var score: Double {
            let length = Double(text)
            return length * length / Double(max(tags, 1)) * (1 - linkDensity)
        }
    }

    fileprivate static let blockTags: Set<String> = [
        "address", "article", "aside", "blockquote", "body", "caption", "center", "dd", "details", "dir", "div",
        "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6",
        "header", "hgroup", "hr", "legend", "li", "main", "menu", "nav", "ol", "p", "pre", "section", "summary",
        "table", "tbody", "td", "tfoot", "th", "thead", "tr", "ul",
    ]
    private static let headingTags: Set<String> = ["h1", "h2", "h3", "h4", "h5", "h6"]
    /// Headings that open a section of the article rather than the article itself.
    private static let sectionHeadingTags: Set<String> = ["h2", "h3", "h4", "h5", "h6"]
    private static let sentenceEnds: Set<Character> = [".", "!", "?", "…", "。", "！", "？", "\"", "”", "’", ")", "）"]
    /// Blocks that may close an article after its last paragraph and still belong to it.
    private static let closingTags: Set<String> = sectionHeadingTags.union(["figure", "blockquote", "pre", "ul", "ol", "table"])
    private static let voidTags: Set<String> = ["br", "hr", "img", "wbr"]
    private static let containerTags: Set<String> = ["article", "main", "body"]
    /// Never shown as page text.
    private static let invisibleTags: Set<String> = [
        "script", "style", "noscript", "template", "iframe", "svg", "canvas", "object", "embed", "applet", "param",
        "source", "track", "video", "audio", "datalist",
    ]
    /// Controls and site furniture rather than prose.
    private static let controlTags: Set<String> = [
        "nav", "footer", "aside", "form", "dialog", "menu", "label", "option", "button", "input", "select",
        "textarea", "progress", "meter", "map", "area", "keygen",
    ]
    private static let boilerplateTokens: Set<String> = [
        "ad", "ads", "advert", "adverts", "advertisement", "advertisements", "author", "authors", "banner",
        "banners", "breadcrumb", "breadcrumbs", "byline", "categories", "category", "comment", "comments",
        "cookie", "cookies", "cta", "date", "dates", "disqus", "footer", "header", "login", "masthead", "menu",
        "meta", "metadata", "modal", "navbar", "navigation", "newsletter", "noprint", "pager", "pagination",
        "popular", "popup", "promo", "promos", "promotion", "published", "recommended", "related", "reply", "search",
        "share", "shares", "sharing", "sidebar", "signup", "skip", "social", "sponsor", "sponsors", "sponsored", "sr",
        "subscribe", "tag", "tags", "toolbar", "trending", "updated", "widget", "widgets",
    ]
    fileprivate static let publishedKeys = [
        "article:published_time", "publication_date", "pubdate", "publishdate", "dc.date", "datepublished",
        "citation_publication_date", "citation_date", "citation_online_date", "date",
    ]
    fileprivate static let authorSelectors = ["a[rel~=author]", ".byline", "[itemprop=author]", ".author"]

    private let document: Document
    private let url: URL?
    private var metrics: [Element: Metrics] = [:]
    private var nextIndex = 0

    init(document: Document, url: URL?) {
        self.document = document
        self.url = url
    }

    func extract() throws -> SourceDocument {
        let metadata = try PageMetadata(document: document)
        guard let body = document.body() else { throw SourceError.noArticle }
        let pageHeading = try firstHeading(in: body)
        measure(body)
        if let core = try densest(in: body) {
            try removeJunk(from: body, protecting: core)
        }
        measure(body)
        let container = try selectContainer(in: body)
        let title = try articleTitle(in: container, pageHeading: pageHeading, metadata: metadata)
        try prune(container, titled: title)
        try removeHollowElements(in: container)
        let paragraphs = ParagraphWalker.paragraphs(of: container)
        guard paragraphs.reduce(0, { $0 + $1.count }) >= 200 else { throw SourceError.noArticle }
        return try SourceDocument(
            title: title,
            author: metadata.author,
            url: url,
            published: metadata.published,
            paragraphs: paragraphs,
            html: cleanHTML(of: container)
        )
    }

    // MARK: - Measuring

    private func measure(_ body: Element) {
        metrics = [:]
        nextIndex = 0
        measure(body, insideLink: false)
    }

    @discardableResult
    private func measure(_ node: Node, insideLink: Bool) -> (text: Int, linkText: Int) {
        if let text = node as? TextNode {
            let length = text.text().trimmingCharacters(in: .whitespacesAndNewlines).count
            return (length, insideLink ? length : 0)
        }
        guard let element = node as? Element else { return (0, 0) }
        let tag = element.tagName()
        var result = Metrics()
        result.index = nextIndex
        nextIndex += 1
        result.tags = 1
        for child in element.getChildNodes() {
            let (text, linkText) = measure(child, insideLink: insideLink || tag == "a")
            result.text += text
            result.linkText += linkText
            if let childElement = child as? Element, let childMetrics = metrics[childElement] {
                result.tags += childMetrics.tags
                result.units += childMetrics.units
                if childMetrics.firstUnit >= 0 {
                    result.firstUnit = result.firstUnit < 0 ? childMetrics.firstUnit : min(result.firstUnit, childMetrics.firstUnit)
                    result.lastUnit = max(result.lastUnit, childMetrics.lastUnit)
                }
                if Self.blockTags.contains(childElement.tagName()) { continue }
                result.ownText += childMetrics.ownText
                result.ownLinkText += childMetrics.ownLinkText
            } else {
                result.ownText += text
                result.ownLinkText += linkText
            }
        }
        if Self.blockTags.contains(tag), result.ownText >= 25, result.ownLinkText <= result.ownText / 4,
           result.ownText >= 60 || Self.ownText(of: element).last.map({ Self.sentenceEnds.contains($0) || $0 == ":" }) == true {
            result.isUnit = true
            result.units += 1
            result.firstUnit = result.index
            result.lastUnit = max(result.index, result.lastUnit)
        }
        metrics[element] = result
        return (result.text, result.linkText)
    }

    /// The block with the most text per tag and the fewest links in it.
    private func densest(in root: Element) throws -> Element? {
        var top: Element?
        var topScore = 0.0
        for element in [root] + (try root.getAllElements().array()) {
            guard let m = metrics[element], Self.blockTags.contains(element.tagName()), m.text >= 25 else { continue }
            if m.score > topScore {
                top = element
                topScore = m.score
            }
        }
        return top
    }

    /// The densest block, widened through wrappers that hold a single text unit.
    private func selectContainer(in body: Element) throws -> Element {
        guard var container = try densest(in: body) else { throw SourceError.noArticle }
        while metrics[container]?.units ?? 0 <= 1, let parent = container.parent(), parent.tagName() != "html" {
            container = parent
        }
        return container
    }

    // MARK: - Junk

    /// Drops what never is article text: scripts, hidden boxes, navigation, and elements whose class or id names them
    /// boilerplate. That last rule spares `core` and its ancestors: a wrapper may be called "footer" and still hold the
    /// whole article.
    private func removeJunk(from body: Element, protecting core: Element) throws {
        var protected: Set<Element> = [core]
        var ancestor = core.parent()
        while let element = ancestor, element !== body {
            protected.insert(element)
            ancestor = element.parent()
        }
        for element in try body.getAllElements().array() {
            let tag = element.tagName()
            if try Self.invisibleTags.contains(tag) || element.hasAttr("hidden") || isDisplayNone(element) {
                try element.remove()
                continue
            }
            guard !protected.contains(element) else { continue }
            let ariaHidden = try element.attr("aria-hidden") == "true"
            let outsideArticle = tag == "header" && !element.parents().array().contains { ["article", "main"].contains($0.tagName()) }
            if try ariaHidden || outsideArticle || Self.controlTags.contains(tag) || isBoilerplate(element) {
                try element.remove()
            }
        }
    }

    private func isDisplayNone(_ element: Element) throws -> Bool {
        let style = try element.attr("style").lowercased().filter { !$0.isWhitespace }
        return style.contains("display:none") || style.contains("visibility:hidden")
    }

    private func isBoilerplate(_ element: Element) throws -> Bool {
        guard !Self.containerTags.contains(element.tagName()) else { return false }
        let identity = try element.attr("class") + " " + element.attr("id")
        return !Self.tokens(of: identity).filter { Self.boilerplateTokens.contains($0) }.isEmpty
    }

    private static func tokens(of text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var previous: Character?
        for character in text {
            if character.isASCII, character.isLetter {
                if let previous, previous.isLowercase, character.isUppercase, !current.isEmpty {
                    tokens.append(current.lowercased())
                    current = ""
                }
                current.append(character)
            } else if !current.isEmpty {
                tokens.append(current.lowercased())
                current = ""
            }
            previous = character
        }
        if !current.isEmpty { tokens.append(current.lowercased()) }
        return tokens
    }

    // MARK: - Trimming

    /// Keeps the run from the first to the last paragraph-like block, whatever sits between them, and a closing run of
    /// figures, lists and quotes. Text before and after that run goes: dates, bylines, share rows, related links.
    /// A short sentence right at either end of the run is kept too: an opener like "Sleep is not lost time." is
    /// an article's first paragraph.
    private func prune(_ container: Element, titled title: String) throws {
        guard metrics[container]?.units ?? 0 > 0 else { return }
        let blocks = try container.getAllElements().array().filter {
            Self.blockTags.contains($0.tagName()) && (metrics[$0]?.ownText ?? 0) > 0
        }
        guard
            var start = blocks.firstIndex(where: { metrics[$0]?.isUnit == true }),
            var end = blocks.lastIndex(where: { metrics[$0]?.isUnit == true })
        else { return }
        while start > 0, isProseFragment(blocks[start - 1]) || isOpeningHeading(blocks[start - 1]) { start -= 1 }
        while end + 1 < blocks.count, isProseFragment(blocks[end + 1]) { end += 1 }
        let lower = metrics[blocks[start]]?.index ?? 0
        let upper = metrics[blocks[end]]?.index ?? 0
        var closingRunIsOpen = true
        try pruneChildren(of: container, from: lower, to: upper, titled: title.lowercased(), closingRunIsOpen: &closingRunIsOpen)
        try removeTrailingHeadings(in: container)
    }

    /// A short paragraph of its own words that ends a sentence, unlike a label, a date or a link row.
    private func isProseFragment(_ element: Element) -> Bool {
        guard let m = metrics[element], element.tagName() == "p", m.ownLinkText == 0, m.ownText >= 8 else { return false }
        return Self.ownText(of: element).last.map { Self.sentenceEnds.contains($0) } ?? false
    }

    /// A heading that introduces the article's first paragraph, such as "Introduction".
    private func isOpeningHeading(_ element: Element) -> Bool {
        guard let m = metrics[element], Self.sectionHeadingTags.contains(element.tagName()) else { return false }
        return m.ownLinkText == 0 && m.ownText <= 80
    }

    /// A heading introduces what follows it, so one left as the last text of the article lost its material.
    private func removeTrailingHeadings(in container: Element) throws {
        for element in try container.getAllElements().array().reversed() {
            guard element !== container, (metrics[element]?.ownText ?? 0) > 0 else { continue }
            guard Self.headingTags.contains(element.tagName()) else { break }
            try element.remove()
        }
    }

    /// An element after the last paragraph that still reads as part of the article: a heading, figure, list or quote
    /// of its own, or a wrapper holding one.
    private func closesArticle(_ element: Element) throws -> Bool {
        if Self.closingTags.contains(element.tagName()) { return true }
        return try !element.select("figure, blockquote, pre, table").isEmpty()
    }

    /// The text directly in an element and in its inline children, without what its block children hold.
    private static func ownText(of element: Element) -> String {
        var result = ""
        for node in element.getChildNodes() {
            if let text = node as? TextNode {
                result += text.text()
            } else if let child = node as? Element, !blockTags.contains(child.tagName()) {
                result += ownText(of: child)
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func pruneChildren(
        of parent: Element,
        from first: Int,
        to last: Int,
        titled title: String,
        closingRunIsOpen: inout Bool
    ) throws {
        for child in parent.children().array() {
            let tag = child.tagName()
            guard Self.blockTags.contains(tag) else { continue }
            let m = metrics[child] ?? Metrics()
            if Self.headingTags.contains(tag), !title.isEmpty,
               let heading = SourceDocument.nonEmpty(try child.text(), normalized: false)?.lowercased(),
               heading == title || (heading.hasSuffix(title) && heading.count - title.count <= 12) {
                try child.remove()
                continue
            }
            if m.units > 0 {
                try pruneChildren(of: child, from: first, to: last, titled: title, closingRunIsOpen: &closingRunIsOpen)
            } else if m.text > 0 {
                if m.index < first || m.linkDensity > 0.5 {
                    try child.remove()
                } else if m.index > last {
                    if closingRunIsOpen && m.linkDensity <= 0.25, try closesArticle(child) { continue }
                    try child.remove()
                    closingRunIsOpen = false
                }
            }
        }
    }

    /// Elements left without text or images once their neighbours are gone.
    private func removeHollowElements(in container: Element) throws {
        for element in try container.getAllElements().array().reversed() where element !== container && isHollow(element) {
            try element.remove()
        }
    }

    private func isHollow(_ element: Element) -> Bool {
        if Self.voidTags.contains(element.tagName()) { return false }
        return element.getChildNodes().allSatisfy { node in
            if let text = node as? TextNode { return text.isBlank() }
            if let child = node as? Element { return Self.voidTags.contains(child.tagName()) }
            return true
        }
    }

    // MARK: - Title

    /// The Open Graph headline, else the article's own heading, else the page title without the site name. A one- or
    /// two-word headline that lost to the site name comes back when the page's own heading repeats it.
    /// `pageHeading` is the page's first heading, read before junk removal could take it.
    private func articleTitle(in container: Element, pageHeading: String?, metadata: PageMetadata) throws -> String {
        if let headline = metadata.headline { return headline }
        if let heading = try firstHeading(in: container) { return heading }
        if let rejected = metadata.rejectedHead, let pageHeading, pageHeading.caseInsensitiveCompare(rejected) == .orderedSame {
            return rejected
        }
        if !metadata.title.isEmpty { return metadata.title }
        return pageHeading ?? url?.host ?? ""
    }

    private func firstHeading(in root: Element) throws -> String? {
        for heading in try root.getElementsByTag("h1").array() {
            let text = SourceDocument.normalize(try heading.text())
            if text.count >= 4 { return text }
        }
        return nil
    }

    // MARK: - HTML

    private func cleanHTML(of container: Element) throws -> String {
        for element in try container.getAllElements().array() + [container] {
            try sanitize(element)
        }
        return try container.outerHtml()
    }

    private func sanitize(_ element: Element) throws {
        let tag = element.tagName()
        if tag == "img", try element.attr("src").isEmpty {
            try element.attr("src", element.attr("data-src"))
        }
        let kept: Set<String> = switch tag {
        case "a": ["href"]
        case "img": ["src", "alt", "width", "height"]
        case "time": ["datetime"]
        default: []
        }
        for attribute in element.getAttributes()?.asList() ?? [] where !kept.contains(attribute.getKey().lowercased()) {
            try element.removeAttr(attribute.getKey())
        }
        if tag == "a" || tag == "img" {
            let key = tag == "a" ? "href" : "src"
            let absolute = try element.absUrl(key)
            if absolute.isEmpty || absolute.lowercased().hasPrefix("javascript:") {
                try element.removeAttr(key)
            } else {
                try element.attr(key, absolute)
            }
        }
    }
}

private struct ParagraphWalker {
    private var paragraphs: [String] = []
    private var buffer = ""
    private var breaks = 0

    static func paragraphs(of root: Element) -> [String] {
        var walker = ParagraphWalker()
        walker.walk(root)
        walker.flush()
        return walker.paragraphs
    }

    private mutating func walk(_ element: Element) {
        for node in element.getChildNodes() {
            if let text = node as? TextNode {
                append(text.text())
            } else if let child = node as? Element {
                let tag = child.tagName()
                if tag == "br" {
                    breaks += 1
                } else if Readability.blockTags.contains(tag) {
                    flush()
                    walk(child)
                    flush()
                } else {
                    walk(child)
                }
            }
        }
    }

    private mutating func append(_ text: String) {
        guard !text.isEmpty else { return }
        if breaks >= 2 {
            flush()
        } else if breaks == 1, !buffer.isEmpty {
            buffer += " "
        }
        breaks = 0
        buffer += text
    }

    private mutating func flush() {
        breaks = 0
        if let paragraph = SourceDocument.nonEmpty(buffer) { paragraphs.append(paragraph) }
        buffer = ""
    }
}

private struct PageMetadata {
    /// `og:title` or `citation_title`: the headline exactly as the page announces it.
    let headline: String?
    /// The `<title>` without the site name.
    let title: String
    /// The words before the separator when the site name after them looked more like a headline.
    let rejectedHead: String?
    let author: String?
    let published: Date?

    init(document: Document) throws {
        var properties: [String: String] = [:]
        var citationAuthors: [String] = []
        for meta in try document.getElementsByTag("meta").array() {
            let content = try meta.attr("content").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { continue }
            for name in [try meta.attr("property"), try meta.attr("name"), try meta.attr("itemprop")] {
                let key = name.lowercased()
                if key == "citation_author" { citationAuthors.append(content) }
                if !key.isEmpty, properties[key] == nil { properties[key] = content }
            }
        }
        self.headline = ["og:title", "citation_title"]
            .lazy
            .compactMap { properties[$0] }
            .compactMap { SourceDocument.nonEmpty(Self.cleanTitle($0).text) }
            .first
        let pageTitle = Self.cleanTitle(try document.title())
        self.title = SourceDocument.nonEmpty(pageTitle.text) ?? ""
        self.rejectedHead = pageTitle.rejectedHead

        var jsonAuthor: String?
        var jsonDate: String?
        for script in try document.select(#"script[type="application/ld+json"]"#).array() {
            guard jsonAuthor == nil || jsonDate == nil,
                  let object = try? JSONSerialization.jsonObject(with: Data(script.data().utf8))
            else { continue }
            if jsonDate == nil { jsonDate = Self.firstString(under: "datePublished", in: object) }
            if jsonAuthor == nil { jsonAuthor = Self.authorName(in: object) }
        }
        var elementAuthor: String?
        for selector in Readability.authorSelectors {
            guard let element = try document.select(selector).first() else { continue }
            let text = SourceDocument.normalize(try element.text())
            if (2...80).contains(text.count) {
                elementAuthor = text.hasPrefix("By ") ? String(text.dropFirst(3)) : text
                break
            }
        }
        let metaAuthor = ["author", "article:author", "dc.creator"].lazy
            .compactMap { properties[$0] }
            .first { !$0.lowercased().hasPrefix("http") }
        self.author = metaAuthor
            ?? SourceDocument.nonEmpty(citationAuthors.joined(separator: ", "))
            ?? jsonAuthor
            ?? elementAuthor

        var elementDate: Date?
        for time in try document.select("time[datetime]").array() {
            if let date = DateParsing.parse(try time.attr("datetime")) {
                elementDate = date
                break
            }
        }
        self.published = Readability.publishedKeys.lazy
            .compactMap { properties[$0] }
            .compactMap(DateParsing.parse)
            .first
            ?? jsonDate.flatMap(DateParsing.parse)
            ?? elementDate
    }

    private static func firstString(under key: String, in object: Any) -> String? {
        firstValue(under: key, in: object) as? String
    }

    private static func authorName(in object: Any) -> String? {
        guard let author = firstValue(under: "author", in: object) else { return nil }
        if let name = author as? String { return name }
        return firstString(under: "name", in: author)
    }

    private static func firstValue(under key: String, in object: Any) -> Any? {
        if let dictionary = object as? [String: Any] {
            if let value = dictionary[key] { return value }
            for (_, value) in dictionary.sorted(by: { $0.key < $1.key }) {
                if let found = firstValue(under: key, in: value) { return found }
            }
        }
        for item in (object as? [Any]) ?? [] {
            if let found = firstValue(under: key, in: item) { return found }
        }
        return nil
    }

    /// A page title often carries the site name after its last separator: keep the side that reads like a headline,
    /// and report the other side when it was dropped for being short.
    static func cleanTitle(_ raw: String) -> (text: String, rejectedHead: String?) {
        let title = SourceDocument.normalize(raw)
        let cut = [" | ", " – ", " — ", " - ", " · ", " » ", " :: ", " ― "]
            .lazy
            .compactMap { title.range(of: $0) }
            .max { $0.lowerBound < $1.lowerBound }
        guard let cut else { return (title, nil) }
        let head = title[..<cut.lowerBound]
        let tail = title[cut.upperBound...]
        let headWords = head.split(separator: " ").count
        let tailWords = tail.split(separator: " ").count
        return headWords >= 3 || headWords >= tailWords ? (String(head), nil) : (String(tail), String(head))
    }
}

enum DateParsing {
    private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let dayOnly: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// ISO 8601, `yyyy-MM-dd`, and the `yyyy/MM/dd` of citation tags. A time without a zone is taken as UTC.
    static func parse(_ raw: String) -> Date? {
        let text = SourceDocument.normalize(raw)
        guard !text.isEmpty else { return nil }
        if let date = plain.date(from: text) ?? fractional.date(from: text) { return date }
        if text.count == 10 { return dayOnly.date(from: text) }
        if let parts = text.wholeMatch(of: #/(\d{4})/(\d{1,2})/(\d{1,2})(?:/[A-Za-z]+)?/#),
           let month = Int(parts.2), let day = Int(parts.3) {
            return dayOnly.date(from: "\(parts.1)-\(String(format: "%02d", month))-\(String(format: "%02d", day))")
        }
        let hasZone = text.dropFirst(10).contains { $0 == "Z" || $0 == "+" || $0 == "-" }
        guard text.count > 10, !hasZone, ["T", " "].contains(text[text.index(text.startIndex, offsetBy: 10)]) else { return nil }
        let iso = text.replacingOccurrences(of: " ", with: "T") + "Z"
        return plain.date(from: iso) ?? fractional.date(from: iso)
    }
}
