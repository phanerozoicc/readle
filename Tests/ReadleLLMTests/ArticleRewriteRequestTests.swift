import ReadleLLM
import Testing

@Suite("ArticleRewriteRequest") struct ArticleRewriteRequestTests {
    private static let article = """
    Researchers in Shanghai have developed a thin, flexible battery that looks like a noodle. It is 1 millimeter wide and 5 centimeters long.

    The team has tested the idea in mice, rats, and pigs. It is not ready for people yet.
    """

    private static func request(wordsToKeep: [String] = ["battery", "noodle", "scientists"]) -> ArticleRewriteRequest {
        ArticleRewriteRequest(
            article: article,
            level: .skeleton,
            vocabulary: .frequencyCeiling(rank: 500),
            wordsToKeep: wordsToKeep
        )
    }

    private static func answer(paragraphs: String, facts: String = #"[" 上海的研究人员造出了一种看起来像面条的电池。", "电池宽 1 毫米，长 5 厘米。", ""]"#) -> String {
        """
        {
          "paragraphs": \(paragraphs),
          "changes": [
            {"original": "have developed", "replacement": "made"},
            {"original": "a thin, flexible battery", "replacement": "a new kind of battery"},
            {"original": "wireless charger", "replacement": "charger"}
          ],
          "preservedFacts": \(facts)
        }
        """
    }

    private static let rewritten = #"""
    [
      "  Scientists in Shanghai made a new kind of battery. It is thin and soft, and it looks like a noodle. It is 1 millimeter wide and 5 centimeters long. ",
      "The team tested it in mice, rats, and pigs. It is not ready for people yet.",
      "   "
    ]
    """#

    @Test func parsesARealisticAnswerAndDropsChangesItCannotVerify() async throws {
        let output = try await answered(Self.request(), content: Self.answer(paragraphs: Self.rewritten))

        #expect(output.paragraphs == [
            "Scientists in Shanghai made a new kind of battery. It is thin and soft, and it looks like a noodle. It is 1 millimeter wide and 5 centimeters long.",
            "The team tested it in mice, rats, and pigs. It is not ready for people yet.",
        ])
        #expect(output.changes.map(\.original) == ["have developed", "a thin, flexible battery"])
        #expect(output.changes.map(\.replacement) == ["made", "a new kind of battery"])
        #expect(output.preservedFacts == ["上海的研究人员造出了一种看起来像面条的电池。", "电池宽 1 毫米，长 5 厘米。"])
    }

    @Test func sendsTheLevelTheWordLimitAndTheKeepWords() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion(Self.answer(paragraphs: Self.rewritten)) }
            let request = ArticleRewriteRequest(
                article: Self.article,
                level: .daily,
                vocabulary: .allowedWords(["able", "ability"]),
                wordsToKeep: ["battery"]
            )

            _ = try await request.run(client: stubClient(port: port))

            let content = try #require(server.recordedRequests.first?.userContent)
            #expect(content.contains("目标级别：日常期。") == true)
            #expect(content.contains("词表：ability, able") == true)
            #expect(content.contains("必须原样保留的词：battery") == true)
            #expect(content.contains("<article>\nResearchers in Shanghai have developed") == true)
        }
    }

    @Test(arguments: [
        (["battery", "magnet"], Self.rewritten, "改写稿里没有保留必须保留的词：magnet"),
        (["battery"], #"["Scientists made a battery that is 1 millimeter wide and five centimeters long.", "The team tested it in mice."]"#, "改写稿改动了原文里的数字：5"),
    ])
    func rejectsARewriteThatBreaksTheRules(words: [String], paragraphs: String, reason: String) async throws {
        await #expect(throws: LLMError.rejectedByValidation(reason)) {
            try await answered(Self.request(wordsToKeep: words), content: Self.answer(paragraphs: paragraphs))
        }
    }

    @Test func rejectsARewriteThatListsNoFacts() async throws {
        await #expect(throws: LLMError.rejectedByValidation("没有列出保留的事实要点")) {
            try await answered(Self.request(), content: Self.answer(paragraphs: Self.rewritten, facts: #"[" ", ""]"#))
        }
    }

    @Test func rejectsARewriteWithNoParagraphs() async throws {
        await #expect(throws: LLMError.rejectedByValidation("改写稿是空的")) {
            try await answered(Self.request(wordsToKeep: []), content: Self.answer(paragraphs: #"[" ", ""]"#))
        }
    }

    @Test(arguments: [
        ("The bridge is one thousand meters long. It opened in 2026. Each part weighs 3.14 tons.", "1,000"),
        ("The bridge is 1,000 meters long. It opened in 2025. Each part weighs 3.14 tons.", "2026"),
        ("The bridge is 1,000 meters long. It opened in 2026. Each part weighs 3.1 tons.", "3.14"),
    ])
    func rejectsAnyChangedNumber(rewrite: String, missing: String) async throws {
        let request = ArticleRewriteRequest(
            article: "The bridge is 1,000 meters long. It opened in 2026. Each part weighs 3.14 tons.",
            level: .skeleton,
            vocabulary: .frequencyCeiling(rank: 500),
            wordsToKeep: []
        )
        await #expect(throws: LLMError.rejectedByValidation("改写稿改动了原文里的数字：\(missing)")) {
            try await answered(request, content: Self.answer(paragraphs: "[\"\(rewrite)\"]"))
        }
    }

    @Test func acceptsNumbersKeptExactlyAsWritten() async throws {
        let request = ArticleRewriteRequest(
            article: "The bridge is 1,000 meters long. It opened in 2026. Each part weighs 3.14 tons.",
            level: .skeleton,
            vocabulary: .frequencyCeiling(rank: 500),
            wordsToKeep: []
        )
        let rewrite = "The bridge is 1,000 meters long and it opened in 2026. Each part is heavy: 3.14 tons."
        let output = try await answered(request, content: Self.answer(paragraphs: "[\"\(rewrite)\"]"))
        #expect(output.paragraphs == [rewrite])
    }
}
