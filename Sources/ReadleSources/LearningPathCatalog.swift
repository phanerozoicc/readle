public enum LearningStageID: Int, CaseIterable, Codable, Hashable, Sendable {
    case skeleton = 1, dailyLife, story, independent, authentic

    public var next: LearningStageID? {
        LearningStageID(rawValue: rawValue + 1)
    }
}

public struct LearningStage: Hashable, Sendable, Identifiable {
    public let id: LearningStageID
    public let name: String
    /// One sentence in plain Chinese on what the learner can do by the end of the stage.
    public let goal: String
    /// Known-word counts the stage covers, lower bound included and upper bound excluded. The last stage is open-ended.
    public let targetKnownWords: Range<Int>
    /// What must already be true when the stage starts, in plain Chinese.
    public let entryRule: String
    public let passCriteria: String
    public let readingMaterial: String
    public let grammarFocus: [String]

    public init(
        id: LearningStageID,
        name: String,
        goal: String,
        targetKnownWords: Range<Int>,
        entryRule: String,
        passCriteria: String,
        readingMaterial: String,
        grammarFocus: [String]
    ) {
        self.id = id
        self.name = name
        self.goal = goal
        self.targetKnownWords = targetKnownWords
        self.entryRule = entryRule
        self.passCriteria = passCriteria
        self.readingMaterial = readingMaterial
        self.grammarFocus = grammarFocus
    }
}

public struct DailyIntensity: Hashable, Sendable, Identifiable {
    public let reviewMinutes: Int
    public let readingMinutes: Int
    public let breakdownMinutes: Int
    public let outputMinutes: Int

    public var id: Int { totalMinutes }

    public var totalMinutes: Int {
        reviewMinutes + readingMinutes + breakdownMinutes + outputMinutes
    }

    public init(reviewMinutes: Int, readingMinutes: Int, breakdownMinutes: Int, outputMinutes: Int) {
        self.reviewMinutes = reviewMinutes
        self.readingMinutes = readingMinutes
        self.breakdownMinutes = breakdownMinutes
        self.outputMinutes = outputMinutes
    }
}

public enum LearningPathCatalog {
    public static let stages: [LearningStage] = [
        LearningStage(
            id: .skeleton,
            name: "骨架期",
            goal: "看懂简单句：一句话里谁、做了什么，自己能找出来，很短的文章不查词也能懂大意。",
            targetKnownWords: 0..<500,
            entryRule: "零基础就能开始。",
            passCriteria: "能不查词读懂 400 词头文章大意；能指出任意简单句的骨架",
            readingMaterial: "250–400 词头短文，100–300 词/篇",
            grammarFocus: ["谁 + 做了什么（主谓宾骨架）", "be 动词", "一般现在时", "代词"]
        ),
        LearningStage(
            id: .dailyLife,
            name: "日常期",
            goal: "不靠词典独立读懂日常短文，能看懂过去和将来的事。",
            targetKnownWords: 500..<1000,
            entryRule: "能不查词读懂 400 词头文章大意；能指出任意简单句的骨架",
            passCriteria: "生词率 ≤ 5% 独立读完；复习保持率 ≥ 85%",
            readingMaterial: "400–700 词头，300–600 词/篇",
            grammarFocus: ["一般过去时", "将来时", "can / should", "比较级", "介词"]
        ),
        LearningStage(
            id: .story,
            name: "故事期",
            goal: "读懂长一点的故事，遇到长句先找骨架，再看修饰。",
            targetKnownWords: 1000..<1800,
            entryRule: "生词率 ≤ 5% 独立读完；复习保持率 ≥ 85%",
            passCriteria: "能复述文章大意；长句能先找骨架再看修饰",
            readingMaterial: "700–1400 词头，600–1200 词/篇",
            grammarFocus: ["现在完成时", "被动语态入门", "定语从句", "条件句入门"]
        ),
        LearningStage(
            id: .independent,
            name: "独立期",
            goal: "先读改写版，再对照原文，开始读真实的文章。",
            targetKnownWords: 1800..<2800,
            entryRule: "能复述文章大意；长句能先找骨架再看修饰",
            passCriteria: "真实文章改写版生词率 ≤ 5%；原版能读懂主干",
            readingMaterial: "1400–2500 词头 + 简单真实文章（改写辅助）",
            grammarFocus: ["非谓语", "状语从句", "间接引语"]
        ),
        LearningStage(
            id: .authentic,
            name: "真实期",
            goal: "独立读技术和新闻文章，想查词的时候才查。",
            targetKnownWords: 2800..<Int.max,
            entryRule: "真实文章改写版生词率 ≤ 5%；原版能读懂主干",
            passCriteria: "目标场景文章独立阅读，查词率 < 2%",
            readingMaterial: "真实技术/新闻文章，LLM 只做点拨",
            grammarFocus: ["按需补漏"]
        ),
    ]

    /// The default day, 25 minutes, split the way PRD §11.3 lists it.
    public static let defaultDailyIntensity = DailyIntensity(reviewMinutes: 5, readingMinutes: 15, breakdownMinutes: 3, outputMinutes: 2)

    /// 15, 25 and 40 minutes a day, in that order. The shorter and longer days keep the default day's proportions.
    public static let dailyIntensities: [DailyIntensity] = [15, 25, 40].map(scaledDay)

    /// The default day's four parts scaled to `total`. Each minute that rounding leaves over goes to the part with the
    /// largest remainder.
    private static func scaledDay(_ total: Int) -> DailyIntensity {
        let base = defaultDailyIntensity
        let numerators = [base.reviewMinutes, base.readingMinutes, base.breakdownMinutes, base.outputMinutes].map { $0 * total }
        var minutes = numerators.map { $0 / base.totalMinutes }
        let remainders = numerators.map { $0 % base.totalMinutes }
        for index in remainders.indices.sorted(by: { remainders[$0] > remainders[$1] }).prefix(total - minutes.reduce(0, +)) {
            minutes[index] += 1
        }
        return DailyIntensity(reviewMinutes: minutes[0], readingMinutes: minutes[1], breakdownMinutes: minutes[2], outputMinutes: minutes[3])
    }

    public static func stage(forKnownWords count: Int) -> LearningStage {
        stages.last { $0.targetKnownWords.lowerBound <= max(count, 0) } ?? stages[0]
    }

    public static func intensity(totalMinutes: Int) -> DailyIntensity? {
        dailyIntensities.first { $0.totalMinutes == totalMinutes }
    }
}
