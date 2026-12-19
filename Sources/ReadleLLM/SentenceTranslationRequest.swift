import Foundation

/// Asks for only a Chinese translation of one sentence, for when its breakdown could not be trusted.
public struct SentenceTranslationRequest: LLMTask, Equatable {
    public var sentence: String

    public init(sentence: String) {
        self.sentence = sentence
    }

    public static let schemaName = "sentence_translation"
    public static let temperature: Double? = 0.2

    public static let outputSchema = LLMSchema.object([
        "translation": .string.described("通顺、自然的简体中文翻译"),
    ])

    private static let instructions = """
    任务：把下面这个英文句子翻译成中文。
    translation 是一句通顺、自然的简体中文翻译：按中文习惯安排语序，不要逐词硬译。只要这一个字段，不要讲解，不要术语，不要注释，也不要写出英文原句。
    """

    public var messages: [LLMMessage] {
        [Prompt.system(Self.instructions), .user("<sentence>\n\(sentence)\n</sentence>")]
    }

    public func validate(_ output: SentenceTranslationOutput) throws -> SentenceTranslationOutput {
        var output = output
        output.translation = try TextMatching.required(output.translation, field: "翻译")
        let original = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard output.translation != original else {
            throw LLMError.rejectedByValidation("翻译和英文原句一样")
        }
        return output
    }
}

/// A checked translation of one sentence.
public struct SentenceTranslationOutput: Codable, Sendable, Equatable {
    public var translation: String

    public init(translation: String) {
        self.translation = translation
    }
}
