import Foundation
import ReadleScheduler

public enum ReviewCardKind: String, Codable, Sendable, CaseIterable, Hashable {
    case word
    case phrase
    case sentence

    /// Word cards are active only while their word is `reviewing`.
    public var followsWordState: Bool { self == .word }
}

/// One queued item. Scheduling types come from ReadleScheduler; the scheduler itself is passed in per call.
public struct ReviewCard: Codable, Sendable, Equatable, Identifiable {
    public let id: Int64
    public var kind: ReviewCardKind
    /// Headword, phrase, or sentence.
    public var key: String
    public var articleID: Int64?
    /// The sentence in the source article the item was queued from.
    public var sourceSentence: String
    /// The sentence shown during review; starts as the source sentence.
    public var contextSentence: String
    /// nil until the card is graded the first time.
    public var state: SchedulingState?
    /// When the card comes back, per the scheduler's `nextReview`.
    public var nextReview: Date
    public var lastGrade: ReviewGrade?
    public var firstStudiedAt: Date?
    public var lastStudiedAt: Date?
    public var createdAt: Date

    /// Never graded, so it is served from the new-card quota.
    public var isNew: Bool { firstStudiedAt == nil }
}

/// One day's queue: cards that count against the new-word limit and cards that count against the review limit.
public struct ReviewQueue: Sendable, Equatable {
    public var newCards: [ReviewCard]
    public var dueCards: [ReviewCard]

    public var isEmpty: Bool { newCards.isEmpty && dueCards.isEmpty }
}
