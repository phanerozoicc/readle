import ReadleLLM
import Testing

@Suite("SentenceTranslationRequest") struct SentenceTranslationRequestTests {
    private static let sentence = "The noodle is very thin."
    private static let request = SentenceTranslationRequest(sentence: sentence)

    @Test func sendsAStrictSchemaRequestAndRejectsAnEnglishEcho() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion(#"{"translation": "  这根面条非常细。 "}"#) }

            let output = try await Self.request.run(client: stubClient(port: port))

            #expect(output == SentenceTranslationOutput(translation: "这根面条非常细。"))

            let request = try #require(server.recordedRequests.first)
            #expect(request.path == "/v1/chat/completions")
            #expect(request.responseFormatType == "json_schema")
            let schema = try #require(try request.bodyJSON["response_format"] as? [String: Any])
            let named = try #require(schema["json_schema"] as? [String: Any])
            #expect(named["name"] as? String == "sentence_translation")
            #expect(named["strict"] as? Bool == true)
            let structure = try #require(named["schema"] as? [String: Any])
            #expect(structure["required"] as? [String] == ["translation"])
            #expect(request.userContent?.hasSuffix("<sentence>\n\(Self.sentence)\n</sentence>") == true)
            #expect(request.systemContent?.contains("不要讲解") == true)
        }

        await #expect(throws: LLMError.rejectedByValidation("翻译和英文原句一样")) {
            try await answered(Self.request, content: #"{"translation": "The noodle is very thin."}"#)
        }
        await #expect(throws: LLMError.rejectedByValidation("翻译是空的")) {
            try await answered(Self.request, content: #"{"translation": " "}"#)
        }
    }
}
