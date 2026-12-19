import ReadleLLM
import Testing

@Suite("SentenceBreakdownRequest") struct SentenceBreakdownRequestTests {
    private static let sentence = "Inside the body, a small magnet helps the noodle find a medical device."

    private static let realisticAnswer = """
    {
      "skeleton": [
        {"role": "在什么情况下", "term": "状语", "text": "Inside the body,"},
        {"role": "谁", "term": "主语", "text": "a small magnet"},
        {"role": "做了什么", "term": "谓语", "text": "helps"},
        {"role": "对谁或什么", "term": "补语", "text": "the noodle find a medical device."}
      ],
      "pattern": "主谓宾补",
      "modifiers": [
        {"kind": "定语", "text": "small", "modifies": "magnet"},
        {"kind": "定语", "text": "medical", "modifies": "device"},
        {"kind": "状语", "text": "Inside the body", "modifies": "helps"},
        {"kind": "定语", "text": "tiny", "modifies": "magnet"}
      ],
      "tense": "一般现在时",
      "voice": "主动",
      "translation": "在身体里，一块小磁铁帮助这根面条找到医疗设备。",
      "explanation": "这句话讲的是一块小磁铁帮面条做事。主语（就是“谁”那部分）是 a small magnet，谓语（就是“做了什么”那部分）是 helps。",
      "tips": [
        {"title": "help 后面不加 to", "body": "help the noodle find 也可以说 help the noodle to find，意思一样。"},
        {"title": "更口语的说法", "body": "Inside the body 口语里更常说 in the body。"}
      ]
    }
    """

    @Test func parsesARealisticAnswerAndKeepsOnlyWhatItCanLocate() async throws {
        let output = try await answered(SentenceBreakdownRequest(sentence: Self.sentence), content: Self.realisticAnswer)

        #expect(output.skeleton.map(\.text) == ["Inside the body", "a small magnet", "helps", "the noodle find a medical device"])
        #expect(output.skeleton.map(\.role) == [.circumstance, .who, .action, .target])
        #expect(output.skeleton.map(\.term) == [.adverbial, .subject, .predicate, .complement])
        #expect(output.pattern == .subjectVerbObjectComplement)
        #expect(output.tense == .simplePresent)
        #expect(output.voice == .active)
        #expect(output.translation == "在身体里，一块小磁铁帮助这根面条找到医疗设备。")
        #expect(output.modifiers.map(\.text) == ["small", "medical", "Inside the body"])
        #expect(output.modifiers.map(\.modifies) == ["magnet", "device", "helps"])
        #expect(output.tips.map(\.title) == ["help 后面不加 to", "更口语的说法"])
    }

    @Test func sendsTheSentenceAndTheRulesToTheServer() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion(Self.realisticAnswer) }

            _ = try await SentenceBreakdownRequest(sentence: Self.sentence).run(client: stubClient(port: port))

            let request = try #require(server.recordedRequests.first)
            #expect(request.userContent?.hasSuffix("<sentence>\n\(Self.sentence)\n</sentence>") == true)
            #expect(request.systemContent?.contains("零基础") == true)
        }
    }

    @Test func parsesAnAnswerWrappedInACodeFence() async throws {
        let fenced = "```json\n\(Self.realisticAnswer)\n```"
        let output = try await answered(SentenceBreakdownRequest(sentence: Self.sentence), content: fenced)
        #expect(output.skeleton.count == 4)
    }

    @Test(arguments: [
        ("a word is skipped", [[("谁", "主语", "a small magnet"), ("对谁或什么", "宾语", "the noodle")]], "原句里的“Inside the body, ”没有分到任何一块"),
        ("the tail is missing", [[("在什么情况下", "状语", "Inside the body,"), ("谁", "主语", "a small magnet")]], "原句里的“ helps the noodle find a medical device.”没有分到任何一块"),
        ("a word is changed", [[("谁", "主语", "a small magnets"), ("做了什么", "谓语", "helps the noodle find a medical device.")]], "“a small magnets”不是原句里按顺序出现的一段原文"),
        ("the first chunk comes late in the sentence", [[("谁", "主语", "a small magnet"), ("在什么情况下", "状语", "Inside the body,")]], "原句里的“Inside the body, ”没有分到任何一块"),
        ("a chunk is repeated after the words it belongs to", [[("在什么情况下", "状语", "Inside the body,"), ("谁", "主语", "a small magnet"), ("做了什么", "谓语", "helps"), ("谁", "主语", "a small magnet")]], "“a small magnet”不是原句里按顺序出现的一段原文"),
        ("a chunk is empty", [[("在什么情况下", "状语", "Inside the body,"), ("谁", "主语", "a small magnet"), ("做了什么", "谓语", " ... "), ("其他", "状语", "helps the noodle")]], "骨架里有一块是空的"),
    ])
    func rejectsASkeletonThatDoesNotCoverTheSentence(
        name: String,
        chunks: [[(String, String, String)]],
        reason: String
    ) async throws {
        let request = SentenceBreakdownRequest(sentence: Self.sentence)
        do {
            _ = try await answered(request, content: answer(skeleton: chunks[0]))
            Issue.record("Expected LLMError.rejectedByValidation for \(name)")
        } catch let error as LLMError {
            #expect(error == .rejectedByValidation(reason))
        }
    }

    @Test func rejectsARoleOutsideTheFive() async throws {
        let request = SentenceBreakdownRequest(sentence: Self.sentence)
        await #expect(throws: LLMError.invalidJSON("字段 skeleton[0].role 的值不在允许的范围内")) {
            try await answered(request, content: answer(skeleton: [("为什么", "主语", "a small magnet")]))
        }
    }

    @Test func rejectsAMissingFieldAndAnEmptyTranslation() async throws {
        let request = SentenceBreakdownRequest(sentence: "The noodle breaks down in the body.")
        let covers = [("谁", "主语", "The noodle"), ("做了什么", "谓语", "breaks down in the body.")]
        await #expect(throws: LLMError.invalidJSON("缺少字段 pattern")) {
            try await answered(request, content: answer(skeleton: covers, extra: ""))
        }
        await #expect(throws: LLMError.rejectedByValidation("翻译是空的")) {
            try await answered(request, content: answer(skeleton: covers, translation: "  "))
        }
    }

    @Test func acceptsEdgesWithoutLettersAndRejectsAnEmptySkeleton() async throws {
        let request = SentenceBreakdownRequest(sentence: "“Go!”")
        let output = try await answered(request, content: answer(skeleton: [("做了什么", "谓语", "Go!")], translation: "走吧！"))
        #expect(output.skeleton.map(\.text) == ["Go"])
        await #expect(throws: LLMError.rejectedByValidation("骨架是空的")) {
            try await answered(SentenceBreakdownRequest(sentence: "Go!"), content: answer(skeleton: []))
        }
    }

    private func answer(
        skeleton: [(String, String, String)],
        translation: String = "有人做了一件事。",
        extra: String = #", "pattern": "主谓", "modifiers": [], "tense": "一般现在时", "voice": "主动""#
    ) -> String {
        let chunks = skeleton.map {
            #"{"role": "\#($0.0)", "term": "\#($0.1)", "text": "\#($0.2)"}"#
        }.joined(separator: ", ")
        return """
        {"skeleton": [\(chunks)]\(extra), "translation": "\(translation)", "explanation": "讲解", "tips": []}
        """
    }
}
