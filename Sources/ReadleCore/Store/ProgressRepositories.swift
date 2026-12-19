import Foundation
import GRDB

public struct GrammarRepository: Sendable {
    let db: DatabaseQueue

    /// The node appeared in an article that was read.
    public func markSeen(_ nodeID: String, at now: Date = Date()) async throws -> GrammarProgress {
        try await mark(nodeID, .seen, at: now)
    }

    /// The user opened a breakdown that covers the node.
    public func markBrokenDown(_ nodeID: String, at now: Date = Date()) async throws -> GrammarProgress {
        try await mark(nodeID, .brokenDown, at: now)
    }

    public func markPracticed(_ nodeID: String, at now: Date = Date()) async throws -> GrammarProgress {
        try await mark(nodeID, .practiced, at: now)
    }

    /// Only nodes that left `untouched`.
    public func progress() async throws -> [GrammarProgress] {
        try await db.read { db in try Self.progress(in: db) }
    }

    static func progress(in db: Database) throws -> [GrammarProgress] {
        try GrammarProgress.fetchAll(db, sql: "SELECT * FROM grammar_progress ORDER BY nodeID")
    }

    /// Nodes at `state` or beyond, e.g. every node that has been lit at all.
    public func count(atLeast state: GrammarProgressState, in layer: GrammarLayer? = nil) async throws -> Int {
        try await db.read { db in
            guard let layer else {
                return try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM grammar_progress WHERE state >= ?", arguments: [state.rawValue]) ?? 0
            }
            let ids = GrammarMap.nodes(in: layer).map(\.id)
            let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
            return try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM grammar_progress WHERE state >= ? AND nodeID IN (\(placeholders))",
                arguments: StatementArguments([state.rawValue]) + StatementArguments(ids)) ?? 0
        }
    }

    private func mark(_ nodeID: String, _ state: GrammarProgressState, at now: Date) async throws -> GrammarProgress {
        try await db.write { db in try Self.apply(nodeID, state, at: now, in: db).record }
    }

    /// Moves the node forward to `state`; a later call with an earlier state leaves it where it is.
    /// Returns whether the stored state changed.
    static func apply(_ nodeID: String, _ state: GrammarProgressState, at now: Date, in db: Database) throws -> (record: GrammarProgress, changed: Bool) {
        guard GrammarMap.node(id: nodeID) != nil else { throw ReadleStoreError.unknownGrammarNode(nodeID) }
        let current = try GrammarProgress.fetchOne(db, sql: "SELECT * FROM grammar_progress WHERE nodeID = ?", arguments: [nodeID])
        if let current, current.state >= state { return (current, false) }
        try db.execute(
            sql: """
                INSERT INTO grammar_progress (nodeID, state, updatedAt) VALUES (?, ?, ?)
                ON CONFLICT(nodeID) DO UPDATE SET state = excluded.state, updatedAt = excluded.updatedAt
                """,
            arguments: [nodeID, state.rawValue, now])
        let stored = try justWritten(GrammarProgress.fetchOne(db, sql: "SELECT * FROM grammar_progress WHERE nodeID = ?", arguments: [nodeID]))
        return (stored, true)
    }
}

public struct VocabularyRepository: Sendable {
    let db: DatabaseQueue

    /// Records a quiz result. A result with the same date is only stored once.
    public func record(_ estimate: VocabularyEstimate) async throws -> VocabularyEstimate {
        try await db.write { db in try Self.insert(estimate, in: db).record }
    }

    /// Stores the result unless its date is already recorded.
    static func insert(_ estimate: VocabularyEstimate, in db: Database) throws -> (record: VocabularyEstimate, inserted: Bool) {
        if let existing = try VocabularyEstimate.fetchOne(
            db, sql: "SELECT * FROM vocabulary_estimates WHERE date = ?", arguments: [estimate.date]) {
            return (existing, false)
        }
        try db.execute(
            sql: "INSERT INTO vocabulary_estimates (date, estimate, lowerBound, upperBound, testedCount, knownCount) VALUES (?, ?, ?, ?, ?, ?)",
            arguments: [estimate.date, estimate.estimate, estimate.lowerBound, estimate.upperBound, estimate.testedCount, estimate.knownCount])
        let stored = try justWritten(VocabularyEstimate.fetchOne(db, sql: "SELECT * FROM vocabulary_estimates WHERE id = ?", arguments: [db.lastInsertedRowID]))
        return (stored, true)
    }

    /// Import rule: a result with a new date is added; an existing date is kept. Returns whether it was written.
    static func merge(_ incoming: VocabularyEstimate, in db: Database) throws -> Bool {
        try insert(incoming, in: db).inserted
    }

    public func latest() async throws -> VocabularyEstimate? {
        try await db.read { db in
            try VocabularyEstimate.fetchOne(db, sql: "SELECT * FROM vocabulary_estimates ORDER BY date DESC LIMIT 1")
        }
    }

    /// Oldest first, for the progress curve.
    public func all() async throws -> [VocabularyEstimate] {
        try await db.read { db in try Self.all(in: db) }
    }

    static func all(in db: Database) throws -> [VocabularyEstimate] {
        try VocabularyEstimate.fetchAll(db, sql: "SELECT * FROM vocabulary_estimates ORDER BY date, id")
    }
}

public struct StudyRepository: Sendable {
    let db: DatabaseQueue
    let calendar: Calendar

    /// Adds whole minutes to one activity on the day of `date`. Nothing is stored for zero or negative minutes.
    public func add(_ minutes: Int, to activity: StudyActivity, on date: Date = Date()) async throws {
        guard minutes > 0 else { return }
        let day = calendar.startOfDay(for: date)
        try await db.write { db in try Self.add(minutes, of: activity, on: day, at: date, in: db) }
    }

    static func add(_ minutes: Int, of activity: StudyActivity, on day: Date, at date: Date, in db: Database) throws {
        try db.execute(
            sql: """
                INSERT INTO study_log (day, activity, minutes, updatedAt) VALUES (?, ?, ?, ?)
                ON CONFLICT(day, activity) DO UPDATE SET minutes = minutes + excluded.minutes, updatedAt = excluded.updatedAt
                """,
            arguments: [day, activity.rawValue, minutes, date])
    }

    /// Minutes logged across all activities on the day of `date`.
    public func total(on date: Date) async throws -> Int {
        let day = calendar.startOfDay(for: date)
        return try await db.read { db in try Self.minutesByActivity(on: day, in: db).values.reduce(0, +) }
    }

    public func minutes(inWeekOf date: Date) async throws -> Int {
        let week = calendar.dateInterval(of: .weekOfYear, for: date)
        return try await db.read { db in
            guard let week else { return 0 }
            return try Int.fetchOne(db, sql: "SELECT COALESCE(SUM(minutes), 0) FROM study_log WHERE day >= ? AND day < ?", arguments: [week.start, week.end]) ?? 0
        }
    }

    /// Days of that week with at least one logged activity.
    public func daysStudied(inWeekOf date: Date) async throws -> Int {
        let week = calendar.dateInterval(of: .weekOfYear, for: date)
        return try await db.read { db in
            guard let week else { return 0 }
            return try Int.fetchOne(db, sql: "SELECT COUNT(DISTINCT day) FROM study_log WHERE day >= ? AND day < ?", arguments: [week.start, week.end]) ?? 0
        }
    }

    public func totalMinutes() async throws -> Int {
        try await db.read { db in
            try Int.fetchOne(db, sql: "SELECT COALESCE(SUM(minutes), 0) FROM study_log") ?? 0
        }
    }

    public func all() async throws -> [StudyLog] {
        try await db.read { db in try Self.all(in: db) }
    }

    static func all(in db: Database) throws -> [StudyLog] {
        try StudyLog.fetchAll(db, sql: "SELECT * FROM study_log ORDER BY day, activity")
    }

    /// Import rule: the larger minute count for a day and activity is kept. Returns whether the stored count grew.
    static func merge(_ incoming: StudyLog, in db: Database) throws -> Bool {
        let current = try Int.fetchOne(
            db, sql: "SELECT minutes FROM study_log WHERE day = ? AND activity = ?", arguments: [incoming.day, incoming.activity.rawValue])
        if let current, current >= incoming.minutes { return false }
        try db.execute(
            sql: """
                INSERT INTO study_log (day, activity, minutes, updatedAt) VALUES (?, ?, ?, ?)
                ON CONFLICT(day, activity) DO UPDATE SET minutes = excluded.minutes, updatedAt = excluded.updatedAt
                """,
            arguments: [incoming.day, incoming.activity.rawValue, incoming.minutes, incoming.updatedAt])
        return true
    }

    /// Minutes per activity on a day; activities without time are missing.
    static func minutesByActivity(on day: Date, in db: Database) throws -> [StudyActivity: Int] {
        let rows = try Row.fetchAll(db, sql: "SELECT activity, minutes FROM study_log WHERE day = ?", arguments: [day])
        var minutes: [StudyActivity: Int] = [:]
        for row in rows {
            if let activity = StudyActivity(rawValue: try row.decode(String.self, forColumn: "activity")) {
                minutes[activity] = try row.decode(Int.self, forColumn: "minutes")
            }
        }
        return minutes
    }
}
