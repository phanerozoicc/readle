import Foundation
import Testing
@testable import ReadleGrammar
import ReadleCore
@testable import ReadleModel

@Suite struct GrammarLessonCatalogTests {
    @Test func catalogHasLessonForEveryMapNode() {
        #expect(GrammarLessonCatalog.all.count == GrammarMap.nodes.count)
        #expect(Set(GrammarLessonCatalog.all.map(\.node.id)) == Set(GrammarMap.nodes.map(\.id)))
    }

    @Test func lessonsHaveConcreteExamplesAndValidQuizAnswers() {
        for lesson in GrammarLessonCatalog.all {
            #expect(lesson.definition.isEmpty == false)
            #expect(lesson.examples.count == 3)
            #expect(lesson.examples.allSatisfy { !$0.sentence.isEmpty && !$0.translation.isEmpty })
            #expect(lesson.exercise.options.count >= 2)
            #expect(lesson.exercise.correctIndex >= 0 && lesson.exercise.correctIndex < lesson.exercise.options.count)
            #expect(!lesson.exercise.explanation.isEmpty)
        }
    }

    @Test func lessonsCanBeFilteredByMapLayer() {
        let tense = GrammarLessonCatalog.lessons(in: .tense)
        #expect(tense.count == GrammarMap.nodes(in: .tense).count)
        #expect(tense.allSatisfy { $0.node.layer == .tense })
    }

    @Test func mapProgressReportsStatesAndLayerCounts() {
        let node = GrammarMap.node(id: "tense.simplePast")!
        let progress = GrammarMapProgress(states: [node.id: .practiced, "unknown.node": .practiced])
        #expect(progress.state(of: node) == .practiced)
        #expect(progress.litCount == 1)
        #expect(progress.ratio == 1 / Double(GrammarMap.nodes.count))
        #expect(progress.litCount(in: .tense) == 1)
        #expect(GrammarMap.nodes.filter { $0.id != node.id }.allSatisfy { progress.state(of: $0) == .untouched })
    }

    @Test func weeklySummaryDescribesGrammarAndReadingProgress() {
        #expect(WeeklyReadingLine.make(masteredWords: 4, articlesRead: 1, newsRead: 0, grammarNodeNames: ["一般过去时"]) == "这周你能多读懂带“一般过去时”的句子，1 篇文章，多认识了 4 个词。")
        #expect(WeeklyReadingLine.make(masteredWords: 0, articlesRead: 0, newsRead: 0, grammarNodeNames: []) == "")
    }
}
