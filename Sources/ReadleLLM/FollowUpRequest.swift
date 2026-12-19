import Foundation

/// The dictionary glosses of one word, for grounding a follow-up question.
public struct WordSenses: Codable, Sendable, Equatable {
    public var word: String
    public var senses: [String]

    public init(word: String, senses: [String]) {
        self.word = word
        self.senses = senses
    }
}

/// Asks the model a learner's question about one sentence that has already been broken down.
public struct FollowUpRequest: LLMTask, Equatable {
    public var sentence: String
    /// The checked breakdown of `sentence`. Answers must agree with it.
    public var breakdown: BreakdownOutput
    public var question: String
    /// Dictionary glosses for the words the learner may ask about. Words outside it get no meanings from the model.
    public var dictionarySenses: [WordSenses]

    public init(sentence: String, breakdown: BreakdownOutput, question: String, dictionarySenses: [WordSenses] = []) {
        self.sentence = sentence
        self.breakdown = breakdown
        self.question = question
        self.dictionarySenses = dictionarySenses
    }

    public static let schemaName = "follow_up_answer"
    public static let temperature: Double? = 0.3

    public static let outputSchema = LLMSchema.object([
        "answer": .string.described("简体中文的简短回答，不超过 150 字"),
    ])

    private static let instructions = """
    任务：学习者对下面这个句子还有疑问，就这一句回答。
    - answer：直接回答问题，用简体中文，2 到 5 句话，150 字以内。引用句子里的词时照抄英文。
    - 以给出的“句子拆解”为准，不要和它矛盾。
    - 只回答和这个句子有关的问题。问题扯到别的句子、别的文章、个人信息或与学习无关的内容时，用一句话友好地说明这里只能聊这一句，并请学习者换个问法。
    - 问到词义时只用给出的词典义项。没有给出义项的词，请学习者点那个词查看词典卡片，不要自己给释义。
    """

    public var messages: [LLMMessage] {
        let glosses = dictionarySenses.map { "\($0.word)：\($0.senses.joined(separator: "；"))" }
        return [
            Prompt.system(Self.instructions),
            .user("""
            <sentence>
            \(sentence)
            </sentence>
            <breakdown>
            \(breakdown.digest)
            </breakdown>
            词典义项：
            \(Prompt.list(glosses))
            <question>
            \(question)
            </question>
            """),
        ]
    }

    public func validate(_ output: FollowUpOutput) throws -> FollowUpOutput {
        var output = output
        output.answer = try TextMatching.required(output.answer, field: "回答")
        return output
    }
}

/// A checked answer to a follow-up question.
public struct FollowUpOutput: Codable, Sendable, Equatable {
    public var answer: String

    public init(answer: String) {
        self.answer = answer
    }
}
