import Foundation

/// The four tasks of a study day.
public enum StudyActivity: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case review
    case reading
    case listening
    case breakdown

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .review: "单词复习"
        case .reading: "文章阅读"
        case .listening: "听读跟读"
        case .breakdown: "句子拆解"
        }
    }
}

/// Daily target: 15, 25 (default), or 40 minutes.
public enum DailyMinutesOption: Int, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case short = 15
    case standard = 25
    case long = 40

    public var id: Int { rawValue }

    /// 80% of the target counts as a finished day, so 20 minutes completes a 25-minute day.
    public var completeMinutes: Int { rawValue * 4 / 5 }

    public func targetMinutes(for activity: StudyActivity) -> Int {
        switch (self, activity) {
        case (.short, .review): 3
        case (.short, .reading): 6
        case (.short, .listening): 3
        case (.short, .breakdown): 3
        case (.standard, .review): 5
        case (.standard, .reading): 10
        case (.standard, .listening): 5
        case (.standard, .breakdown): 5
        case (.long, .review): 8
        case (.long, .reading): 16
        case (.long, .listening): 8
        case (.long, .breakdown): 8
        }
    }
}

/// Minutes logged for one activity on one day. The key is (day, activity); `day` is local midnight.
public struct StudyLog: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { "\(day.timeIntervalSince1970)|\(activity.rawValue)" }
    public var day: Date
    public var activity: StudyActivity
    public var minutes: Int
    public var updatedAt: Date
}

public struct DailyTask: Sendable, Equatable, Identifiable, Hashable {
    public var id: String { activity.rawValue }
    public var activity: StudyActivity
    public var targetMinutes: Int
    public var doneMinutes: Int

    public var isDone: Bool { doneMinutes >= targetMinutes }
}

/// One day's plan and how far it got, computed from settings, the study log, and the review queue.
public struct DailyPlan: Sendable, Equatable {
    /// Local midnight of the day.
    public var day: Date
    public var tasks: [DailyTask]
    public var doneMinutes: Int
    public var dueReviewCount: Int

    public var targetMinutes: Int { tasks.reduce(0) { $0 + $1.targetMinutes } }
    public var remainingMinutes: Int { max(0, targetMinutes - doneMinutes) }

    /// PRD §14.1: 20 to 40 minutes of a 25-minute day all count as done.
    public var isComplete: Bool { doneMinutes * 5 >= targetMinutes * 4 }

    init(day: Date, option: DailyMinutesOption, done: [StudyActivity: Int], dueReviewCount: Int) {
        self.day = day
        self.tasks = StudyActivity.allCases.map {
            DailyTask(activity: $0, targetMinutes: option.targetMinutes(for: $0), doneMinutes: done[$0] ?? 0)
        }
        self.doneMinutes = tasks.reduce(0) { $0 + $1.doneMinutes }
        self.dueReviewCount = dueReviewCount
    }
}

/// Result of the placement quiz: a vocabulary range, not a single number.
public struct VocabularyEstimate: Codable, Sendable, Equatable, Hashable, Identifiable {
    public internal(set) var id: Int64 = 0
    public var date: Date
    /// Midpoint of the range.
    public var estimate: Int
    public var lowerBound: Int
    public var upperBound: Int
    public var testedCount: Int
    public var knownCount: Int

    public init(date: Date, estimate: Int, lowerBound: Int, upperBound: Int, testedCount: Int, knownCount: Int) {
        self.date = date
        self.estimate = estimate
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.testedCount = testedCount
        self.knownCount = knownCount
    }
}
