import ReadleLLM
import Testing

@Suite("FollowUpRequest") struct FollowUpRequestTests {
    private static let sentence = "A small magnet helps the noodle find the device."

    private static func breakdown() throws -> BreakdownOutput {
        try decode(BreakdownOutput.self, """
        {
          "skeleton": [
            {"role": "谁", "term": "主语", "text": "A small magnet"},
            {"role": "做了什么", "term": "谓语", "text": "helps"},
            {"role": "对谁或什么", "term": "补语", "text": "the noodle find the device."}
          ],
          "pattern": "主谓宾补", "modifiers": [], "tense": "一般现在时", "voice": "主动",
          "translation": "一块小磁铁帮助面条找到设备。", "explanation": "讲的是磁铁帮面条做事。", "tips": []
        }
        """)
    }

    private static func request(dictionarySenses: [WordSenses] = [WordSenses(word: "device", senses: ["n. 设备", "n. 手段"])]) throws -> FollowUpRequest {
        FollowUpRequest(
            sentence: sentence,
            breakdown: try breakdown(),
            question: "为什么 find 前面没有 to？",
            dictionarySenses: dictionarySenses
        )
    }

    @Test func parsesARealisticAnswer() async throws {
        let output = try await answered(try Self.request(), content: #"{"answer": "因为 help 后面可以直接跟动作原形（就是表示“做”的那个词），不加 to 也对。"}"#)

        #expect(output.answer == "因为 help 后面可以直接跟动作原形（就是表示“做”的那个词），不加 to 也对。")
    }

    @Test func sendsTheSentenceTheBreakdownTheGlossaryAndTheQuestion() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion(#"{"answer": "好"}"#) }

            _ = try await Self.request().run(client: stubClient(port: port))

            let content = try #require(server.recordedRequests.first?.userContent)
            #expect(content.contains("<sentence>\n\(Self.sentence)\n</sentence>") == true)
            #expect(content.contains("- 谁（主语）：A small magnet") == true)
            #expect(content.contains("- 对谁或什么（补语）：the noodle find the device") == true)
            #expect(content.contains("- 句型：主谓宾补；时态：一般现在时；语态：主动") == true)
            #expect(content.contains("词典义项：\n- device：n. 设备；n. 手段") == true)
            #expect(content.contains("<question>\n为什么 find 前面没有 to？\n</question>") == true)
        }
    }

    @Test func saysSoWhenTheGlossaryIsEmpty() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion(#"{"answer": "点一下 device 可以看词典释义。"}"#) }

            _ = try await Self.request(dictionarySenses: []).run(client: stubClient(port: port))

            let content = try #require(server.recordedRequests.first?.userContent)
            #expect(content.contains("词典义项：\n（无）") == true)
        }
    }

    @Test func rejectsABlankAnswer() async throws {
        await #expect(throws: LLMError.rejectedByValidation("回答是空的")) {
            try await answered(try Self.request(), content: #"{"answer": " \n "}"#)
        }
    }
}
