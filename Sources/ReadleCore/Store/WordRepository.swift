import Foundation
import GRDB

public struct WordRepository: Sendable {
    let db: DatabaseQueue

    /// The events that move a word between states.
    enum Action {
        case lookedUp
        case markedForReview
        case markedMastered
        case markedIgnored
    }

    /// Opening the word card. An unseen word becomes `learning`; other states are kept.
    public func recordLookup(_ word: String, at now: Date = Date()) async throws -> WordRecord {
        try await db.write { db in try Self.apply(.lookedUp, to: word, at: now, in: db) }
    }

    /// "I know it": no longer marked in articles and never served for review.
    public func markMastered(_ word: String, at now: Date = Date()) async throws -> WordRecord {
        try await db.write { db in try Self.apply(.markedMastered, to: word, at: now, in: db) }
    }

    /// "Too easy": ignored stays ignored even if "I know it" is tapped later.
    public func markIgnored(_ word: String, at now: Date = Date()) async throws -> WordRecord {
        try await db.write { db in try Self.apply(.markedIgnored, to: word, at: now, in: db) }
    }

    public func record(for word: String) async throws -> WordRecord? {
        try await db.read { db in
            try WordRecord.fetchOne(db, sql: "SELECT * FROM word_records WHERE word = ?", arguments: [Self.normalized(word)])
        }
    }

    /// States of the given words. A missing key means `unseen`.
    public func states(of words: [String]) async throws -> [String: WordState] {
        let wanted = Array(Set(words.map(Self.normalized))).filter { !$0.isEmpty }
        return try await db.read { db in
            var states: [String: WordState] = [:]
            for start in stride(from: 0, to: wanted.count, by: 500) {
                let chunk = Array(wanted[start..<min(start + 500, wanted.count)])
                let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
                let rows = try Row.fetchAll(db, sql: "SELECT word, state FROM word_records WHERE word IN (\(placeholders))", arguments: StatementArguments(chunk))
                for row in rows {
                    let word = try row.decode(String.self, forColumn: "word")
                    let state = try row.decode(Int.self, forColumn: "state")
                    states[word] = WordState(rawValue: state)
                }
            }
            return states
        }
    }

    /// Every state is present in the result, so `counts[.unseen]` is 0 rather than missing.
    public func counts() async throws -> [WordState: Int] {
        try await db.read { db in
            var counts: [WordState: Int] = [:]
            for state in WordState.allCases {
                counts[state] = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM word_records WHERE state = ?", arguments: [state.rawValue])
            }
            return counts
        }
    }

    /// Words that reached `mastered` on or after `date`.
    public func masteredCount(since date: Date) async throws -> Int {
        try await db.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM word_records WHERE state = ? AND stateChangedAt >= ?", arguments: [WordState.mastered.rawValue, date])
        } ?? 0
    }

    public func all() async throws -> [WordRecord] {
        try await db.read { db in try Self.all(in: db) }
    }

    static func all(in db: Database) throws -> [WordRecord] {
        try WordRecord.fetchAll(db, sql: "SELECT * FROM word_records ORDER BY word")
    }

    /// Import rule: the record changed last wins. Returns whether the incoming record was written.
    static func merge(_ incoming: WordRecord, in db: Database) throws -> Bool {
        let current = try WordRecord.fetchOne(db, sql: "SELECT * FROM word_records WHERE word = ?", arguments: [incoming.word])
        if let current, current.updatedAt >= incoming.updatedAt { return false }
        try db.execute(
            sql: "INSERT OR REPLACE INTO word_records (word, state, lookupCount, firstSeenAt, lastSeenAt, stateChangedAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?)",
            arguments: [
                incoming.word, incoming.state.rawValue, incoming.lookupCount, incoming.firstSeenAt, incoming.lastSeenAt,
                incoming.stateChangedAt, incoming.updatedAt,
            ])
        return true
    }

    static func normalized(_ word: String) -> String {
        word.trimmed.lowercased()
    }

    static func apply(_ action: Action, to rawWord: String, at now: Date, in db: Database) throws -> WordRecord {
        let word = normalized(rawWord)
        let current = try WordRecord.fetchOne(db, sql: "SELECT * FROM word_records WHERE word = ?", arguments: [word])
        let record = transition(current, action: action, word: word, now: now)
        try db.execute(
            sql: """
                INSERT INTO word_records (word, state, lookupCount, firstSeenAt, lastSeenAt, stateChangedAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(word) DO UPDATE SET
                    state = excluded.state, lookupCount = excluded.lookupCount, firstSeenAt = excluded.firstSeenAt,
                    lastSeenAt = excluded.lastSeenAt, stateChangedAt = excluded.stateChangedAt, updatedAt = excluded.updatedAt
                """,
            arguments: [
                record.word, record.state.rawValue, record.lookupCount, record.firstSeenAt, record.lastSeenAt,
                record.stateChangedAt, record.updatedAt,
            ])
        return record
    }

    static func transition(_ current: WordRecord?, action: Action, word: String, now: Date) -> WordRecord {
        var record = current ?? WordRecord(
            word: word, state: .unseen, lookupCount: 0, firstSeenAt: nil, lastSeenAt: nil, stateChangedAt: nil, updatedAt: now)
        let previous = record.state
        switch action {
        case .lookedUp:
            record.lookupCount += 1
            record.lastSeenAt = now
            if record.firstSeenAt == nil { record.firstSeenAt = now }
            if record.state == .unseen { record.state = .learning }
        case .markedForReview:
            record.state = .reviewing
        case .markedMastered:
            if record.state != .ignored { record.state = .mastered }
        case .markedIgnored:
            record.state = .ignored
        }
        if record.state != previous { record.stateChangedAt = now }
        record.updatedAt = now
        return record
    }
}
