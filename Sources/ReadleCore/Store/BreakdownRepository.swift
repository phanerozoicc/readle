import Foundation
import GRDB

public struct BreakdownRepository: Sendable {
    let db: DatabaseQueue

    /// Caches the breakdown under its sentence and model tag and lights the grammar nodes it covers.
    /// Saving the same sentence with the same model tag again replaces the stored text in place.
    public func save(_ breakdown: SentenceBreakdown, at now: Date = Date()) async throws -> SentenceBreakdown {
        try await db.write { db in try Self.save(breakdown, at: now, in: db) }
    }

    /// The cached breakdown for a sentence: the one made by `modelTag` if it exists, otherwise the newest
    /// made by any model, so switching backends never re-generates a sentence.
    public func cached(sentence: String, modelTag: String) async throws -> SentenceBreakdown? {
        try await db.read { db in
            try SentenceBreakdown.fetchOne(
                db,
                sql: "SELECT * FROM sentence_breakdowns WHERE sentence = ? ORDER BY modelTag = ? DESC, createdAt DESC LIMIT 1",
                arguments: [sentence.trimmed, modelTag])
        }
    }

    public func setFeedback(_ feedback: BreakdownFeedback, for id: Int64) async throws {
        try await db.write { db in
            try db.execute(sql: "UPDATE sentence_breakdowns SET feedback = ? WHERE id = ?", arguments: [feedback.rawValue, id])
        }
    }

    /// Removes one cached explanation so the sentence is sent to the LLM again.
    public func delete(id: Int64) async throws {
        try await db.write { db in
            try db.execute(sql: "DELETE FROM sentence_breakdowns WHERE id = ?", arguments: [id])
        }
    }

    static func save(_ breakdown: SentenceBreakdown, at now: Date, in db: Database) throws -> SentenceBreakdown {
        var saved = breakdown
        saved.sentence = breakdown.sentence.trimmed
        saved.createdAt = now
        saved.feedback = .unset
        let values = try columns(saved)
        let identity: StatementArguments = [saved.sentence, saved.modelTag]
        if let id = try Int64.fetchOne(db, sql: "SELECT id FROM sentence_breakdowns WHERE sentence = ? AND modelTag = ?", arguments: identity) {
            var update = StatementArguments(values.dropFirst(2))
            update += [id]
            try db.execute(
                sql: """
                    UPDATE sentence_breakdowns SET skeleton = ?, pattern = ?, patternExplanation = ?, modifiers = ?, tense = ?, voice = ?,
                        tenseVoiceExplanation = ?, translation = ?, explanation = ?, tips = ?, feedback = ?, createdAt = ? WHERE id = ?
                    """,
                arguments: update)
            saved.id = id
        } else {
            try db.execute(
                sql: """
                    INSERT INTO sentence_breakdowns (sentence, modelTag, skeleton, pattern, patternExplanation, modifiers, tense, voice, tenseVoiceExplanation, translation, explanation, tips, feedback, createdAt)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: StatementArguments(values))
            saved.id = db.lastInsertedRowID
        }
        if saved.showsSkeleton {
            for nodeID in saved.grammarNodeIDs {
                _ = try GrammarRepository.apply(nodeID, .brokenDown, at: now, in: db)
            }
        }
        return try justWritten(SentenceBreakdown.fetchOne(db, sql: "SELECT * FROM sentence_breakdowns WHERE id = ?", arguments: [saved.id]))
    }

    private static func columns(_ breakdown: SentenceBreakdown) throws -> [any DatabaseValueConvertible?] {
        [
            breakdown.sentence, breakdown.modelTag,
            try JSONText.encode(breakdown.skeleton), breakdown.pattern?.rawValue, breakdown.patternExplanation,
            try JSONText.encode(breakdown.modifiers), breakdown.tense?.rawValue, breakdown.voice.rawValue,
            breakdown.tenseVoiceExplanation, breakdown.translation, breakdown.explanation,
            try JSONText.encode(breakdown.tips), breakdown.feedback.rawValue, breakdown.createdAt,
        ]
    }
}
