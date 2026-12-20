import Foundation
import GRDB

public struct FeedRepository: Sendable {
    let db: DatabaseQueue

    /// Adds a feed, or returns the existing one when the URL is already subscribed.
    public func add(url: URL, title: String, at now: Date = Date()) async throws -> Feed {
        try await db.write { db in
            if let existing = try Feed.fetchOne(db, sql: "SELECT * FROM feeds WHERE url = ?", arguments: [url.absoluteString]) {
                return existing
            }
            try db.execute(sql: "INSERT INTO feeds (url, title, createdAt, lastFetchedAt, isEnabled) VALUES (?, ?, ?, NULL, 1)", arguments: [url.absoluteString, title, now])
            return try justWritten(Feed.fetchOne(db, sql: "SELECT * FROM feeds WHERE id = ?", arguments: [db.lastInsertedRowID]))
        }
    }

    public func all() async throws -> [Feed] {
        try await db.read { db in try Feed.fetchAll(db, sql: "SELECT * FROM feeds ORDER BY createdAt, id") }
    }

    public func setEnabled(_ enabled: Bool, for id: Int64) async throws {
        try await db.write { db in
            try db.execute(sql: "UPDATE feeds SET isEnabled = ? WHERE id = ?", arguments: [enabled, id])
        }
    }

    /// Removes the feed together with its headlines.
    public func delete(id: Int64) async throws {
        try await db.write { db in
            try db.execute(sql: "DELETE FROM feed_items WHERE feedID = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM feeds WHERE id = ?", arguments: [id])
        }
    }

    /// Stores headlines that are not stored yet and stamps their feeds as fetched. Returns how many were new.
    public func saveItems(_ items: [FeedHeadline], at now: Date = Date()) async throws -> Int {
        try await db.write { db in
            var inserted = 0
            var feedIDs = Set<Int64>()
            for item in items {
                feedIDs.insert(item.feedID)
                try db.execute(
                    sql: "INSERT OR IGNORE INTO feed_items (feedID, url, title, publishedAt, fetchedAt) VALUES (?, ?, ?, ?, ?)",
                    arguments: [item.feedID, item.url.absoluteString, item.title, item.publishedAt, now])
                if db.changesCount > 0 {
                    inserted += 1
                }
            }
            for feedID in feedIDs {
                try db.execute(sql: "UPDATE feeds SET lastFetchedAt = ? WHERE id = ?", arguments: [now, feedID])
            }
            return inserted
        }
    }

    /// Newest headlines first across all feeds.
    public func items(limit: Int = 50) async throws -> [FeedHeadline] {
        try await db.read { db in
            try FeedHeadline.fetchAll(db, sql: "SELECT * FROM feed_items ORDER BY COALESCE(publishedAt, fetchedAt) DESC, id DESC LIMIT ?", arguments: [limit])
        }
    }
}

public struct SettingsRepository: Sendable {
    let db: DatabaseQueue

    /// The stored settings, or the defaults before the first save.
    public func load() async throws -> AppSettings {
        try await db.read { db in try Self.load(in: db) }
    }

    public func save(_ settings: AppSettings) async throws {
        try await db.write { db in try Self.save(settings, in: db) }
    }

    static func load(in db: Database) throws -> AppSettings {
        try AppSettings.fetchOne(db, sql: "SELECT * FROM settings WHERE id = 1") ?? .default
    }

    static func save(_ settings: AppSettings, in db: Database) throws {
        let values: [any DatabaseValueConvertible?] = [
            settings.dailyMinutes.rawValue, settings.newWordsPerDay, settings.reviewsPerDay, settings.targetRetention,
            settings.voiceLocale.rawValue, settings.speechSpeed.rawValue, settings.autoSpeakOnTap, settings.showTranslation,
            settings.widgetEnabled, settings.widgetLayout.rawValue, settings.dailyArticleEnabled,
            settings.autoGenerateMnemonics, settings.autoRewriteNews,
        ]
        try db.execute(
            sql: """
                INSERT INTO settings (id, dailyMinutes, newWordsPerDay, reviewsPerDay, targetRetention, voiceLocale, speechSpeed, autoSpeakOnTap, showTranslation, widgetEnabled, widgetLayout, dailyArticleEnabled, autoGenerateMnemonics, autoRewriteNews)
                VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    dailyMinutes = excluded.dailyMinutes, newWordsPerDay = excluded.newWordsPerDay, reviewsPerDay = excluded.reviewsPerDay,
                    targetRetention = excluded.targetRetention, voiceLocale = excluded.voiceLocale, speechSpeed = excluded.speechSpeed,
                    autoSpeakOnTap = excluded.autoSpeakOnTap, showTranslation = excluded.showTranslation,
                    widgetEnabled = excluded.widgetEnabled, widgetLayout = excluded.widgetLayout,
                    dailyArticleEnabled = excluded.dailyArticleEnabled, autoGenerateMnemonics = excluded.autoGenerateMnemonics,
                    autoRewriteNews = excluded.autoRewriteNews
                """,
            arguments: StatementArguments(values))
    }
}
