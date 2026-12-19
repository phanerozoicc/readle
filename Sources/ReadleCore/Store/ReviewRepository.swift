import Foundation
import GRDB
import ReadleScheduler

public struct ReviewRepository: Sendable {
    /// A card scheduled at least this many days out, with a passing grade, masters its word.
    public static let masteredIntervalDays = 21.0

    /// Word cards only count while their word is `reviewing`; phrase and sentence cards always do.
    private static let active = """
        (kind <> 'word' OR EXISTS (SELECT 1 FROM word_records w WHERE w.word = review_cards."key" AND w.state = \(WordState.reviewing.rawValue)))
        """

    let db: DatabaseQueue
    let calendar: Calendar

    /// Queues a word, phrase, or sentence for review. An existing card keeps its schedule but becomes due now.
    /// A word card puts its word into `reviewing`.
    public func addCard(
        kind: ReviewCardKind,
        key: String,
        sentence: String,
        articleID: Int64?,
        at now: Date = Date()
    ) async throws -> ReviewCard {
        try await db.write { db in
            try Self.addCard(kind: kind, key: key, sentence: sentence, articleID: articleID, at: now, in: db)
        }
    }

    /// New cards up to `newLimit` per day and due cards up to `dueLimit` per day, counting what was already
    /// studied today. A card is due when it comes back before the end of the day, so a ten-minute learning
    /// step returns in the same session. What does not fit is not carried over as debt; it waits for the next day.
    public func queue(newLimit: Int, dueLimit: Int, at now: Date = Date()) async throws -> ReviewQueue {
        try await db.read { db in try Self.queue(newLimit: newLimit, dueLimit: dueLimit, at: now, calendar: calendar, in: db) }
    }

    public func newCards(limit: Int, at now: Date = Date()) async throws -> [ReviewCard] {
        try await queue(newLimit: limit, dueLimit: 0, at: now).newCards
    }

    public func dueCards(limit: Int, at now: Date = Date()) async throws -> [ReviewCard] {
        try await queue(newLimit: 0, dueLimit: limit, at: now).dueCards
    }

    /// Hands the card's state (nil for a new card) to the scheduler and stores the result. A word card
    /// scheduled 21 or more days out with a passing grade moves its word to `mastered`.
    public func grade(
        _ grade: ReviewGrade,
        card id: Int64,
        using scheduler: any ReviewScheduler,
        at now: Date = Date()
    ) async throws -> ReviewCard {
        try await db.write { db in try Self.grade(grade, card: id, using: scheduler, at: now, in: db) }
    }

    public func card(id: Int64) async throws -> ReviewCard? {
        try await db.read { db in
            try ReviewCard.fetchOne(db, sql: "SELECT * FROM review_cards WHERE id = ?", arguments: [id])
        }
    }

    /// Swaps the sentence shown during review, e.g. for a fresh LLM-written one.
    public func setContext(_ sentence: String, for cardID: Int64) async throws -> ReviewCard {
        try await db.write { db in
            try db.execute(sql: "UPDATE review_cards SET contextSentence = ? WHERE id = ?", arguments: [sentence, cardID])
            return try Self.fetch(cardID, in: db)
        }
    }

    public func all() async throws -> [ReviewCard] {
        try await db.read { db in try Self.all(in: db) }
    }

    static func all(in db: Database) throws -> [ReviewCard] {
        try ReviewCard.fetchAll(db, sql: "SELECT * FROM review_cards ORDER BY createdAt, id")
    }

    /// Import rule: the copy studied last wins. Articles are not part of a backup, so the link to the source
    /// article is dropped and only the sentence is kept. Returns whether the incoming card was written.
    static func merge(_ incoming: ReviewCard, in db: Database) throws -> Bool {
        let key = incoming.kind == .word ? incoming.key.trimmed.lowercased() : incoming.key.trimmed
        let current = try ReviewCard.fetchOne(
            db, sql: "SELECT * FROM review_cards WHERE kind = ? AND \"key\" = ?", arguments: [incoming.kind.rawValue, key])
        if let current, activity(current) >= activity(incoming) { return false }
        let values: [any DatabaseValueConvertible?] = [
            incoming.kind.rawValue, key, nil, incoming.sourceSentence, incoming.contextSentence,
            try incoming.state.map { try JSONText.encode($0) }, incoming.nextReview, incoming.lastGrade?.rawValue,
            incoming.firstStudiedAt, incoming.lastStudiedAt, incoming.createdAt,
        ]
        if let id = current?.id {
            try db.execute(
                sql: """
                    UPDATE review_cards SET kind = ?, "key" = ?, articleID = ?, sourceSentence = ?, contextSentence = ?, state = ?,
                        nextReview = ?, lastGrade = ?, firstStudiedAt = ?, lastStudiedAt = ?, createdAt = ? WHERE id = ?
                    """,
                arguments: StatementArguments(values) + StatementArguments([id]))
        } else {
            try db.execute(
                sql: """
                    INSERT INTO review_cards (kind, "key", articleID, sourceSentence, contextSentence, state, nextReview, lastGrade, firstStudiedAt, lastStudiedAt, createdAt)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: StatementArguments(values))
        }
        return true
    }

    private static func activity(_ card: ReviewCard) -> Date {
        card.lastStudiedAt ?? card.createdAt
    }

    static func addCard(
        kind: ReviewCardKind,
        key rawKey: String,
        sentence: String,
        articleID: Int64?,
        at now: Date,
        in db: Database
    ) throws -> ReviewCard {
        let key = kind == .word ? rawKey.trimmed.lowercased() : rawKey.trimmed
        if kind.followsWordState {
            _ = try WordRepository.apply(.markedForReview, to: key, at: now, in: db)
        }
        if let id = try Int64.fetchOne(db, sql: "SELECT id FROM review_cards WHERE kind = ? AND \"key\" = ?", arguments: [kind.rawValue, key]) {
            try db.execute(
                sql: "UPDATE review_cards SET articleID = ?, sourceSentence = ?, contextSentence = ?, nextReview = ? WHERE id = ?",
                arguments: [articleID, sentence, sentence, now, id])
            return try fetch(id, in: db)
        }
        try db.execute(
            sql: """
                INSERT INTO review_cards (kind, "key", articleID, sourceSentence, contextSentence, state, nextReview, lastGrade, firstStudiedAt, lastStudiedAt, createdAt)
                VALUES (?, ?, ?, ?, ?, NULL, ?, NULL, NULL, NULL, ?)
                """,
            arguments: [kind.rawValue, key, articleID, sentence, sentence, now, now])
        return try fetch(db.lastInsertedRowID, in: db)
    }

    static func queue(newLimit: Int, dueLimit: Int, at now: Date, calendar: Calendar, in db: Database) throws -> ReviewQueue {
        let today = calendar.startOfDay(for: now)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let studiedToday = try Int.fetchOne(
            db, sql: "SELECT COUNT(*) FROM review_cards WHERE firstStudiedAt >= ?", arguments: [today])
        let reviewedToday = try Int.fetchOne(
            db, sql: "SELECT COUNT(*) FROM review_cards WHERE lastStudiedAt >= ? AND firstStudiedAt < ?", arguments: [today, today])
        let newRemaining = max(0, newLimit - (studiedToday ?? 0))
        let dueRemaining = max(0, dueLimit - (reviewedToday ?? 0))
        let newCards = newRemaining == 0 ? [] : try ReviewCard.fetchAll(
            db,
            sql: "SELECT * FROM review_cards WHERE firstStudiedAt IS NULL AND \(active) ORDER BY createdAt, id LIMIT ?",
            arguments: [newRemaining])
        let dueCards = dueRemaining == 0 ? [] : try ReviewCard.fetchAll(
            db,
            sql: "SELECT * FROM review_cards WHERE firstStudiedAt IS NOT NULL AND nextReview < ? AND \(active) ORDER BY nextReview, id LIMIT ?",
            arguments: [endOfToday, dueRemaining])
        return ReviewQueue(newCards: newCards, dueCards: dueCards)
    }

    static func grade(
        _ grade: ReviewGrade,
        card id: Int64,
        using scheduler: any ReviewScheduler,
        at now: Date,
        in db: Database
    ) throws -> ReviewCard {
        var card = try fetch(id, in: db)
        let scheduled = scheduler.schedule(card.state, grade: grade, now: now)
        card.state = scheduled.state
        card.nextReview = scheduled.nextReview
        card.lastGrade = grade
        if card.firstStudiedAt == nil { card.firstStudiedAt = now }
        card.lastStudiedAt = now
        try db.execute(
            sql: "UPDATE review_cards SET state = ?, nextReview = ?, lastGrade = ?, firstStudiedAt = ?, lastStudiedAt = ? WHERE id = ?",
            arguments: [
                try card.state.map { try JSONText.encode($0) }, card.nextReview, grade.rawValue, card.firstStudiedAt, now, id,
            ])
        if card.kind.followsWordState, grade != .again, scheduled.scheduledDays >= masteredIntervalDays {
            _ = try WordRepository.apply(.markedMastered, to: card.key, at: now, in: db)
        }
        return try fetch(id, in: db)
    }

    static func fetch(_ id: Int64, in db: Database) throws -> ReviewCard {
        guard let card = try ReviewCard.fetchOne(db, sql: "SELECT * FROM review_cards WHERE id = ?", arguments: [id]) else {
            throw ReadleStoreError.reviewCardNotFound(id)
        }
        return card
    }
}
