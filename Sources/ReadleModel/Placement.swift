import Foundation
import ReadleCore
import ReadleSources

/// One step of the vocabulary ladder: words ranked from `rankRange.lowerBound` to `rankRange.upperBound`.
public struct VocabularyBand: Sendable, Equatable, Identifiable {
    /// From the most frequent words to the 8000th; the stages of the learning path fall inside it.
    public static let all: [VocabularyBand] = [
        VocabularyBand(1...300),
        VocabularyBand(301...600),
        VocabularyBand(601...1_000),
        VocabularyBand(1_001...1_500),
        VocabularyBand(1_501...2_200),
        VocabularyBand(2_201...3_000),
        VocabularyBand(3_001...5_000),
        VocabularyBand(5_001...8_000),
    ]

    public let rankRange: ClosedRange<Int>

    public init(_ rankRange: ClosedRange<Int>) {
        self.rankRange = rankRange
    }

    public var id: Int { rankRange.lowerBound }

    /// The first band starts at zero: a learner who knows none of it starts from nothing.
    public var lowerBound: Int {
        rankRange.lowerBound <= 1 ? 0 : rankRange.lowerBound
    }

    public var upperBound: Int { rankRange.upperBound }

    /// Midpoint of the band.
    public var estimate: Int { (lowerBound + upperBound) / 2 }

    public var name: String { "约 \(lowerBound)–\(upperBound) 词" }
}

/// The three-minute vocabulary quiz of PRD §4.1 B: a staircase over frequency bands. Each answer moves one band,
/// known towards rarer words and unknown towards more common ones; the tallies decide the band in the end.
public struct PlacementTest: Sendable, Equatable {
    public static let questionCount = 30

    /// Agreeing answers in a row at the easiest or the hardest band that end the quiz early.
    private static let pinnedAnswers = 5

    public internal(set) var bandIndex = 0
    public internal(set) var askedPerBand: [Int]
    public internal(set) var knownPerBand: [Int]
    public internal(set) var isFinished = false
    private var streak = 0

    public init() {
        askedPerBand = Array(repeating: 0, count: VocabularyBand.all.count)
        knownPerBand = askedPerBand
    }

    /// The band the next word comes from.
    public var band: VocabularyBand { VocabularyBand.all[bandIndex] }

    public var askedCount: Int { askedPerBand.reduce(0, +) }

    public var knownCount: Int { knownPerBand.reduce(0, +) }

    public var progress: Double { Double(askedCount) / Double(Self.questionCount) }

    /// Records the answer to a word from the current band and moves the band.
    public mutating func record(known: Bool) {
        guard !isFinished else { return }
        askedPerBand[bandIndex] += 1
        if known {
            knownPerBand[bandIndex] += 1
        }
        let last = VocabularyBand.all.count - 1
        let pinned = (bandIndex == 0 && !known) || (bandIndex == last && known)
        streak = pinned ? streak + 1 : 0
        bandIndex = known ? min(bandIndex + 1, last) : max(bandIndex - 1, 0)
        if streak >= Self.pinnedAnswers || askedCount >= Self.questionCount {
            isFinished = true
        }
    }

    /// The highest band whose words the learner knew at least half the time, as a vocabulary range.
    public func estimate(at date: Date) -> VocabularyEstimate {
        let boundary = VocabularyBand.all.indices.last { ratio(in: $0) >= 0.5 } ?? 0
        let band = VocabularyBand.all[boundary]
        return VocabularyEstimate(
            date: date,
            estimate: band.estimate,
            lowerBound: band.lowerBound,
            upperBound: band.upperBound,
            testedCount: askedCount,
            knownCount: knownCount
        )
    }

    private func ratio(in band: Int) -> Double {
        askedPerBand[band] == 0 ? 0 : Double(knownPerBand[band]) / Double(askedPerBand[band])
    }
}

/// The quiz as the screen shows it: the test, the word being asked, and the result once finished.
public struct PlacementSession: Sendable, Equatable {
    public internal(set) var test: PlacementTest
    /// The headword being asked; nil while none is sampled or once finished.
    public internal(set) var word: String?
    public internal(set) var result: VocabularyEstimate?
    public internal(set) var recommendedLevel: ReaderLevel?
    /// Words sampled per band, taken once and reused while the staircase revisits the band.
    private var samples: [Int: [WordEntry]] = [:]
    private var cursors: [Int: Int] = [:]

    public var isFinished: Bool { test.isFinished }

    public var progress: Double { min(1, test.progress) }

    public static func start(date: Date, dictionary: (any DictionaryService)?) async -> PlacementSession {
        var session = PlacementSession(test: PlacementTest())
        await session.loadNextWord(date: date, dictionary: dictionary)
        return session
    }

    /// Records the answer to `word` and samples the next one.
    public mutating func record(known: Bool, date: Date, dictionary: (any DictionaryService)?) async {
        test.record(known: known)
        await loadNextWord(date: date, dictionary: dictionary)
    }

    private mutating func loadNextWord(date: Date, dictionary: (any DictionaryService)?) async {
        if test.isFinished {
            let estimate = test.estimate(at: date)
            result = estimate
            recommendedLevel = ReaderLevel(rawValue: LearningPathCatalog.stage(forKnownWords: estimate.estimate).id.rawValue)
            word = nil
            return
        }
        guard let dictionary else {
            word = nil
            return
        }
        let band = test.bandIndex
        if samples[band] == nil {
            samples[band] = (try? await dictionary.words(ranked: test.band.rankRange, limit: PlacementTest.questionCount)) ?? []
        }
        guard let words = samples[band], !words.isEmpty else {
            word = nil
            return
        }
        let cursor = cursors[band] ?? 0
        word = words[cursor % words.count].headword
        cursors[band] = cursor + 1
    }
}
