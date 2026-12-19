import Foundation
import GRDB

public struct MnemonicRepository: Sendable {
    let db: DatabaseQueue

    /// Saves the text for the word and kind. A generated text never replaces a user's own; a user's own always wins.
    public func save(_ mnemonic: Mnemonic, at now: Date = Date()) async throws -> Mnemonic {
        try await db.write { db in
            var stamped = mnemonic
            stamped.createdAt = now
            stamped.updatedAt = now
            return try Self.store(stamped, in: db).record
        }
    }

    public func mnemonic(for word: String, kind: MnemonicKind) async throws -> Mnemonic? {
        try await db.read { db in
            try Mnemonic.fetchOne(db, sql: "SELECT * FROM mnemonics WHERE word = ? AND kind = ?", arguments: [word.trimmed.lowercased(), kind.rawValue])
        }
    }

    public func mnemonics(for word: String) async throws -> [Mnemonic] {
        try await db.read { db in
            try Mnemonic.fetchAll(db, sql: "SELECT * FROM mnemonics WHERE word = ? ORDER BY kind", arguments: [word.trimmed.lowercased()])
        }
    }

    public func all() async throws -> [Mnemonic] {
        try await db.read { db in try Self.all(in: db) }
    }

    static func all(in db: Database) throws -> [Mnemonic] {
        try Mnemonic.fetchAll(db, sql: "SELECT * FROM mnemonics ORDER BY word, kind")
    }

    /// `incoming` carries its own timestamps: now for a fresh save, the backup's dates for an import.
    static func store(_ incoming: Mnemonic, in db: Database) throws -> (record: Mnemonic, written: Bool) {
        var saved = incoming
        saved.word = incoming.word.trimmed.lowercased()
        let existing = try Mnemonic.fetchOne(
            db, sql: "SELECT * FROM mnemonics WHERE word = ? AND kind = ?", arguments: [saved.word, saved.kind.rawValue])
        if let existing {
            if existing.isUserOverride, !saved.isUserOverride { return (existing, false) }
            if existing.updatedAt >= saved.updatedAt { return (existing, false) }
        }
        saved.createdAt = min(existing?.createdAt ?? saved.createdAt, saved.createdAt)
        try db.execute(
            sql: "INSERT OR REPLACE INTO mnemonics (word, kind, text, source, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?)",
            arguments: [saved.word, saved.kind.rawValue, saved.text, saved.source.storageKey, saved.createdAt, saved.updatedAt])
        let stored = try justWritten(Mnemonic.fetchOne(
            db, sql: "SELECT * FROM mnemonics WHERE word = ? AND kind = ?", arguments: [saved.word, saved.kind.rawValue]))
        return (stored, true)
    }
}
