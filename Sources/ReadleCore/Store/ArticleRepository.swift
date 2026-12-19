import CryptoKit
import Foundation
import GRDB

public struct ArticleRepository: Sendable {
    let db: DatabaseQueue

    /// Inserts the draft, or returns the stored article when the same text is already in the library.
    public func insert(_ draft: Article.Draft, at now: Date = Date()) async throws -> ArticleInsertResult {
        try await db.write { db in try Self.insert(draft, at: now, in: db) }
    }

    public func article(id: Int64) async throws -> Article? {
        try await db.read { db in
            try Article.fetchOne(db, sql: "SELECT * FROM articles WHERE id = ?", arguments: [id])
        }
    }

    /// Newest first. `publishedAt` decides the order, falling back to `createdAt`.
    public func list(
        source: ArticleSourceKind? = nil,
        includingArchived: Bool = false,
        limit: Int? = nil
    ) async throws -> [Article] {
        try await db.read { db in
            var clauses: [String] = []
            var arguments: StatementArguments = []
            if let source {
                clauses.append("source = ?")
                arguments += [source.rawValue]
            }
            if !includingArchived {
                clauses.append("archivedAt IS NULL")
            }
            var sql = "SELECT * FROM articles"
            if !clauses.isEmpty {
                sql += " WHERE " + clauses.joined(separator: " AND ")
            }
            sql += " ORDER BY COALESCE(publishedAt, createdAt) DESC, id DESC"
            if let limit {
                sql += " LIMIT \(limit)"
            }
            return try Article.fetchAll(db, sql: sql, arguments: arguments)
        }
    }

    public func saveRewrite(_ rewrite: ArticleRewrite, for id: Int64) async throws -> Article {
        try await db.write { db in
            try db.execute(sql: "UPDATE articles SET rewrite = ? WHERE id = ?", arguments: [try JSONText.encode(rewrite), id])
            return try Self.fetch(id, in: db)
        }
    }

    public func markRead(_ id: Int64, at now: Date = Date()) async throws -> Article {
        try await db.write { db in
            try db.execute(sql: "UPDATE articles SET readAt = ? WHERE id = ?", arguments: [now, id])
            return try Self.fetch(id, in: db)
        }
    }

    /// Archived articles drop out of the default listing; their text and review cards stay.
    public func archive(_ id: Int64, at now: Date = Date()) async throws -> Article {
        try await db.write { db in
            try db.execute(sql: "UPDATE articles SET archivedAt = ? WHERE id = ?", arguments: [now, id])
            return try Self.fetch(id, in: db)
        }
    }

    static func insert(_ draft: Article.Draft, at now: Date, in db: Database) throws -> ArticleInsertResult {
        let hash = contentHash(of: draft.text)
        if let existing = try Article.fetchOne(db, sql: "SELECT * FROM articles WHERE contentHash = ?", arguments: [hash]) {
            return .alreadyExists(existing)
        }
        try db.execute(
            sql: """
                INSERT INTO articles (title, subtitle, author, url, source, feedTitle, publishedAt, text, rewrite, difficulty, contentHash, createdAt, archivedAt, readAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, NULL, NULL)
                """,
            arguments: [
                draft.title, draft.subtitle, draft.author, draft.url?.absoluteString, draft.source.rawValue,
                draft.feedTitle, draft.publishedAt, draft.text, try JSONText.encode(draft.difficulty), hash, now,
            ])
        return .inserted(try fetch(db.lastInsertedRowID, in: db))
    }

    static func fetch(_ id: Int64, in db: Database) throws -> Article {
        guard let article = try Article.fetchOne(db, sql: "SELECT * FROM articles WHERE id = ?", arguments: [id]) else {
            throw ReadleStoreError.articleNotFound(id)
        }
        return article
    }

    /// Two texts are the same article once whitespace and letter case are normalized.
    static func contentHash(of text: String) -> String {
        let normalized = text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        return SHA256.hash(data: Data(normalized.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
