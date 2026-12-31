import Foundation
import ReadleCore
import ReadleScheduler

/// How a review card asks its question.
public enum ReviewForm: String, Sendable, Codable {
    /// The source sentence with the word blanked.
    case context
    /// The word is spoken; the learner thinks of the meaning before seeing it.
    case listening
    /// The word is shown and the meaning recalled; used when the word is not in its sentence.
    case recall
}

/// One review question.
public struct ReviewItem: Sendable, Equatable, Identifiable {
    /// The review card's id.
    public let id: Int64
    public let kind: ReviewCardKind
    /// Headword, phrase, or the full source sentence for sentence review.
    public let key: String
    public let form: ReviewForm
    /// The blanked sentence for `.context`, the word for `.recall`, or empty for `.listening`.
    public let prompt: String
    /// The recalled word, phrase, or full sentence.
    public let answer: String
    /// Dictionary gloss, shown on reveal for word review.
    public let meaning: String?
    /// The full source sentence.
    public let sentence: String
    /// Its cached translation, when one exists.
    public let translation: String?
    public let isNew: Bool
}

public struct ReviewSummary: Sendable, Equatable {
    public let reviewed: Int
    public let again: Int
    /// Cards still due today after this session.
    public let remainingDue: Int
    /// Kinds included in the finished session, for accurate summary wording.
    public let itemKinds: Set<ReviewCardKind>
}

/// One sitting of review: due cards first, then new cards.
public struct ReviewSession: Sendable, Equatable {
    public let items: [ReviewItem]
    public internal(set) var index = 0
    public internal(set) var isRevealed = false
    public internal(set) var answered = 0
    public internal(set) var againCount = 0
    public internal(set) var summary: ReviewSummary?

    init(items: [ReviewItem]) {
        self.items = items
    }

    public var total: Int { items.count }

    public var isFinished: Bool { summary != nil }

    public var current: ReviewItem? {
        summary == nil && items.indices.contains(index) ? items[index] : nil
    }

    /// Records a grade and moves to the next card.
    mutating func advance(grade: ReviewGrade) {
        answered += 1
        if grade == .again {
            againCount += 1
        }
        isRevealed = false
        index += 1
    }

    mutating func finish(remainingDue: Int) {
        summary = ReviewSummary(
            reviewed: answered,
            again: againCount,
            remainingDue: remainingDue,
            itemKinds: Set(items.map(\.kind))
        )
    }
}
