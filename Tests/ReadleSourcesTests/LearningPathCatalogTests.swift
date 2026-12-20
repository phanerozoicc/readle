import Foundation
import Testing
import ReadleSources

struct LearningPathCatalogTests {
    @Test func fiveStagesInOrderWithContiguousWordRanges() {
        let stages = LearningPathCatalog.stages

        #expect(stages.map(\.id) == [.skeleton, .dailyLife, .story, .independent, .authentic])
        #expect(stages.map(\.id.rawValue) == [1, 2, 3, 4, 5])
        #expect(stages.map(\.name) == ["骨架期", "日常期", "故事期", "独立期", "真实期"])
        #expect(stages.map(\.targetKnownWords.lowerBound) == [0, 500, 1000, 1800, 2800])
        #expect(zip(stages, stages.dropFirst()).allSatisfy { $0.targetKnownWords.upperBound == $1.targetKnownWords.lowerBound })
        #expect(stages.last?.targetKnownWords.upperBound == Int.max)
        #expect(LearningStageID.story.next == .independent)
        #expect(LearningStageID.authentic.next == nil)
    }

    @Test func knownWordsSelectTheStage() {
        #expect(LearningPathCatalog.stage(forKnownWords: 0).id == .skeleton)
        #expect(LearningPathCatalog.stage(forKnownWords: 499).id == .skeleton)
        #expect(LearningPathCatalog.stage(forKnownWords: 500).id == .dailyLife)
        #expect(LearningPathCatalog.stage(forKnownWords: 1000).id == .story)
        #expect(LearningPathCatalog.stage(forKnownWords: 1800).id == .independent)
        #expect(LearningPathCatalog.stage(forKnownWords: 2799).id == .independent)
        #expect(LearningPathCatalog.stage(forKnownWords: 2800).id == .authentic)
        #expect(LearningPathCatalog.stage(forKnownWords: 9000).id == .authentic)
        #expect(LearningPathCatalog.stage(forKnownWords: -3).id == .skeleton)
    }

    @Test func eachStageExplainsItselfInPlainChinese() {
        let stages = LearningPathCatalog.stages

        #expect(stages.first?.entryRule == "零基础就能开始。")
        #expect(zip(stages.dropFirst(), stages).allSatisfy { $0.entryRule == $1.passCriteria })
        #expect(stages.allSatisfy { !$0.goal.isEmpty && !$0.readingMaterial.isEmpty && !$0.grammarFocus.isEmpty })
        #expect(stages[2].grammarFocus == ["现在完成时", "被动语态入门", "定语从句", "条件句入门"])
        #expect(stages[4].passCriteria == "目标场景文章独立阅读，查词率 < 2%")
    }

    @Test func dailyIntensitiesSplitThePRDMinutes() {
        let presets = LearningPathCatalog.dailyIntensities

        #expect(presets.map(\.totalMinutes) == [15, 25, 40])
        #expect(presets.allSatisfy { $0.totalMinutes == $0.id })
        #expect(presets.allSatisfy { $0.reviewMinutes > 0 && $0.readingMinutes > 0 && $0.breakdownMinutes > 0 && $0.outputMinutes > 0 })
        #expect(presets == [
            DailyIntensity(reviewMinutes: 3, readingMinutes: 9, breakdownMinutes: 2, outputMinutes: 1),
            DailyIntensity(reviewMinutes: 5, readingMinutes: 15, breakdownMinutes: 3, outputMinutes: 2),
            DailyIntensity(reviewMinutes: 8, readingMinutes: 24, breakdownMinutes: 5, outputMinutes: 3),
        ])
        #expect(LearningPathCatalog.intensity(totalMinutes: 25) == LearningPathCatalog.defaultDailyIntensity)
        #expect(LearningPathCatalog.defaultDailyIntensity.totalMinutes == 25)
        #expect(LearningPathCatalog.intensity(totalMinutes: 60) == nil)
    }
}
