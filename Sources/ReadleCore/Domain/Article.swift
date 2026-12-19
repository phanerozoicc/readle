import Foundation

/// How an article entered the library.
public enum ArticleSourceKind: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    /// Graded material chosen for the learning path.
    case path
    /// An item from one of the user's feeds.
    case news
    /// Text the user pasted, dropped, or linked.
    case imported

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .path: "主线材料"
        case .news: "新闻补充"
        case .imported: "我的导入"
        }
    }
}

/// The five stages of the learning path by number. A rewrite targets one of them.
/// `ReadleSources.LearningStageID` uses the same numbers and carries the stage details.
public enum ReaderLevel: Int, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case skeleton = 1
    case dailyLife
    case story
    case independent
    case authentic

    public var id: Int { rawValue }
}

/// The three reading bands from PRD §4.1 A, decided by the unknown-word rate.
public enum DifficultyBand: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    /// Up to 5% unknown: read as is.
    case readable
    /// 5–10%: "a bit hard"; a rewrite is optional.
    case challenging
    /// Above 10%: rewrite first or pick another article.
    case tooHard

    public static let challengingThreshold = 0.05
    public static let tooHardThreshold = 0.10

    public var id: String { rawValue }

    public init(unknownRate: Double) {
        if unknownRate > Self.tooHardThreshold {
            self = .tooHard
        } else if unknownRate > Self.challengingThreshold {
            self = .challenging
        } else {
            self = .readable
        }
    }

    public var name: String {
        switch self {
        case .readable: "直接可读"
        case .challenging: "有点难"
        case .tooHard: "建议先改写"
        }
    }
}

/// Everything the difficulty assessment shows right after an import.
public struct DifficultyReport: Codable, Sendable, Equatable, Hashable {
    /// Reading speed of a beginner who stops to look words up.
    public static let wordsPerMinute: Double = 60

    public var wordCount: Int
    public var uniqueWordCount: Int
    /// Unknown words counted per occurrence.
    public var unknownWordCount: Int
    public var unknownRate: Double
    public var band: DifficultyBand
    public var estimatedMinutes: Int

    public init(
        wordCount: Int,
        uniqueWordCount: Int,
        unknownWordCount: Int,
        wordsPerMinute: Double = DifficultyReport.wordsPerMinute
    ) {
        self.wordCount = wordCount
        self.uniqueWordCount = uniqueWordCount
        self.unknownWordCount = unknownWordCount
        let rate = wordCount > 0 ? Double(unknownWordCount) / Double(wordCount) : 0
        self.unknownRate = rate
        self.band = DifficultyBand(unknownRate: rate)
        self.estimatedMinutes = wordCount > 0
            ? max(1, Int(ceil(Double(wordCount) / wordsPerMinute)))
            : 0
    }
}

/// An easier version of an article that keeps its facts.
public struct ArticleRewrite: Codable, Sendable, Equatable, Hashable {
    public var text: String
    public var targetLevel: ReaderLevel
    public var modelTag: String
    /// Real words the rewrite kept on purpose so they can be pre-marked for learning.
    public var keptWords: [String]
    /// Difficulty measured on the rewritten text.
    public var difficulty: DifficultyReport

    public init(text: String, targetLevel: ReaderLevel, modelTag: String, keptWords: [String], difficulty: DifficultyReport) {
        self.text = text
        self.targetLevel = targetLevel
        self.modelTag = modelTag
        self.keptWords = keptWords
        self.difficulty = difficulty
    }
}

public struct Article: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: Int64
    public var title: String
    public var subtitle: String?
    public var author: String?
    public var url: URL?
    public var source: ArticleSourceKind
    public var feedTitle: String?
    public var publishedAt: Date?
    public var text: String
    public var rewrite: ArticleRewrite?
    public var difficulty: DifficultyReport
    /// SHA-256 of the whitespace-normalized, lowercased text; identical texts share it.
    public var contentHash: String
    public var createdAt: Date
    public var archivedAt: Date?
    public var readAt: Date?

    public var isArchived: Bool { archivedAt != nil }

    /// What the caller hands to the store; the store assigns identity and dates.
    public struct Draft: Sendable, Equatable, Hashable {
        public var title: String
        public var text: String
        public var source: ArticleSourceKind
        public var difficulty: DifficultyReport
        public var subtitle: String?
        public var author: String?
        public var url: URL?
        public var feedTitle: String?
        public var publishedAt: Date?

        public init(
            title: String,
            text: String,
            source: ArticleSourceKind,
            difficulty: DifficultyReport,
            subtitle: String? = nil,
            author: String? = nil,
            url: URL? = nil,
            feedTitle: String? = nil,
            publishedAt: Date? = nil
        ) {
            self.title = title
            self.text = text
            self.source = source
            self.difficulty = difficulty
            self.subtitle = subtitle
            self.author = author
            self.url = url
            self.feedTitle = feedTitle
            self.publishedAt = publishedAt
        }
    }
}

public enum ArticleInsertResult: Sendable, Equatable {
    case inserted(Article)
    case alreadyExists(Article)

    public var article: Article {
        switch self {
        case .inserted(let article), .alreadyExists(let article): article
        }
    }

    public var isInserted: Bool {
        if case .inserted = self { true } else { false }
    }
}
