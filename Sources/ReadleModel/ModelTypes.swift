import Foundation
import ReadleCore
import ReadleLLM
import ReadleSources
import ReadleSpeech

/// A sentence of the current article with one new word blanked, for listening dictation (PRD §15).
public struct DictationItem: Sendable, Equatable, Identifiable {
    /// The sentence's index in the prepared article.
    public let id: Int
    public let sentence: String
    /// The sentence with `____`.
    public let prompt: String
    /// The blanked word as written.
    public let answer: String
    public let headword: String
    /// The dictionary gloss of the headword.
    public let meaning: String?
}

public enum DictationVerdict: String, Sendable, Equatable {
    case correct, wrong
}

public struct DictationSession: Sendable, Equatable {
    public let item: DictationItem
    public internal(set) var typed: String
    public internal(set) var verdict: DictationVerdict?
    public internal(set) var done: Int
    public internal(set) var correct: Int
}

/// Read the sentence aloud and have it compared word by word (PRD §15).
public struct ShadowingSession: Sendable, Equatable {
    public let sentence: String
    public internal(set) var status: ShadowingStatus
}

public enum ShadowingStatus: Sendable, Equatable {
    case playing
    case ready
    /// `isStopping` is true after `stopShadowing()` until the result lands; `heard` is the transcript so far.
    case recording(isStopping: Bool, heard: String?)
    case compared(SpeechComparisonResult)
    /// Refused permission, no transcription service, or a recognition failure, in Chinese.
    case failed(String)
}

/// What the learner takes away from one article.
public struct ReadingSummary: Sendable, Equatable {
    public let articleID: Int64
    public let title: String
    /// Words queued for review from this article.
    public let newWords: [String]
    public let breakdownCount: Int
    /// Grammar nodes this article's breakdowns lit.
    public let grammarNodes: [GrammarNode]
}

/// The rewrite of one article while the learner decides, and while the model works.
public struct RewriteFlow: Sendable, Equatable {
    public let articleID: Int64
    public let title: String
    /// Words of the original that will leave this Mac.
    public let wordCount: Int
    public let targetLevel: ReaderLevel
    public let vocabularyCeiling: Int
    public internal(set) var phase: RewritePhase
}

public enum RewritePhase: Sendable, Equatable {
    case awaitingConfirmation
    /// The first attempt, or the one retry.
    case generating(attempt: Int)
    case done(ArticleRewrite)
    case failed(String)
}

/// An article right after it entered the library, with its difficulty and what to do about it.
public struct ImportAssessment: Sendable, Equatable, Identifiable {
    public let article: Article
    public let report: DifficultyReport
    public let isDuplicate: Bool
    public let guidance: String

    public var id: Int64 { article.id }
}

/// What one feed refresh brought.
public struct FeedRefreshResult: Sendable, Equatable {
    public let feeds: Int
    /// Headlines stored for the first time.
    public let newHeadlines: Int
    public let date: Date
}

extension DifficultyBand {
    /// What to do with an article at this band, from PRD §4.1 A.
    public var guidance: String {
        switch self {
        case .readable: "生词率不超过 5%，直接可以读。"
        case .challenging: "有点难（生词率 5–10%）。可以直接读，也可以让模型改写成更简单的版本。"
        case .tooHard: "生词率超过 10%。建议先改写，或者换一篇文章。"
        }
    }
}

extension ReaderLevel {
    /// The learning-path stage with the same number.
    public var stage: LearningStage {
        LearningPathCatalog.stages[rawValue - LearningStageID.skeleton.rawValue]
    }

    public var name: String { stage.name }
}

/// A due word for the desktop widget's knowledge card: think of the meaning first, the answer stays hidden.
public struct KnowledgeCard: Sendable, Equatable, Codable {
    public let cardID: Int64
    public let word: String
    public let meaning: String?
    /// The source sentence with `____`.
    public let prompt: String
    public let sentence: String
}

/// Everything the desktop widget shows while the main window is closed.
public struct WidgetSnapshot: Sendable, Equatable {
    public let date: Date
    public let minutesDone: Int
    public let minutesGoal: Int
    public let remainingMinutes: Int
    public let progress: Double
    public let tasks: [DailyTask]
    public let dueCount: Int
    public let stageName: String
    /// The article to continue.
    public let articleTitle: String?
    /// Today's due cards in review order; nil when there are none.
    public let cards: [KnowledgeCard]
    public let cardIndex: Int

    public var card: KnowledgeCard? {
        cards.indices.contains(cardIndex) ? cards[cardIndex] : nil
    }

    public var cardCount: Int { cards.count }
}

public struct WeeklyStatistics: Sendable, Equatable {
    public let weekStart: Date
    public let minutes: Int
    public let daysStudied: Int
    public let masteredWords: Int
    public let articlesRead: Int
    public let newsRead: Int
    public let grammarNodesLit: Int
    /// The nodes lit this week, in map order.
    public let grammarNodes: [GrammarNode]
    /// One sentence on what went well this week; never a shortfall.
    public let summary: String
}

public struct LearningPathProgress: Sendable, Equatable {
    public let stage: LearningStage
    public let level: ReaderLevel
    public let nextStage: LearningStage?
    public let masteredWords: Int
    /// The upper bound of the stage's known-word range.
    public let targetWords: Int
    public let progress: Double
}

/// The grammar map with each lit node's state.
public struct GrammarMapProgress: Sendable, Equatable {
    public let states: [String: GrammarProgressState]

    public static let empty = GrammarMapProgress(states: [:])

    public var litCount: Int {
        states.values.filter { $0 != .untouched }.count
    }

    public var ratio: Double {
        Double(litCount) / Double(GrammarMap.nodes.count)
    }

    public func state(of node: GrammarNode) -> GrammarProgressState {
        states[node.id] ?? .untouched
    }

    public func litCount(in layer: GrammarLayer) -> Int {
        GrammarMap.nodes(in: layer).filter { state(of: $0) != .untouched }.count
    }
}

/// A sentence from the learner's own reading that shows a grammar node.
public struct GrammarExample: Sendable, Equatable, Identifiable {
    public let sentence: String
    public let translation: String
    public let articleTitle: String?

    public var id: String { sentence }
}
