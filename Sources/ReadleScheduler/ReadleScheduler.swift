import Foundation

/// The answer a learner gives when a saved word comes up for review.
public enum ReviewGrade: Int, Codable, Sendable, CaseIterable {
    case again = 1
    case hard = 2
    case good = 3
    case easy = 4
}

/// What the scheduler remembers about one saved word.
public struct SchedulingState: Codable, Sendable, Equatable {
    /// Days until predicted recall drops to 90%.
    public var stability: Double
    /// FSRS difficulty, always within 1...10.
    public var difficulty: Double
    public var due: Date
    public var lastReview: Date?
    public var reps: Int
    public var lapses: Int

    public init(stability: Double, difficulty: Double, due: Date, lastReview: Date?, reps: Int, lapses: Int) {
        self.stability = stability
        self.difficulty = difficulty
        self.due = due
        self.lastReview = lastReview
        self.reps = reps
        self.lapses = lapses
    }
}

public struct ScheduledReview: Sendable, Equatable {
    public var state: SchedulingState
    /// Days from the review to `nextReview`. A same-day learning step is a fraction of a day.
    public var scheduledDays: Double
    public var nextReview: Date

    public init(state: SchedulingState, scheduledDays: Double, nextReview: Date) {
        self.state = state
        self.scheduledDays = scheduledDays
        self.nextReview = nextReview
    }
}

public struct FSRSParameters: Codable, Sendable, Equatable {
    /// The 19 FSRS-5 weights published by open-spaced-repetition: fsrs-rs `DEFAULT_PARAMETERS`
    /// (v1.5 through v2.0) and ts-fsrs `FSRS5_DEFAULT_WEIGHTS`.
    public static let fsrs5DefaultWeights: [Double] = [
        0.40255, 1.18385, 3.173, 15.69105, 7.1949, 0.5345, 1.4604, 0.0046, 1.54575, 0.1192,
        1.01925, 1.9395, 0.11, 0.29605, 2.2698, 0.2315, 2.9898, 0.51655, 0.6621,
    ]

    public static let `default` = FSRSParameters()

    /// Predicted share of due words the learner still recalls.
    public var requestRetention: Double
    /// Longest interval the scheduler hands out, in days.
    public var maximumInterval: Double
    public var w: [Double]

    public init(requestRetention: Double = 0.9, maximumInterval: Double = 36500, w: [Double] = FSRSParameters.fsrs5DefaultWeights) {
        self.requestRetention = requestRetention
        self.maximumInterval = maximumInterval
        self.w = w
    }
}

public protocol ReviewScheduler: Sendable {
    func newState(now: Date) -> SchedulingState
    func schedule(_ state: SchedulingState?, grade: ReviewGrade, now: Date) -> ScheduledReview
    func retrievability(_ state: SchedulingState, at date: Date) -> Double
}

/// FSRS-5 with the short-term scheduler. A card reviewed within a day of its last review is a
/// learning step: `again` and `hard` keep it on a ten-minute step, `good` and `easy` graduate it.
/// `again` on a due card is a lapse that sends it to the same ten-minute step.
public struct FSRSScheduler: ReviewScheduler {
    private static let decay = -0.5
    /// 0.9 ^ (1 / decay) - 1
    private static let factor = 19.0 / 81.0
    private static let minimumStability = 0.01
    private static let maximumStability = 36500.0
    private static let secondsPerDay: TimeInterval = 86_400
    private static let sameDayStepDays = 10.0 / 1_440.0
    /// Per-weight limits from fsrs-rs `CLAMPS`.
    private static let weightBounds: [(lower: Double, upper: Double)] = [
        (minimumStability, 100), (minimumStability, 100), (minimumStability, 100), (minimumStability, 100),
        (1, 10), (0.001, 4), (0.001, 4), (0.001, 0.75), (0, 4.5), (0, 0.8), (0.001, 3.5), (0.001, 5),
        (0.001, 0.25), (0.001, 0.9), (0, 4), (0, 1), (1, 6), (0, 2), (0, 2),
    ]

    private enum Phase {
        case new, learning, review
    }

    private let weights: [Double]
    private let requestRetention: Double
    private let maximumInterval: Double

    public init(parameters: FSRSParameters = .default) {
        precondition(parameters.w.count == FSRSParameters.fsrs5DefaultWeights.count, "FSRS-5 needs 19 weights")
        precondition(parameters.w.allSatisfy(\.isFinite), "FSRS weights must be finite")
        precondition(parameters.requestRetention > 0 && parameters.requestRetention <= 1, "Request retention must be in (0, 1]")
        precondition(parameters.maximumInterval >= 1, "Maximum interval must be at least one day")
        self.weights = zip(parameters.w, Self.weightBounds).map { min(max($0, $1.lower), $1.upper) }
        self.requestRetention = parameters.requestRetention
        self.maximumInterval = parameters.maximumInterval
    }

    public func newState(now: Date) -> SchedulingState {
        SchedulingState(stability: 0, difficulty: 0, due: now, lastReview: nil, reps: 0, lapses: 0)
    }

    public func schedule(_ state: SchedulingState?, grade: ReviewGrade, now: Date) -> ScheduledReview {
        let previous = state ?? newState(now: now)
        let elapsedDays = previous.lastReview.map { max(0, now.timeIntervalSince($0) / Self.secondsPerDay) } ?? 0
        var stability: Double
        var difficulty: Double
        var lapse = false
        var sameDayStep = false

        switch phase(of: previous, elapsedDays: elapsedDays) {
        case .new:
            stability = weights[grade.rawValue - 1]
            difficulty = clampDifficulty(initialDifficulty(grade))
            sameDayStep = grade == .again || grade == .hard
        case .learning:
            stability = previous.stability * exp(weights[17] * (Double(grade.rawValue) - 3 + weights[18]))
            difficulty = nextDifficulty(previous.difficulty, grade: grade)
            sameDayStep = grade == .again || grade == .hard
        case .review:
            let recall = forgettingCurve(elapsedDays: elapsedDays, stability: previous.stability)
            if grade == .again {
                stability = stabilityAfterFailure(previous.stability, difficulty: previous.difficulty, recall: recall)
                lapse = true
                sameDayStep = true
            } else {
                stability = stabilityAfterSuccess(previous.stability, difficulty: previous.difficulty, recall: recall, grade: grade)
            }
            difficulty = nextDifficulty(previous.difficulty, grade: grade)
        }
        stability = min(max(stability, Self.minimumStability), Self.maximumStability)

        var next = previous
        next.stability = stability
        next.difficulty = difficulty
        next.lastReview = now
        next.reps += 1
        if lapse {
            next.lapses += 1
        }
        let scheduledDays = sameDayStep
            ? Self.sameDayStepDays
            : min(max(interval(forStability: stability), 1), maximumInterval)
        next.due = now.addingTimeInterval(scheduledDays * Self.secondsPerDay)
        return ScheduledReview(state: next, scheduledDays: scheduledDays, nextReview: next.due)
    }

    public func retrievability(_ state: SchedulingState, at date: Date) -> Double {
        guard state.stability > 0 else { return 0 }
        let elapsedDays = max(0, date.timeIntervalSince(state.lastReview ?? date) / Self.secondsPerDay)
        return forgettingCurve(elapsedDays: elapsedDays, stability: state.stability)
    }

    private func phase(of state: SchedulingState, elapsedDays: Double) -> Phase {
        if state.stability <= 0 {
            return .new
        }
        return elapsedDays < 1 ? .learning : .review
    }

    private func forgettingCurve(elapsedDays: Double, stability: Double) -> Double {
        pow(1 + Self.factor * elapsedDays / stability, Self.decay)
    }

    private func interval(forStability stability: Double) -> Double {
        stability / Self.factor * (pow(requestRetention, 1 / Self.decay) - 1)
    }

    private func clampDifficulty(_ value: Double) -> Double {
        min(max(value, 1), 10)
    }

    private func initialDifficulty(_ grade: ReviewGrade) -> Double {
        weights[4] - exp(Double(grade.rawValue - 1) * weights[5]) + 1
    }

    private func nextDifficulty(_ difficulty: Double, grade: ReviewGrade) -> Double {
        let delta = -weights[6] * Double(grade.rawValue - 3)
        let damped = difficulty + delta * (10 - difficulty) / 9
        return clampDifficulty(weights[7] * initialDifficulty(.easy) + (1 - weights[7]) * damped)
    }

    private func stabilityAfterSuccess(_ stability: Double, difficulty: Double, recall: Double, grade: ReviewGrade) -> Double {
        let hardPenalty = grade == .hard ? weights[15] : 1
        let easyBonus = grade == .easy ? weights[16] : 1
        let growth = exp(weights[8]) * (11 - difficulty) * pow(stability, -weights[9])
            * (exp((1 - recall) * weights[10]) - 1) * hardPenalty * easyBonus
        return stability * (1 + growth)
    }

    /// A lapse never leaves stability above `s / e^(w17·w18)`.
    private func stabilityAfterFailure(_ stability: Double, difficulty: Double, recall: Double) -> Double {
        let forgotten = weights[11] * pow(difficulty, -weights[12]) * (pow(stability + 1, weights[13]) - 1)
            * exp((1 - recall) * weights[14])
        return min(forgotten, stability / exp(weights[17] * weights[18]))
    }
}
