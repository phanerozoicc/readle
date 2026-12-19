import Foundation
import ReadleLLM
import Testing

@Suite("Task schemas") struct LLMSchemaTests {
    private static let taskSchemas: [(name: String, schema: LLMSchema)] = [
        ("sentence_breakdown", SentenceBreakdownRequest.outputSchema),
        ("sentence_translation", SentenceTranslationRequest.outputSchema),
        ("word_mnemonic", WordMnemonicRequest.outputSchema),
        ("article_rewrite", ArticleRewriteRequest.outputSchema),
        ("review_question", ReviewQuestionRequest.outputSchema),
        ("follow_up_answer", FollowUpRequest.outputSchema),
        ("reading_feedback", ReadingFeedbackRequest.outputSchema),
    ]

    @Test(arguments: Self.taskSchemas.map(\.name))
    func everyObjectIsStrict(name: String) throws {
        let schema = try #require(Self.taskSchemas.first { $0.name == name }?.schema)
        let root = try #require(encoded(schema) as? [String: Any])
        #expect(root["type"] as? String == "object")
        assertStrictObjects(in: root)
    }

    @Test func nullableEtymologyAcceptsNull() throws {
        let schema = WordMnemonicRequest.outputSchema
        let root = try #require(encoded(schema) as? [String: Any])
        let properties = try #require(root["properties"] as? [String: Any])
        let etymology = try #require(properties["etymology"] as? [String: Any])
        #expect(etymology["type"] as? [String] == ["object", "null"])
        #expect(etymology["required"] as? [String] == ["isCertain", "text"])
    }

    @Test func enumerationCarriesTheRawValues() throws {
        let schema = LLMSchema.enumeration(BreakdownOutput.Pattern.allCases.map(\.rawValue))
        let encoded = try #require(encoded(schema) as? [String: Any])
        #expect(encoded["type"] as? String == "string")
        #expect(encoded["enum"] as? [String] == ["主谓", "主谓宾", "主谓表", "主谓双宾", "主谓宾补"])
    }

    @Test func nullableAndDescribedKeepTheKind() throws {
        let schema = LLMSchema.array(of: .string).described("四组修饰").nullable()
        let encoded = try #require(encoded(schema) as? [String: Any])
        #expect(encoded["type"] as? [String] == ["array", "null"])
        #expect(encoded["description"] as? String == "四组修饰")
        let items = try #require(encoded["items"] as? [String: Any])
        #expect(items["type"] as? String == "string")
    }

    /// Every object at any depth lists all of its properties as required and forbids the rest.
    private func assertStrictObjects(in value: Any) {
        if let object = value as? [String: Any] {
            let type = object["type"]
            if type as? String == "object" || type as? [String] == ["object", "null"] {
                let properties = (object["properties"] as? [String: Any]) ?? [:]
                #expect(Set((object["required"] as? [String]) ?? []) == Set(properties.keys))
                #expect(object["additionalProperties"] as? Bool == false)
            }
            object.values.forEach { assertStrictObjects(in: $0) }
        } else if let array = value as? [Any] {
            array.forEach { assertStrictObjects(in: $0) }
        }
    }

    private func encoded(_ schema: LLMSchema) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(schema))
    }
}
