import CryptoKit
import Foundation
import GRDB

public enum ReadleStoreError: Error, Equatable, Sendable, LocalizedError {
    case articleNotFound(Int64)
    case reviewCardNotFound(Int64)
    /// A row could not be read back in the transaction that wrote it.
    case storedRowUnreadable
    case unknownGrammarNode(String)
    case invalidBackup(String)

    public var errorDescription: String? {
        switch self {
        case .articleNotFound: "文章不存在"
        case .reviewCardNotFound: "复习卡片不存在"
        case .storedRowUnreadable: "刚写入的记录无法读取"
        case .unknownGrammarNode: "未知的语法知识点"
        case .invalidBackup(let reason): "备份文件无法导入：\(reason)"
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Reads back a row the surrounding transaction has just written.
func justWritten<T>(_ record: T?) throws -> T {
    guard let record else { throw ReadleStoreError.storedRowUnreadable }
    return record
}

/// Writes the nested values that are stored as JSON text columns. Dates are coded as milliseconds since
/// 1970 because that is how GRDB's default `databaseJSONDecoder` reads them back.
enum JSONText {
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return encoder
    }()

    static func encode<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}

/// The single local database: one SQLite file, versioned migrations, typed repositories.
public final class ReadleStore: Sendable {
    public static var defaultPath: String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Readle", isDirectory: true).appendingPathComponent("readle.db").path
    }

    public static let schemaVersion = "002_learning_preferences"

    /// Open for ad-hoc queries and observations.
    public let database: DatabaseQueue
    public let articles: ArticleRepository
    public let words: WordRepository
    public let reviews: ReviewRepository
    public let breakdowns: BreakdownRepository
    public let mnemonics: MnemonicRepository
    public let grammar: GrammarRepository
    public let study: StudyRepository
    public let vocabulary: VocabularyRepository
    public let feeds: FeedRepository
    public let settings: SettingsRepository
    let calendar: Calendar

    /// - parameter path: Database file. The default is `~/Library/Application Support/Readle/readle.db`.
    /// - parameter calendar: Defines days and weeks for daily limits and study totals.
    public init(path: String = ReadleStore.defaultPath, calendar: Calendar = .current) throws {
        let directory = (path as NSString).deletingLastPathComponent
        if !directory.isEmpty {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        }
        let database = try DatabaseQueue(path: path)
        try Self.makeMigrator().migrate(database)
        self.database = database
        self.calendar = calendar
        articles = ArticleRepository(db: database)
        words = WordRepository(db: database)
        reviews = ReviewRepository(db: database, calendar: calendar)
        breakdowns = BreakdownRepository(db: database)
        mnemonics = MnemonicRepository(db: database)
        grammar = GrammarRepository(db: database)
        study = StudyRepository(db: database, calendar: calendar)
        vocabulary = VocabularyRepository(db: database)
        feeds = FeedRepository(db: database)
        settings = SettingsRepository(db: database)
    }

    /// The day's tasks, minutes done, and reviews still available today.
    public func dailyPlan(at now: Date = Date()) async throws -> DailyPlan {
        let calendar = calendar
        return try await database.read { db in
            let settings = try SettingsRepository.load(in: db)
            let day = calendar.startOfDay(for: now)
            let done = try StudyRepository.minutesByActivity(on: day, in: db)
            let queue = try ReviewRepository.queue(newLimit: 0, dueLimit: settings.reviewsPerDay, at: now, calendar: calendar, in: db)
            return DailyPlan(day: day, option: settings.dailyMinutes, done: done, dueReviewCount: queue.dueCards.count)
        }
    }

    static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("001_initial") { db in
            try db.create(table: "articles") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("title", .text).notNull()
                t.column("subtitle", .text)
                t.column("author", .text)
                t.column("url", .text)
                t.column("source", .text).notNull()
                t.column("feedTitle", .text)
                t.column("publishedAt", .datetime)
                t.column("text", .text).notNull()
                t.column("rewrite", .text)
                t.column("difficulty", .text).notNull()
                t.column("contentHash", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("archivedAt", .datetime)
                t.column("readAt", .datetime)
                t.uniqueKey(["contentHash"])
            }
            try db.create(table: "word_records") { t in
                t.column("word", .text).primaryKey()
                t.column("state", .integer).notNull()
                t.column("lookupCount", .integer).notNull()
                t.column("firstSeenAt", .datetime)
                t.column("lastSeenAt", .datetime)
                t.column("stateChangedAt", .datetime)
                t.column("updatedAt", .datetime).notNull()
            }
            try db.create(table: "review_cards") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("kind", .text).notNull()
                t.column("key", .text).notNull()
                t.column("articleID", .integer).references("articles")
                t.column("sourceSentence", .text).notNull()
                t.column("contextSentence", .text).notNull()
                t.column("state", .text)
                t.column("nextReview", .datetime).notNull().indexed()
                t.column("lastGrade", .integer)
                t.column("firstStudiedAt", .datetime)
                t.column("lastStudiedAt", .datetime)
                t.column("createdAt", .datetime).notNull()
                t.uniqueKey(["kind", "key"])
            }
            try db.create(table: "sentence_breakdowns") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("sentence", .text).notNull()
                t.column("modelTag", .text).notNull()
                t.column("skeleton", .text).notNull()
                t.column("pattern", .text)
                t.column("patternExplanation", .text).notNull()
                t.column("modifiers", .text).notNull()
                t.column("tense", .text)
                t.column("voice", .text).notNull()
                t.column("tenseVoiceExplanation", .text).notNull()
                t.column("translation", .text).notNull()
                t.column("explanation", .text).notNull()
                t.column("tips", .text).notNull()
                t.column("feedback", .integer).notNull()
                t.column("createdAt", .datetime).notNull()
                t.uniqueKey(["sentence", "modelTag"])
            }
            try db.create(table: "mnemonics") { t in
                t.column("word", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("text", .text).notNull()
                t.column("source", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.primaryKey(["word", "kind"])
            }
            try db.create(table: "grammar_progress") { t in
                t.column("nodeID", .text).primaryKey()
                t.column("state", .integer).notNull()
                t.column("updatedAt", .datetime).notNull()
            }
            try db.create(table: "study_log") { t in
                t.column("day", .datetime).notNull()
                t.column("activity", .text).notNull()
                t.column("minutes", .integer).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.primaryKey(["day", "activity"])
            }
            try db.create(table: "vocabulary_estimates") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("date", .datetime).notNull()
                t.column("estimate", .integer).notNull()
                t.column("lowerBound", .integer).notNull()
                t.column("upperBound", .integer).notNull()
                t.column("testedCount", .integer).notNull()
                t.column("knownCount", .integer).notNull()
                t.uniqueKey(["date"])
            }
            try db.create(table: "feeds") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("url", .text).notNull()
                t.column("title", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("lastFetchedAt", .datetime)
                t.column("isEnabled", .boolean).notNull()
                t.uniqueKey(["url"])
            }
            try db.create(table: "feed_items") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("feedID", .integer).notNull().references("feeds")
                t.column("url", .text).notNull()
                t.column("title", .text).notNull()
                t.column("publishedAt", .datetime)
                t.column("fetchedAt", .datetime).notNull()
                t.uniqueKey(["url"])
            }
            try db.create(table: "settings") { t in
                t.column("id", .integer).primaryKey()
                t.column("dailyMinutes", .integer).notNull()
                t.column("newWordsPerDay", .integer).notNull()
                t.column("reviewsPerDay", .integer).notNull()
                t.column("targetRetention", .real).notNull()
                t.column("voiceLocale", .text).notNull()
                t.column("speechSpeed", .real).notNull()
                t.column("autoSpeakOnTap", .boolean).notNull()
                t.column("showTranslation", .boolean).notNull()
                t.column("widgetEnabled", .boolean).notNull()
                t.column("widgetLayout", .text).notNull()
            }
        }
        migrator.registerMigration("002_learning_preferences") { db in
            try db.alter(table: "settings") { t in
                t.add(column: "dailyArticleEnabled", .boolean).notNull().defaults(to: true)
                t.add(column: "autoGenerateMnemonics", .boolean).notNull().defaults(to: true)
                t.add(column: "autoRewriteNews", .boolean).notNull().defaults(to: true)
            }
        }
        return migrator
    }
}

extension Article: FetchableRecord {
    static let databaseTableName = "articles"
}

extension WordRecord: FetchableRecord {
    static let databaseTableName = "word_records"
}

extension ReviewCard: FetchableRecord {
    static let databaseTableName = "review_cards"
}

extension SentenceBreakdown: FetchableRecord {
    static let databaseTableName = "sentence_breakdowns"
}

extension Mnemonic: FetchableRecord {
    static let databaseTableName = "mnemonics"
}

extension GrammarProgress: FetchableRecord {
    static let databaseTableName = "grammar_progress"
}

extension StudyLog: FetchableRecord {
    static let databaseTableName = "study_log"
}

extension VocabularyEstimate: FetchableRecord {
    static let databaseTableName = "vocabulary_estimates"
}

extension Feed: FetchableRecord {
    static let databaseTableName = "feeds"
}

extension FeedHeadline: FetchableRecord {
    static let databaseTableName = "feed_items"
}

extension AppSettings: FetchableRecord {
    static let databaseTableName = "settings"
}
