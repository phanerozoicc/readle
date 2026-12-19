import ReadleLLM
import Testing

@Suite("ReadingFeedbackRequest") struct ReadingFeedbackRequestTests {
    private static let request = ReadingFeedbackRequest(
        retelling: "科学家做了一种可以吃的电池，像面条一样。",
        newWords: ["swallow", "device"],
        learnerSentences: [
            .init(word: "swallow", sentence: "Yesterday I swallowed a pill."),
            .init(word: "device", sentence: "This device is very usefull for me."),
        ],
        keyFacts: ["复旦团队造出了可食用的面条电池。", "电池宽 1 毫米。"]
    )

    private static let realisticAnswer = """
    {
      "summary": "你用自己的话讲出了这是一块什么样的电池，还用上了 swallow 和 device 两个新词。",
      "corrections": [
        {"original": "This device is very usefull for me.", "corrected": "This device is very useful for me.", "explanation": "useful（有用的）的拼写是 useful，不是 usefull。"},
        {"original": "Yesterday I swallowed a pill.", "corrected": "Yesterday I swallowed a pill.", "explanation": "没有错误。"},
        {"original": "The patient swallow the noodle.", "corrected": "The patient swallowed the noodle.", "explanation": "凭空编出来的句子。"}
      ],
      "encouragement": "你能用新词写出完整的句子了。\\n继续加油，别偷懒。"
    }
    """

    @Test func parsesARealisticAnswerAndKeepsOnlyCorrectionsToWhatTheLearnerWrote() async throws {
        let output = try await answered(Self.request, content: Self.realisticAnswer)

        #expect(output.summary == "你用自己的话讲出了这是一块什么样的电池，还用上了 swallow 和 device 两个新词。")
        #expect(output.corrections == [FeedbackOutput.Correction(
            original: "This device is very usefull for me.",
            corrected: "This device is very useful for me.",
            explanation: "useful（有用的）的拼写是 useful，不是 usefull。"
        )])
        #expect(output.encouragement == "你能用新词写出完整的句子了。")
    }

    @Test func sendsTheOutputAndTheKeyFactsButNoArticle() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion(#"{"summary": "好", "corrections": [], "encouragement": "不错"}"#) }

            _ = try await Self.request.run(client: stubClient(port: port))

            let content = try #require(server.recordedRequests.first?.userContent)
            #expect(content.contains("<retelling>\n科学家做了一种可以吃的电池，像面条一样。\n</retelling>") == true)
            #expect(content.contains("\n新学的词：swallow, device\n") == true)
            #expect(content.contains("学习者用新词造的句子：\n1.（swallow）Yesterday I swallowed a pill.\n") == true)
            #expect(content.contains("文章要点（只用来判断复述讲到了哪些）：\n- 复旦团队造出了可食用的面条电池。") == true)
        }
    }

    @Test func rejectsABlankSummaryAndABlankEncouragement() async throws {
        await #expect(throws: LLMError.rejectedByValidation("总结是空的")) {
            try await answered(Self.request, content: #"{"summary": " ", "corrections": [], "encouragement": "不错"}"#)
        }
        await #expect(throws: LLMError.rejectedByValidation("鼓励语是空的")) {
            try await answered(Self.request, content: #"{"summary": "好", "corrections": [], "encouragement": "\n "}"#)
        }
    }

    @Test func saysSoWhenTheLearnerWroteOnlySentences() async throws {
        let request = ReadingFeedbackRequest(retelling: "", newWords: [], learnerSentences: [])
        try await withServer { server, port in
            server.respond { _ in .completion(#"{"summary": "你读完了这篇文章。", "corrections": [], "encouragement": "读完了就很好。"}"#) }

            let output = try await request.run(client: stubClient(port: port))

            #expect(output.corrections.isEmpty)
            let content = try #require(server.recordedRequests.first?.userContent)
            #expect(content.contains("<retelling>\n（这次没有写复述）\n</retelling>") == true)
            #expect(content.contains("\n新学的词：（无）\n") == true)
            #expect(content.contains("学习者用新词造的句子：\n（无）\n") == true)
        }
    }
}
