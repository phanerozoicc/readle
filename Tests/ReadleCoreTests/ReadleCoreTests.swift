import Foundation
import GRDB
import ReadleCore
import ReadleScheduler
import Testing

private let utc = TimeZone(secondsFromGMT: 0)!
private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.firstWeekday = 2
    calendar.timeZone = utc
    return calendar
}

private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 10, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private func days(_ count: Double) -> TimeInterval { count * 86_400 }

private func makeStore() throws -> (store: ReadleStore, path: String) {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("ReadleCoreTests-\(UUID().uuidString)", isDirectory: true)
    let path = directory.appendingPathComponent("readle.db").path
    return (try ReadleStore(path: path, calendar: calendar), path)
}

/// Whole-day intervals per grade, so only the store's own date logic is under test.
private struct StubScheduler: ReviewScheduler {
    func newState(now: Date) -> SchedulingState {
        SchedulingState(stability: 0, difficulty: 0, due: now, lastReview: nil, reps: 0, lapses: 0)
    }

    func schedule(_ state: SchedulingState?, grade: ReviewGrade, now: Date) -> ScheduledReview {
        let interval: Double = switch grade {
        case .again: 1
        case .hard: 3
        case .good: 7
        case .easy: 30
        }
        let next = now.addingTimeInterval(days(interval))
        let scheduled = SchedulingState(
            stability: interval, difficulty: 5, due: next, lastReview: now, reps: (state?.reps ?? 0) + 1, lapses: 0)
        return ScheduledReview(state: scheduled, scheduledDays: interval, nextReview: next)
    }

    func retrievability(_ state: SchedulingState, at date: Date) -> Double { 1 }
}

private let easyText = DifficultyReport(wordCount: 4, uniqueWordCount: 4, unknownWordCount: 0)
private let sentence = "The battery is thin."

private func breakdown(
    sentence: String,
    translation: String,
    modelTag: String = "magpie/gpt",
    skeleton: [SkeletonChunk]? = [SkeletonChunk(label: "什么东西", term: .subject, text: "The battery", gloss: "电池")]
) -> SentenceBreakdown {
    SentenceBreakdown(
        sentence: sentence,
        skeleton: skeleton ?? [],
        pattern: .svp,
        patternExplanation: "is 把 battery 和 thin 连起来。",
        modifiers: [Modifier(kind: .attributiveClause, text: "that works", modifies: "battery", gloss: "能用的")],
        tense: .simplePresent,
        voice: .active,
        tenseVoiceExplanation: "说的是一般情况，主动。",
        translation: translation,
        explanation: "讲电池是什么样的。",
        tips: ["先找 is。"],
        modelTag: modelTag)
}

@Suite struct StoreTests {
    @Test func schemaMigratesFromEmpty() async throws {
        let made = try makeStore()
        let store = made.store
        let tables = try await store.database.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name")
        }
        #expect(Set(tables).isSuperset(of: [
            "articles", "word_records", "review_cards", "sentence_breakdowns", "mnemonics", "grammar_progress",
            "study_log", "vocabulary_estimates", "feeds", "feed_items", "settings",
        ]))
        let migrations = try await store.database.read { db in
            try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations")
        }
        #expect(migrations == ["001_initial", ReadleStore.schemaVersion])

        var settings = AppSettings.default
        settings.newWordsPerDay = 7
        try await store.settings.save(settings)

        let reopened = try ReadleStore(path: made.path, calendar: calendar)
        let reloaded = try await reopened.settings.load()
        #expect(reloaded == settings)
    }
}

@Suite struct ArticleTests {
    @Test func duplicateTextIsRejected() async throws {
        let store = try makeStore().store
        let first = try await store.articles.insert(
            Article.Draft(
                title: "A Battery You Can Eat", text: "The noodle is thin.", source: .imported, difficulty: easyText,
                subtitle: "一种可吞服的微型电池", author: "Reuters", url: URL(string: "https://example.com/battery")!,
                publishedAt: day(2026, 12, 14)),
            at: day(2026, 12, 15))
        let second = try await store.articles.insert(
            Article.Draft(title: "Pasted again", text: "  the   NOODLE\nis thin. ", source: .imported, difficulty: easyText),
            at: day(2026, 12, 16))

        #expect(first.isInserted)
        #expect(second.isInserted == false)
        #expect(second.article == first.article)
        let articles = try await store.articles.list()
        #expect(articles.map(\.title) == ["A Battery You Can Eat"])
    }

    @Test func listBySourceAndDateThenArchive() async throws {
        let store = try makeStore().store
        let now = day(2026, 12, 15)
        func insert(_ title: String, _ source: ArticleSourceKind, published: Date? = nil) async throws -> Article {
            try await store.articles.insert(
                Article.Draft(title: title, text: "Text of \(title).", source: source, difficulty: easyText, publishedAt: published),
                at: now
            ).article
        }
        let path = try await insert("Path", .path)
        let news1 = try await insert("News 1", .news, published: day(2026, 12, 14))
        _ = try await insert("News 2", .news, published: day(2026, 12, 16))

        let titles = try await store.articles.list().map(\.title)
        #expect(titles == ["News 2", "Path", "News 1"])
        let newsTitles = try await store.articles.list(source: .news).map(\.title)
        #expect(newsTitles == ["News 2", "News 1"])
        let limited = try await store.articles.list(limit: 2).map(\.title)
        #expect(limited == ["News 2", "Path"])

        let archived = try await store.articles.archive(news1.id, at: now)
        #expect(archived.isArchived)
        let activeTitles = try await store.articles.list().map(\.title)
        #expect(activeTitles == ["News 2", "Path"])
        let allCount = try await store.articles.list(includingArchived: true).count
        #expect(allCount == 3)

        let read = try await store.articles.markRead(path.id, at: now)
        #expect(read.readAt == now)
        let unread = try await store.articles.article(id: news1.id)
        #expect(unread?.readAt == nil)

        let rewrite = ArticleRewrite(
            text: "The noodle is very thin.", targetLevel: .dailyLife, modelTag: "magpie/gpt", keptWords: ["noodle"], difficulty: easyText)
        let rewritten = try await store.articles.saveRewrite(rewrite, for: path.id)
        #expect(rewritten.rewrite == rewrite)
        let fetched = try await store.articles.article(id: path.id)
        #expect(fetched?.rewrite == rewrite)
    }
}

@Suite struct WordTests {
    @Test func lookupsAndButtonsMoveTheState() async throws {
        let store = try makeStore().store
        let start = day(2026, 12, 15)
        let unseen = try await store.words.record(for: "go")
        #expect(unseen == nil)

        let first = try await store.words.recordLookup("  Go ", at: start)
        #expect(first.word == "go")
        #expect(first.state == .learning)
        #expect(first.lookupCount == 1)
        let second = try await store.words.recordLookup("GO", at: start.addingTimeInterval(60))
        #expect(second.state == .learning)
        #expect(second.lookupCount == 2)

        let mastered = try await store.words.markMastered("go", at: start.addingTimeInterval(120))
        #expect(mastered.state == .mastered)
        #expect(mastered.stateChangedAt == start.addingTimeInterval(120))
        let ignored = try await store.words.markIgnored("the", at: start)
        #expect(ignored.state == .ignored)
        let stillIgnored = try await store.words.markMastered("the", at: start)
        #expect(stillIgnored.state == .ignored)

        let states = try await store.words.states(of: ["go", "the", "Battery", "go"])
        #expect(states == ["go": .mastered, "the": .ignored])
        let counts = try await store.words.counts()
        #expect(counts == [.unseen: 0, .learning: 0, .reviewing: 0, .mastered: 1, .ignored: 1])
    }
}

@Suite struct ReviewTests {
    @Test func gradingMovesDueDate() async throws {
        let store = try makeStore().store
        let start = day(2026, 12, 15)
        let card = try await store.reviews.addCard(kind: .word, key: " Battery ", sentence: sentence, articleID: nil, at: start)
        #expect(card.isNew)
        #expect(card.state == nil)
        #expect(card.key == "battery")
        let word = try await store.words.record(for: "battery")
        #expect(word?.state == .reviewing)

        let graded = try await store.reviews.grade(.good, card: card.id, using: StubScheduler(), at: start.addingTimeInterval(600))
        #expect(graded.nextReview == start.addingTimeInterval(600 + days(7)))
        #expect(graded.nextReview > card.nextReview)
        #expect(graded.state?.reps == 1)
        #expect(graded.lastGrade == .good)
        #expect(graded.isNew == false)
        let stored = try await store.reviews.card(id: card.id)
        #expect(stored == graded)

        let again = try await store.reviews.grade(.again, card: card.id, using: StubScheduler(), at: start.addingTimeInterval(days(7)))
        #expect(again.state?.reps == 2)
        #expect(again.state?.stability == 1)
        #expect(again.nextReview == start.addingTimeInterval(days(8)))
        #expect(again.firstStudiedAt == start.addingTimeInterval(600))
        #expect(again.lastStudiedAt == start.addingTimeInterval(days(7)))

        let withContext = try await store.reviews.setContext("Swallow the battery like food.", for: card.id)
        #expect(withContext.contextSentence == "Swallow the battery like food.")
        #expect(withContext.sourceSentence == sentence)
    }

    @Test func newCardsRespectDailyLimit() async throws {
        let store = try makeStore().store
        let first = day(2026, 12, 15), second = day(2026, 12, 16)
        for word in ["battery", "noodle", "swallow"] {
            _ = try await store.reviews.addCard(kind: .word, key: word, sentence: sentence, articleID: nil, at: first)
        }

        let today = try await store.reviews.newCards(limit: 2, at: first.addingTimeInterval(60))
        #expect(today.map(\.key) == ["battery", "noodle"])
        for card in today {
            _ = try await store.reviews.grade(.good, card: card.id, using: StubScheduler(), at: first)
        }
        let exhausted = try await store.reviews.newCards(limit: 2, at: first.addingTimeInterval(120))
        #expect(exhausted.isEmpty)

        let tomorrow = try await store.reviews.newCards(limit: 2, at: second)
        #expect(tomorrow.map(\.key) == ["swallow"])
        let queue = try await store.reviews.queue(newLimit: 5, dueLimit: 0, at: second)
        #expect(queue.newCards.map(\.key) == ["swallow"])
    }

    @Test func dueCardsRespectDailyLimit() async throws {
        let store = try makeStore().store
        let scheduler = StubScheduler()
        let first = day(2026, 12, 15), second = day(2026, 12, 16, 9), third = day(2026, 12, 17, 8)
        var ids: [Int64] = []
        for word in ["battery", "noodle", "swallow"] {
            let card = try await store.reviews.addCard(kind: .word, key: word, sentence: sentence, articleID: nil, at: first)
            ids.append(card.id)
            _ = try await store.reviews.grade(.again, card: card.id, using: scheduler, at: first)
        }

        let today = try await store.reviews.dueCards(limit: 2, at: second)
        #expect(today.map(\.id) == [ids[0], ids[1]])
        for id in today.map(\.id) {
            _ = try await store.reviews.grade(.again, card: id, using: scheduler, at: second)
        }
        let exhausted = try await store.reviews.dueCards(limit: 2, at: second.addingTimeInterval(600))
        #expect(exhausted.isEmpty)
        let oneMore = try await store.reviews.dueCards(limit: 3, at: second.addingTimeInterval(600))
        #expect(oneMore.map(\.id) == [ids[2]])

        let nextDay = try await store.reviews.dueCards(limit: 2, at: third)
        #expect(nextDay.map(\.id) == [ids[2], ids[0]])
    }

    @Test func masteredWordIsNotDue() async throws {
        let store = try makeStore().store
        let scheduler = StubScheduler()
        let first = day(2026, 12, 15), later = day(2026, 12, 16, 9)
        func queue(_ word: String, _ grade: ReviewGrade) async throws -> ReviewCard {
            let card = try await store.reviews.addCard(kind: .word, key: word, sentence: sentence, articleID: nil, at: first)
            return try await store.reviews.grade(grade, card: card.id, using: scheduler, at: first)
        }
        let battery = try await queue("battery", .again)
        _ = try await queue("noodle", .easy)
        let thin = try await queue("thin", .good)
        _ = try await store.reviews.addCard(kind: .word, key: "device", sentence: sentence, articleID: nil, at: first)
        _ = try await store.words.markMastered("device", at: first)

        let mastered = try await store.words.record(for: "noodle")
        #expect(mastered?.state == .mastered)
        let kept = try await store.words.record(for: "thin")
        #expect(kept?.state == .reviewing)
        let counts = try await store.words.counts()
        #expect(counts == [.unseen: 0, .learning: 0, .reviewing: 2, .mastered: 2, .ignored: 0])
        let masteredThisWeek = try await store.words.masteredCount(since: first)
        #expect(masteredThisWeek == 2)

        _ = try await store.words.markMastered("battery", at: first)
        let none = try await store.reviews.dueCards(limit: 50, at: later)
        #expect(none.isEmpty)
        let noNew = try await store.reviews.newCards(limit: 50, at: later)
        #expect(noNew.isEmpty)

        let requeued = try await store.reviews.addCard(
            kind: .word, key: "battery", sentence: "The battery powers a device.", articleID: nil, at: later)
        #expect(requeued.id == battery.id)
        #expect(requeued.contextSentence == "The battery powers a device.")
        #expect(requeued.state?.reps == 1)
        let back = try await store.reviews.dueCards(limit: 50, at: later)
        #expect(back.map(\.id) == [battery.id])

        let weeksLater = try await store.reviews.dueCards(limit: 50, at: first.addingTimeInterval(days(40)))
        #expect(weeksLater.map(\.id) == [battery.id, thin.id])
    }

    @Test func learningStepReturnsSameDay() async throws {
        let store = try makeStore().store
        let scheduler = FSRSScheduler()
        let start = day(2026, 12, 15, 10)
        let swallow = try await store.reviews.addCard(kind: .word, key: "swallow", sentence: sentence, articleID: nil, at: start)
        let again = try await store.reviews.grade(.again, card: swallow.id, using: scheduler, at: start)
        #expect(abs(again.nextReview.timeIntervalSince(start) - 600) < 0.001)
        #expect(again.state?.reps == 1)

        let sameDay = try await store.reviews.dueCards(limit: 50, at: start.addingTimeInterval(300))
        #expect(sameDay.map(\.id) == [swallow.id])

        let thin = try await store.reviews.addCard(kind: .word, key: "thin", sentence: sentence, articleID: nil, at: start)
        let graduated = try await store.reviews.grade(.good, card: thin.id, using: scheduler, at: start)
        #expect(graduated.nextReview > day(2026, 12, 15, 23, 59))
        let evening = try await store.reviews.dueCards(limit: 50, at: day(2026, 12, 15, 23, 30))
        #expect(evening.map(\.id) == [swallow.id])

        let nextDay = try await store.reviews.dueCards(limit: 50, at: day(2026, 12, 16, 12))
        #expect(nextDay.map(\.id) == [swallow.id])
    }

    @Test func phraseAndSentenceCardsIgnoreWordStates() async throws {
        let store = try makeStore().store
        let scheduler = StubScheduler()
        let start = day(2026, 12, 15)
        let phrase = try await store.reviews.addCard(
            kind: .phrase, key: "break down", sentence: "The noodle breaks down.", articleID: nil, at: start)
        let line = try await store.reviews.addCard(kind: .sentence, key: " \(sentence) ", sentence: sentence, articleID: nil, at: start)
        #expect(line.key == sentence)
        let states = try await store.words.states(of: ["break", "down", "noodle"])
        #expect(states.isEmpty)

        for card in [phrase, line] {
            _ = try await store.reviews.grade(.good, card: card.id, using: scheduler, at: start)
        }
        let due = try await store.reviews.dueCards(limit: 50, at: start.addingTimeInterval(days(7)))
        #expect(Set(due.map(\.id)) == Set([phrase.id, line.id]))
        let words = try await store.words.counts()
        #expect(words[.reviewing] == 0)
    }
}

@Suite struct BreakdownTests {
    @Test func cacheHitsWithoutASecondInsertAndFeedbackSticks() async throws {
        let store = try makeStore().store
        let start = day(2026, 12, 15)
        let saved = try await store.breakdowns.save(breakdown(sentence: sentence, translation: "电池很细。"), at: start)
        let hit = try await store.breakdowns.cached(sentence: "  \(sentence) ", modelTag: "magpie/gpt")
        #expect(hit == saved)
        #expect(saved.createdAt == start)
        #expect(saved.showsSkeleton)

        let regenerated = try await store.breakdowns.save(
            breakdown(sentence: sentence, translation: "这块电池很薄。"), at: start.addingTimeInterval(days(1)))
        #expect(regenerated.id == saved.id)
        let rows = try await store.database.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sentence_breakdowns")
        }
        #expect(rows == 1)
        let updated = try await store.breakdowns.cached(sentence: sentence, modelTag: "magpie/gpt")
        #expect(updated?.translation == "这块电池很薄。")

        let otherModel = try await store.breakdowns.cached(sentence: sentence, modelTag: "linux/qwen")
        #expect(otherModel?.id == saved.id)

        try await store.breakdowns.setFeedback(.wrong, for: saved.id)
        let wrong = try await store.breakdowns.cached(sentence: sentence, modelTag: "magpie/gpt")
        #expect(wrong?.feedback == .wrong)

        let lit = try await store.grammar.progress()
        #expect(lit.map(\.nodeID).sorted() == ["clause.attributive", "skeleton.svp", "tense.simplePresent"])
        #expect(lit.allSatisfy { $0.state == .brokenDown })

        try await store.breakdowns.delete(id: saved.id)
        let gone = try await store.breakdowns.cached(sentence: sentence, modelTag: "magpie/gpt")
        #expect(gone == nil)
    }

    @Test func translationOnlyBreakdownLightsNothing() async throws {
        let store = try makeStore().store
        let saved = try await store.breakdowns.save(
            breakdown(sentence: "Hello!", translation: "你好！", modelTag: "x", skeleton: nil), at: day(2026, 12, 15))
        #expect(saved.showsSkeleton == false)
        let progress = try await store.grammar.progress()
        #expect(progress.isEmpty)
    }

    @Test func userMnemonicWinsPermanently() async throws {
        let store = try makeStore().store
        let start = day(2026, 12, 15)
        let generated = try await store.mnemonics.save(
            Mnemonic(word: "Battery", kind: .tip, text: "想象电池像一根面条。", source: .model("magpie/gpt")), at: start)
        #expect(generated.isUserOverride == false)
        #expect(generated.word == "battery")
        let mine = try await store.mnemonics.save(
            Mnemonic(word: "battery", kind: .tip, text: "我自己的记法。", source: .user), at: start.addingTimeInterval(days(1)))
        #expect(mine.isUserOverride)
        #expect(mine.createdAt == start)

        let late = start.addingTimeInterval(days(2))
        let kept = try await store.mnemonics.save(
            Mnemonic(word: "battery", kind: .tip, text: "另一条生成的。", source: .model("linux/qwen")), at: late)
        #expect(kept.text == "我自己的记法。")
        let fetched = try await store.mnemonics.mnemonic(for: "battery", kind: .tip)
        #expect(fetched == kept)

        _ = try await store.mnemonics.save(
            Mnemonic(word: "battery", kind: .etymology, text: "来自拉丁语 battuo。", source: .web("https://etymonline.com/battery")),
            at: late)
        let both = try await store.mnemonics.mnemonics(for: "battery")
        #expect(both.map(\.kind) == [.etymology, .tip])
        #expect(both[0].source == .web("https://etymonline.com/battery"))
    }

    @Test func grammarProgressOnlyMovesForward() async throws {
        let store = try makeStore().store
        let start = day(2026, 12, 15)
        let seen = try await store.grammar.markSeen("skeleton.svo", at: start)
        #expect(seen.state == .seen)
        let broken = try await store.grammar.markBrokenDown("skeleton.svo", at: start.addingTimeInterval(days(1)))
        #expect(broken.state == .brokenDown)
        let practiced = try await store.grammar.markPracticed("skeleton.svo", at: start.addingTimeInterval(days(2)))
        #expect(practiced.state == .practiced)
        let unchanged = try await store.grammar.markSeen("skeleton.svo", at: start.addingTimeInterval(days(3)))
        #expect(unchanged == practiced)

        _ = try await store.grammar.markSeen("tense.simplePast", at: start)
        let lit = try await store.grammar.count(atLeast: .seen)
        #expect(lit == 2)
        let skeletonLit = try await store.grammar.count(atLeast: .seen, in: .skeleton)
        #expect(skeletonLit == 1)

        await #expect(throws: ReadleStoreError.unknownGrammarNode("skeleton.nope")) {
            try await store.grammar.markSeen("skeleton.nope")
        }
    }
}

@Suite struct StudyTests {
    @Test func minutesAggregatePerDayAndWeek() async throws {
        let store = try makeStore().store
        let tuesday = day(2026, 12, 15), thursday = day(2026, 12, 17), lastThursday = day(2026, 12, 10)
        try await store.study.add(10, to: .reading, on: tuesday)
        try await store.study.add(5, to: .review, on: tuesday.addingTimeInterval(3600))
        try await store.study.add(20, to: .reading, on: thursday)
        try await store.study.add(15, to: .listening, on: lastThursday)
        try await store.study.add(0, to: .reading, on: thursday)

        let tuesdayTotal = try await store.study.total(on: day(2026, 12, 15, 23, 59))
        #expect(tuesdayTotal == 15)
        let empty = try await store.study.total(on: day(2026, 12, 16))
        #expect(empty == 0)
        let week = try await store.study.minutes(inWeekOf: thursday)
        #expect(week == 35)
        let lastWeek = try await store.study.minutes(inWeekOf: lastThursday)
        #expect(lastWeek == 15)
        let studiedDays = try await store.study.daysStudied(inWeekOf: thursday)
        #expect(studiedDays == 2)
        let total = try await store.study.totalMinutes()
        #expect(total == 50)
    }

    @Test func dailyPlanTracksTargetsAndReviews() async throws {
        let store = try makeStore().store
        let morning = day(2026, 12, 15, 9)
        let empty = try await store.dailyPlan(at: morning)
        #expect(empty.day == day(2026, 12, 15, 0))
        #expect(empty.tasks.map(\.activity) == StudyActivity.allCases)
        #expect(empty.tasks.map(\.targetMinutes) == [5, 10, 5, 5])
        #expect(empty.targetMinutes == 25)
        #expect(empty.remainingMinutes == 25)
        #expect(empty.isComplete == false)

        try await store.study.add(12, to: .reading, on: morning)
        try await store.study.add(8, to: .review, on: morning)
        let done = try await store.dailyPlan(at: morning.addingTimeInterval(3600))
        #expect(done.doneMinutes == 20)
        #expect(done.tasks.map(\.doneMinutes) == [8, 12, 0, 0])
        #expect(done.tasks.map(\.isDone) == [true, true, false, false])
        #expect(done.remainingMinutes == 5)
        #expect(done.isComplete)

        try await store.study.add(3, to: .review, on: day(2026, 12, 16, 8))
        let nextMorning = try await store.dailyPlan(at: day(2026, 12, 16, 9))
        #expect(nextMorning.doneMinutes == 3)
        #expect(nextMorning.isComplete == false)

        var settings = AppSettings.default
        settings.dailyMinutes = .short
        settings.reviewsPerDay = 1
        try await store.settings.save(settings)
        let short = try await store.dailyPlan(at: morning)
        #expect(short.tasks.map(\.targetMinutes) == [3, 6, 3, 3])
        #expect(short.targetMinutes == 15)

        let first = try await store.reviews.addCard(kind: .phrase, key: "break down", sentence: sentence, articleID: nil, at: morning)
        _ = try await store.reviews.grade(.again, card: first.id, using: StubScheduler(), at: morning)
        let second = try await store.reviews.addCard(kind: .phrase, key: "give up", sentence: sentence, articleID: nil, at: morning)
        _ = try await store.reviews.grade(.again, card: second.id, using: StubScheduler(), at: morning)
        let nextDay = try await store.dailyPlan(at: day(2026, 12, 16, 9))
        #expect(nextDay.dueReviewCount == 1)
    }
}

@Suite struct SettingsAndFeedsTests {
    @Test func settingsRoundTripThroughTheDatabase() async throws {
        let made = try makeStore()
        let defaults = try await made.store.settings.load()
        #expect(defaults == AppSettings.default)
        #expect(defaults.newWordsPerDay == 10)
        #expect(defaults.reviewsPerDay == 50)
        #expect(defaults.targetRetention == 0.9)
        #expect(defaults.dailyMinutes == .standard)
        #expect(defaults.voiceLocale == .british)
        #expect(defaults.showTranslation)
        #expect(defaults.dailyArticleEnabled)
        #expect(defaults.autoGenerateMnemonics)
        #expect(defaults.autoRewriteNews)

        var changed = AppSettings(
            dailyMinutes: .long, newWordsPerDay: 5, reviewsPerDay: 100, targetRetention: 0.85, voiceLocale: .american,
            speechSpeed: .fast, autoSpeakOnTap: false, showTranslation: true,
            dailyArticleEnabled: false, autoGenerateMnemonics: false, autoRewriteNews: false,
            widgetEnabled: true, widgetLayout: .knowledge)
        try await made.store.settings.save(changed)
        let reopened = try ReadleStore(path: made.path, calendar: calendar)
        let loaded = try await reopened.settings.load()
        #expect(loaded == changed)

        changed.widgetLayout = .tasks
        try await reopened.settings.save(changed)
        let again = try await reopened.settings.load()
        #expect(again == changed)
    }

    @Test func feedsStoreHeadlinesOnce() async throws {
        let store = try makeStore().store
        let start = day(2026, 12, 15)
        let feed = try await store.feeds.add(url: URL(string: "https://example.com/rss.xml")!, title: "Example", at: start)
        let duplicate = try await store.feeds.add(url: URL(string: "https://example.com/rss.xml")!, title: "Other", at: start)
        #expect(duplicate == feed)
        #expect(feed.isEnabled)
        #expect(feed.lastFetchedAt == nil)

        let older = FeedHeadline(feedID: feed.id, url: URL(string: "https://example.com/a")!, title: "A", publishedAt: day(2026, 12, 14))
        let newer = FeedHeadline(feedID: feed.id, url: URL(string: "https://example.com/b")!, title: "B", publishedAt: nil)
        let inserted = try await store.feeds.saveItems([older, newer], at: start)
        #expect(inserted == 2)
        let repeated = try await store.feeds.saveItems([older], at: start.addingTimeInterval(days(1)))
        #expect(repeated == 0)

        let items = try await store.feeds.items(limit: 10)
        #expect(items.map(\.title) == ["B", "A"])
        #expect(items.allSatisfy { $0.feedID == feed.id && $0.fetchedAt == start })
        let fetched = try await store.feeds.all()
        #expect(fetched.first?.lastFetchedAt == start.addingTimeInterval(days(1)))

        try await store.feeds.setEnabled(false, for: feed.id)
        let disabled = try await store.feeds.all()
        #expect(disabled.first?.isEnabled == false)
        try await store.feeds.delete(id: feed.id)
        let afterDelete = try await store.feeds.all()
        #expect(afterDelete.isEmpty)
        let noItems = try await store.feeds.items(limit: 10)
        #expect(noItems.isEmpty)
    }
}

@Suite struct BackupTests {
    private func seed(_ store: ReadleStore) async throws {
        let start = day(2026, 12, 15)
        _ = try await store.words.recordLookup("go", at: start)
        _ = try await store.words.markMastered("the", at: start)
        let article = try await store.articles.insert(
            Article.Draft(title: "Battery", text: sentence, source: .path, difficulty: easyText), at: start).article
        let card = try await store.reviews.addCard(kind: .word, key: "battery", sentence: sentence, articleID: article.id, at: start)
        #expect(card.articleID == article.id)
        _ = try await store.reviews.grade(.good, card: card.id, using: StubScheduler(), at: start)
        _ = try await store.mnemonics.save(
            Mnemonic(word: "battery", kind: .tip, text: "生成的一条。", source: .model("magpie/gpt")), at: start)
        _ = try await store.mnemonics.save(Mnemonic(word: "go", kind: .tip, text: "我写的。", source: .user), at: start)
        _ = try await store.grammar.markSeen("skeleton.svo", at: start)
        _ = try await store.grammar.markPracticed("tense.simplePast", at: start)
        try await store.study.add(25, to: .reading, on: start)
        _ = try await store.vocabulary.record(
            VocabularyEstimate(date: start, estimate: 600, lowerBound: 500, upperBound: 700, testedCount: 40, knownCount: 24))
    }

    @Test func exportThenImportRoundTripsWordsAndMnemonics() async throws {
        let source = try makeStore().store
        try await seed(source)
        let json = try await source.exportJSON()
        let text = try #require(String(data: json, encoding: .utf8))
        #expect(text.contains("\"word\" : \"battery\""))
        #expect(text.contains("\"source\" : \"model:magpie/gpt\""))
        #expect(text.contains("\"source\" : \"user\""))
        #expect(text.contains("\"due\" : \"20"))

        let target = try makeStore().store
        let summary = try await target.importJSON(json)
        #expect(summary == ImportSummary(
            words: 3, mnemonics: 2, reviewCards: 1, grammarNodes: 2, studyDays: 1, vocabularyEstimates: 1))

        let original = try await source.makeBackup()
        let restored = try await target.makeBackup()
        #expect(restored.words == original.words)
        #expect(restored.mnemonics == original.mnemonics)
        #expect(restored.reviewCards.count == 1)
        #expect(restored.reviewCards[0].articleID == nil)
        #expect(restored.reviewCards[0].sourceSentence == original.reviewCards[0].sourceSentence)
        #expect(restored.reviewCards[0].state == original.reviewCards[0].state)
        #expect(restored.grammarProgress == original.grammarProgress)
        #expect(restored.studyLog == original.studyLog)
        #expect(restored.vocabularyEstimates == original.vocabularyEstimates)

        let userText = try await target.mnemonics.mnemonic(for: "go", kind: .tip)
        #expect(userText?.isUserOverride == true)
        let states = try await target.words.counts()
        #expect(states == [.unseen: 0, .learning: 1, .reviewing: 1, .mastered: 1, .ignored: 0])

        let again = try await target.importJSON(json)
        #expect(again == ImportSummary())
    }

    @Test func importKeepsNewerLocalRecordsAndUserOverrides() async throws {
        let source = try makeStore().store
        try await seed(source)
        let json = try await source.exportJSON()

        let target = try makeStore().store
        let later = day(2026, 12, 20)
        _ = try await target.words.markIgnored("go", at: later)
        _ = try await target.mnemonics.save(
            Mnemonic(word: "battery", kind: .tip, text: "本地自己写的。", source: .user), at: later)
        let summary = try await target.importJSON(json)
        #expect(summary.words == 2)
        #expect(summary.mnemonics == 1)

        let go = try await target.words.record(for: "go")
        #expect(go?.state == .ignored)
        let tip = try await target.mnemonics.mnemonic(for: "battery", kind: .tip)
        #expect(tip?.text == "本地自己写的。")

        await #expect(throws: ReadleStoreError.self) {
            try await target.importJSON(Data("not json".utf8))
        }
    }
}

@Suite struct DomainTests {
    @Test func difficultyBandsFollowThePRDThresholds() {
        #expect(DifficultyBand(unknownRate: 0.05) == .readable)
        #expect(DifficultyBand(unknownRate: 0.051) == .challenging)
        #expect(DifficultyBand(unknownRate: 0.10) == .challenging)
        #expect(DifficultyBand(unknownRate: 0.101) == .tooHard)

        let report = DifficultyReport(wordCount: 121, uniqueWordCount: 60, unknownWordCount: 12)
        #expect(report.unknownRate == Double(12) / 121)
        #expect(report.band == .challenging)
        #expect(report.estimatedMinutes == 3)
        let empty = DifficultyReport(wordCount: 0, uniqueWordCount: 0, unknownWordCount: 0)
        #expect(empty.estimatedMinutes == 0)
        #expect(empty.band == .readable)
    }

    @Test func grammarMapHasThreeToSixNodesPerLayer() {
        let ids = GrammarMap.nodes.map(\.id)
        #expect(ids.count == 29)
        #expect(Set(ids).count == ids.count)
        for layer in GrammarLayer.allCases {
            #expect((3...6).contains(GrammarMap.nodes(in: layer).count))
        }
        #expect(GrammarMap.node(id: "skeleton.svo")?.name == "主谓宾")
        #expect(GrammarMap.node(id: "skeleton.nope") == nil)
    }

    @Test func breakdownLightsOnlyMappedNodes() {
        let passive = SentenceBreakdown(
            sentence: "It was made.", skeleton: [], pattern: nil, patternExplanation: "", modifiers: [],
            tense: .pastPerfectContinuous, voice: .passive, tenseVoiceExplanation: "", translation: "", explanation: "",
            tips: [], modelTag: "x")
        #expect(passive.grammarNodeIDs == ["specialPattern.passive"])

        let plain = breakdown(sentence: sentence, translation: "x", skeleton: nil)
        #expect(plain.grammarNodeIDs == ["clause.attributive", "skeleton.svp", "tense.simplePresent"])
        #expect(SkeletonChunk(label: "l", term: .predicative, text: "t", gloss: nil).role == .toWhat)
        #expect(ModifierKind.adverbial.grammarNodeID == nil)
    }

    @Test func dailyTargetsAddUp() {
        for option in DailyMinutesOption.allCases {
            let total = StudyActivity.allCases.reduce(0) { $0 + option.targetMinutes(for: $1) }
            #expect(total == option.rawValue)
        }
        #expect(DailyMinutesOption.standard.completeMinutes == 20)
        #expect(DailyMinutesOption.short.completeMinutes == 12)
    }

    @Test func vocabularyEstimatesKeepOneResultPerDate() async throws {
        let store = try makeStore().store
        let first = try await store.vocabulary.record(
            VocabularyEstimate(date: day(2026, 12, 1), estimate: 400, lowerBound: 300, upperBound: 500, testedCount: 30, knownCount: 12))
        #expect(first.id == 1)
        let second = try await store.vocabulary.record(
            VocabularyEstimate(date: day(2026, 12, 15), estimate: 800, lowerBound: 700, upperBound: 900, testedCount: 40, knownCount: 30))
        #expect(second.id == 2)
        let sameDay = try await store.vocabulary.record(
            VocabularyEstimate(date: day(2026, 12, 15), estimate: 1, lowerBound: 1, upperBound: 1, testedCount: 1, knownCount: 1))
        #expect(sameDay == second)

        let latest = try await store.vocabulary.latest()
        #expect(latest == second)
        let all = try await store.vocabulary.all()
        #expect(all == [first, second])
    }

    @Test func dictionaryAndMnemonicSourceCoding() throws {
        let entry = WordEntry(
            headword: "go", phonetic: "ɡəʊ", senses: [DictionarySense(partOfSpeech: "v.", meaning: "去")], frequencyRank: 300)
        let went = DictionaryMatch(entry: entry, surface: "went", inflection: .past)
        #expect(went.inflectionNote == "went 是 go 的过去式")
        #expect(DictionaryMatch(entry: entry, surface: "go", inflection: nil).inflectionNote == nil)

        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let data = try encoder.encode(MnemonicSource.web("https://example.com"))
        #expect(String(decoding: data, as: UTF8.self) == "\"web:https://example.com\"")
        #expect(try JSONDecoder().decode(MnemonicSource.self, from: data) == .web("https://example.com"))
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(MnemonicSource.self, from: Data("\"magic:x\"".utf8))
        }
        #expect(try JSONDecoder().decode(MnemonicSource.self, from: Data("\"web:\"".utf8)) == .web(nil))
    }
}
