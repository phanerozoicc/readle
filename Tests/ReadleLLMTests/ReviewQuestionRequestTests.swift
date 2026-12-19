import ReadleLLM
import Testing

@Suite("ReviewQuestionRequest") struct ReviewQuestionRequestTests {
    private static let request = ReviewQuestionRequest(
        word: "swallow",
        inflections: ["swallows", "swallowed", "swallowing"],
        meaning: "v. 吞下；咽下",
        sourceSentence: "A patient can swallow it like food."
    )

    private static func answer(
        sentence: String = "The patient swallowed the pill with a glass of water.",
        answer: String = "swallowed",
        choices: String = #"["sipped", "swallowed", "chewed", "spat"]"#
    ) -> String {
        #"{"sentence": "\#(sentence)", "answer": "\#(answer)", "translation": "病人用一杯水把药片吞了下去。", "choices": \#(choices)}"#
    }

    @Test func parsesARealisticAnswerAndBlanksTheTarget() async throws {
        let output = try await answered(Self.request, content: Self.answer())

        #expect(output.sentence == "The patient ____ the pill with a glass of water.")
        #expect(output.answer == "swallowed")
        #expect(output.translation == "病人用一杯水把药片吞了下去。")
        #expect(output.choices == ["sipped", "swallowed", "chewed", "spat"])
    }

    @Test func sendsTheWordItsFormsAndTheMeaning() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion(Self.answer(choices: "null")) }

            _ = try await Self.request.run(client: stubClient(port: port))

            let content = try #require(server.recordedRequests.first?.userContent)
            #expect(content.contains("要复习的词：swallow\n合法形式：swallow, swallows, swallowed, swallowing") == true)
            #expect(content.contains("卡片上的释义：v. 吞下；咽下") == true)
            #expect(content.contains("A patient can swallow it like food.") == true)
        }
    }

    @Test func blanksOnlyWholeWordsWhateverTheCase() async throws {
        let output = try await answered(
            Self.request,
            content: Self.answer(sentence: "Swallows of the bird kind swallowed food.", answer: "swallowed")
        )
        #expect(output.sentence == "Swallows of the bird kind ____ food.")

        let capped = try await answered(Self.request, content: Self.answer(sentence: "Swallowing pills is hard.", answer: "Swallowing"))
        #expect(capped.sentence == "____ pills is hard.")
    }

    @Test(arguments: [
        ("The patient drank the water.", "drank", "答案“drank”不是“swallow”的已知形式"),
        ("The patient swallowed the pill.", "swallows", "句子里找不到答案“swallows”"),
        ("The patient swallowed the pill.", "", "答案是空的"),
        ("", "swallowed", "句子里找不到答案“swallowed”"),
    ])
    func rejectsAnAnswerThatIsNotTheTargetInTheSentence(sentence: String, answer: String, reason: String) async throws {
        await #expect(throws: LLMError.rejectedByValidation(reason)) {
            try await answered(Self.request, content: Self.answer(sentence: sentence, answer: answer))
        }
    }

    @Test func rejectsABlankTranslation() async throws {
        let content = #"{"sentence": "The patient swallowed the pill.", "answer": "swallowed", "translation": " ", "choices": null}"#
        await #expect(throws: LLMError.rejectedByValidation("翻译是空的")) {
            try await answered(Self.request, content: content)
        }
    }

    @Test(arguments: [
        ("three choices", #"["sipped", "swallowed", "chewed"]"#),
        ("the answer is missing", #"["sipped", "drank", "chewed", "spat"]"#),
        ("the answer twice", #"["swallowed", "Swallowed", "chewed", "spat"]"#),
        ("a duplicate distractor", #"["sipped", "swallowed", "sipped", "spat"]"#),
    ])
    func dropsUnusableChoices(name: String, choices: String) async throws {
        let output = try await answered(Self.request, content: Self.answer(choices: choices))
        #expect(output.choices == nil, "\(name)")
        #expect(output.sentence == "The patient ____ the pill with a glass of water.")
    }
}
