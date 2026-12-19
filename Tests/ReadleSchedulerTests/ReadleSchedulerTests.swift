import Foundation
import Testing
import ReadleScheduler

private let day: TimeInterval = 86_400
private let start = Date(timeIntervalSince1970: 1_700_000_000)

/// A word answered with `grade` every time it came due, `count` times in total.
private func learned(_ scheduler: FSRSScheduler, count: Int, grade: ReviewGrade = .good) -> ScheduledReview {
    var review = scheduler.schedule(nil, grade: grade, now: start)
    for _ in 1..<count {
        review = scheduler.schedule(review.state, grade: grade, now: review.nextReview)
    }
    return review
}

private func minutes(_ count: Double) -> TimeInterval {
    count * 60
}

@Suite
struct FSRSSchedulerTests {
    @Test
    func goodIntervalsGrowMonotonically() {
        let scheduler = FSRSScheduler()
        var review = scheduler.schedule(nil, grade: .good, now: start)
        var intervals = [review.scheduledDays]

        for _ in 0..<9 {
            #expect(review.state.due == review.nextReview)
            #expect(abs(review.nextReview.timeIntervalSince(review.state.lastReview!) / day - review.scheduledDays) < 1e-9)
            review = scheduler.schedule(review.state, grade: .good, now: review.nextReview)
            intervals.append(review.scheduledDays)
        }

        for (earlier, later) in zip(intervals, intervals.dropFirst()) {
            #expect(later > earlier)
        }
        #expect(intervals.first! >= 1)
        #expect(intervals.last! > intervals.first! * 100)
    }

    @Test
    func againOnMatureCardBringsItBackToday() {
        let scheduler = FSRSScheduler()
        let mature = learned(scheduler, count: 6)
        let now = mature.nextReview

        let lapsed = scheduler.schedule(mature.state, grade: .again, now: now)
        #expect(lapsed.state.due == lapsed.nextReview)
        #expect(lapsed.nextReview > now)
        #expect(lapsed.nextReview <= now.addingTimeInterval(day))
        #expect(lapsed.scheduledDays * day <= minutes(10))
        #expect(lapsed.state.lapses == mature.state.lapses + 1)
        #expect(lapsed.state.reps == mature.state.reps + 1)

        let repeated = scheduler.schedule(lapsed.state, grade: .again, now: lapsed.nextReview)
        #expect(repeated.state.lapses == lapsed.state.lapses)
        #expect(repeated.nextReview <= now.addingTimeInterval(day))

        let relearned = scheduler.schedule(repeated.state, grade: .good, now: repeated.nextReview)
        #expect(relearned.scheduledDays >= 1)
        #expect(relearned.scheduledDays < mature.scheduledDays)
    }

    @Test
    func easySchedulesLongerThanGoodOnTheSameState() {
        let scheduler = FSRSScheduler()
        let state = learned(scheduler, count: 5).state
        let now = state.due

        let hard = scheduler.schedule(state, grade: .hard, now: now).scheduledDays
        let good = scheduler.schedule(state, grade: .good, now: now).scheduledDays
        let easy = scheduler.schedule(state, grade: .easy, now: now).scheduledDays
        #expect(hard < good)
        #expect(good < easy)

        let newGood = scheduler.schedule(nil, grade: .good, now: start).scheduledDays
        let newEasy = scheduler.schedule(nil, grade: .easy, now: start).scheduledDays
        #expect(newEasy > newGood)

        let lapsed = scheduler.schedule(state, grade: .again, now: now)
        let relearnGood = scheduler.schedule(lapsed.state, grade: .good, now: lapsed.nextReview).scheduledDays
        let relearnEasy = scheduler.schedule(lapsed.state, grade: .easy, now: lapsed.nextReview).scheduledDays
        #expect(relearnEasy > relearnGood)
    }

    @Test
    func retrievabilityAtDueMatchesRequestedRetention() {
        let scheduler = FSRSScheduler()
        var review = scheduler.schedule(nil, grade: .good, now: start)

        for grade in [ReviewGrade.good, .hard, .easy, .good, .good, .easy] {
            let state = review.state
            let lastReview = state.lastReview!
            let span = state.due.timeIntervalSince(lastReview)
            #expect(abs(scheduler.retrievability(state, at: state.due) - 0.9) < 1e-9)
            #expect(scheduler.retrievability(state, at: lastReview) == 1)
            let halfway = scheduler.retrievability(state, at: lastReview.addingTimeInterval(span / 2))
            #expect(0.9 < halfway)
            #expect(halfway < 1)
            #expect(scheduler.retrievability(state, at: lastReview.addingTimeInterval(span * 2)) < 0.9)
            review = scheduler.schedule(state, grade: grade, now: state.due)
        }

        #expect(scheduler.retrievability(scheduler.newState(now: start), at: start) == 0)

        let strict = FSRSScheduler(parameters: FSRSParameters(requestRetention: 0.95))
        let strictReview = strict.schedule(nil, grade: .good, now: start)
        #expect(abs(strict.retrievability(strictReview.state, at: strictReview.nextReview) - 0.95) < 1e-9)
        #expect(strictReview.scheduledDays < scheduler.schedule(nil, grade: .good, now: start).scheduledDays)
    }

    @Test
    func maximumIntervalIsRespected() {
        let scheduler = FSRSScheduler(parameters: FSRSParameters(maximumInterval: 30))
        var review = scheduler.schedule(nil, grade: .easy, now: start)
        var intervals = [review.scheduledDays]

        for _ in 0..<14 {
            #expect(review.nextReview <= review.state.lastReview!.addingTimeInterval(30 * day))
            review = scheduler.schedule(review.state, grade: .easy, now: review.nextReview)
            intervals.append(review.scheduledDays)
        }

        #expect(intervals.allSatisfy { $0 <= 30 })
        #expect(intervals.contains { $0 == 30 })
    }

    @Test
    func schedulingIsDeterministic() {
        let parameters = FSRSParameters(requestRetention: 0.85, maximumInterval: 365, w: FSRSParameters.fsrs5DefaultWeights)
        let first = FSRSScheduler(parameters: parameters)
        let second = FSRSScheduler(parameters: parameters)
        let mature = learned(first, count: 4).state
        let states = [
            first.newState(now: start),
            learned(first, count: 1).state,
            mature,
            first.schedule(mature, grade: .again, now: mature.due).state,
        ]

        for state in states {
            #expect(first.schedule(state, grade: .good, now: start) == second.schedule(state, grade: .good, now: start))
            #expect(first.retrievability(state, at: start) == second.retrievability(state, at: start))
            for grade in ReviewGrade.allCases {
                let once = first.schedule(state, grade: grade, now: start)
                #expect(once == first.schedule(state, grade: grade, now: start))
                #expect(once == second.schedule(state, grade: grade, now: start))
            }
        }
    }

    @Test
    func newWordIsDueImmediatelyAndItsFirstRatingShapesIt() {
        let scheduler = FSRSScheduler()
        let fresh = scheduler.newState(now: start)
        #expect(fresh.due == start)
        #expect(fresh.reps == 0)
        #expect(fresh.lastReview == nil)
        #expect(scheduler.schedule(nil, grade: .good, now: start) == scheduler.schedule(fresh, grade: .good, now: start))

        for grade in [ReviewGrade.again, .hard] {
            let step = scheduler.schedule(fresh, grade: grade, now: start)
            #expect(step.state.reps == 1)
            #expect(step.state.lapses == 0)
            #expect(step.nextReview > start)
            #expect(step.nextReview <= start.addingTimeInterval(day))

            let graduated = scheduler.schedule(step.state, grade: .good, now: step.nextReview)
            #expect(graduated.state.reps == 2)
            #expect(graduated.state.lapses == 0)
            #expect(graduated.scheduledDays >= 1)
        }

        #expect(scheduler.schedule(fresh, grade: .good, now: start).scheduledDays >= 1)
    }

    @Test
    func difficultyStaysWithinOneToTen() {
        let scheduler = FSRSScheduler()
        var easy = scheduler.schedule(nil, grade: .easy, now: start)
        for _ in 0..<25 {
            easy = scheduler.schedule(easy.state, grade: .easy, now: easy.nextReview)
            #expect(easy.state.difficulty >= 1)
        }

        var lapsed = learned(scheduler, count: 3)
        for _ in 0..<25 {
            lapsed = scheduler.schedule(lapsed.state, grade: .again, now: lapsed.state.lastReview!.addingTimeInterval(day))
            #expect(lapsed.state.difficulty <= 10)
        }
        #expect(lapsed.state.lapses == 25)
    }

    @Test
    func earlyAndLateReviewsArePricedByTheForgettingCurve() {
        let scheduler = FSRSScheduler()
        let mature = learned(scheduler, count: 4)
        let state = mature.state

        let onTime = scheduler.schedule(state, grade: .good, now: state.due).scheduledDays
        let early = scheduler.schedule(state, grade: .good, now: state.lastReview!.addingTimeInterval(1.5 * day)).scheduledDays
        let late = scheduler.schedule(state, grade: .good, now: state.due.addingTimeInterval(10 * day)).scheduledDays
        #expect(early < onTime)
        #expect(onTime < late)
    }

    @Test
    func stateAndParametersSurviveJSONRoundTrip() throws {
        let state = learned(FSRSScheduler(), count: 3).state
        let decodedState = try JSONDecoder().decode(SchedulingState.self, from: JSONEncoder().encode(state))
        #expect(decodedState == state)

        let parameters = FSRSParameters(requestRetention: 0.88, maximumInterval: 400, w: FSRSParameters.fsrs5DefaultWeights)
        let decodedParameters = try JSONDecoder().decode(FSRSParameters.self, from: JSONEncoder().encode(parameters))
        #expect(decodedParameters == parameters)
    }
}
