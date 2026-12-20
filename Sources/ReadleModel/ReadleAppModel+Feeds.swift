import Foundation
import ReadleCore
import ReadleSources

// MARK: - Feeds, news inbox, import

extension ReadleAppModel {
    // MARK: Feed list

    public func addFeed(url: URL) async {
        do {
            let document = try await services.sources.fetchFeed(at: url)
            let title = document.title.isEmpty ? (url.host ?? url.absoluteString) : document.title
            _ = try await store.feeds.add(url: url, title: title, at: now)
            await reloadFeeds()
            toast = "已添加 \(title)"
        } catch {
            fail(error)
        }
    }

    public func setFeed(_ feed: Feed, isEnabled: Bool) async {
        do {
            try await store.feeds.setEnabled(isEnabled, for: feed.id)
            await reloadFeeds()
        } catch {
            fail(error)
        }
    }

    public func removeFeed(_ feed: Feed) async {
        do {
            try await store.feeds.delete(id: feed.id)
            await reloadFeeds()
            toast = "已移除 \(feed.title)"
        } catch {
            fail(error)
        }
    }

    public func refreshFeeds() async {
        guard !isRefreshingFeeds else { return }
        isRefreshingFeeds = true
        defer { isRefreshingFeeds = false }
        let enabled = feeds.filter(\.isEnabled)
        var refreshed = 0
        var added = 0
        for feed in enabled {
            do {
                let document = try await services.sources.fetchFeed(at: feed.url)
                let headlines = document.items.map {
                    FeedHeadline(feedID: feed.id, url: $0.url, title: $0.title, publishedAt: $0.publishedAt)
                }
                added += try await store.feeds.saveItems(headlines, at: now)
                refreshed += 1
            } catch {
                // One dead feed must not stop the others.
                continue
            }
        }
        await reloadFeeds()
        lastFeedRefresh = FeedRefreshResult(feeds: refreshed, newHeadlines: added, date: now)
    }

    /// Re-reads stored feeds and the newest headlines. Called on start and after any change.
    func reloadFeeds() async {
        do {
            feeds = try await store.feeds.all()
            newsInbox = try await store.feeds.items(limit: 50)
            let library = try await store.articles.list(source: .news, includingArchived: true)
            savedHeadlineURLs = Set(library.compactMap { $0.url?.absoluteString })
        } catch {
            fail(error)
        }
    }

    // MARK: News inbox

    public func openHeadline(_ headline: FeedHeadline) async {
        do {
            let document = try await services.sources.fetchArticle(at: headline.url)
            let feedTitle = feeds.first { $0.id == headline.feedID }?.title
            let draft = Article.Draft(
                title: document.title.isEmpty ? headline.title : document.title,
                text: document.text,
                source: .news,
                difficulty: await assess(document.text),
                subtitle: document.subtitle,
                author: document.author,
                url: document.url,
                feedTitle: feedTitle,
                publishedAt: document.publishedAt ?? headline.publishedAt
            )
            let result = try await store.articles.insert(draft, at: now)
            let article = result.article
            await reloadLibrary()
            await reloadFeeds()
            await open(article)
            if settings.autoRewriteNews, model != nil, article.rewrite == nil,
               let original = preparedVariants[.original], original.difficulty.band != .readable {
                requestRewrite()
                await confirmRewrite()
            }
        } catch {
            fail(error)
        }
    }

    // MARK: Import

    @discardableResult
    public func importText(_ text: String) async throws -> ImportAssessment {
        let document = try PlainTextImporter.importText(text)
        return try await storeImported(document)
    }

    @discardableResult
    public func importFile(at url: URL) async throws -> ImportAssessment {
        let document = try PlainTextImporter.importFile(at: url)
        return try await storeImported(document)
    }

    @discardableResult
    public func importArticle(from url: URL) async throws -> ImportAssessment {
        let document = try await services.sources.fetchArticle(at: url)
        let source = SourceDocument(
            title: document.title, author: document.author, url: document.url,
            published: document.publishedAt, feedTitle: nil,
            paragraphs: [document.text], html: nil
        )
        return try await storeImported(source)
    }

    public func dismissImportAssessment() {
        lastImport = nil
    }

    private func storeImported(_ document: SourceDocument) async throws -> ImportAssessment {
        isImporting = true
        defer { isImporting = false }
        let text = document.normalizedText
        let draft = Article.Draft(
            title: document.title, text: text, source: .imported, difficulty: await assess(text),
            author: document.author, url: document.url, publishedAt: document.published
        )
        let result = try await store.articles.insert(draft, at: now)
        let article = result.article
        let duplicate: Bool = if case .alreadyExists = result { true } else { false }
        await reloadLibrary()
        let assessment = ImportAssessment(
            article: article,
            report: article.difficulty,
            isDuplicate: duplicate,
            guidance: Self.guidance(for: article.difficulty.band)
        )
        lastImport = assessment
        return assessment
    }

    private func assess(_ text: String) async -> DifficultyReport {
        let ceiling = knownWordCeiling
        let dictionary = dictionary
        let prepared = await Task.detached(priority: .userInitiated) {
            PreparedText.prepare(text, variant: .original, dictionary: dictionary, states: [:], ceiling: ceiling)
        }.value
        let states = (try? await store.words.states(of: prepared.tokens.filter(\.isWord).map(\.headword))) ?? [:]
        return prepared.remarked(states: states, ceiling: ceiling).difficulty
    }

    private static func guidance(for band: DifficultyBand) -> String {
        switch band {
        case .readable: "生词不多，可以直接开始读。"
        case .challenging: "有一点难。可以先读，遇到生词停下看词卡。"
        case .tooHard: "生词偏多。建议先改写一版再读。"
        }
    }
}
