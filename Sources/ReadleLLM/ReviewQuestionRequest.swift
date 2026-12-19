import Foundation

/// Asks for one fill-in-the-blank sentence that tests a word due for review.
public struct ReviewQuestionRequest: LLMTask, Equatable {
    /// The form shown on the review card.
    public var word: String
    /// Other accepted surface forms of `word`, such as the past tense, from the dictionary.
    public var inflections: [String]
    /// The gloss the learner should recall.
    public var meaning: String
    /// The sentence the learner met the word in. The new sentence is written to differ from it.
    public var sourceSentence: String?

    public init(word: String, inflections: [String] = [], meaning: String, sourceSentence: String? = nil) {
        self.word = word
        self.inflections = inflections
        self.meaning = meaning
        self.sourceSentence = sourceSentence
    }

    public static let schemaName = "review_question"
    public static let temperature: Double? = 0.5

    public static let outputSchema = LLMSchema.object([
        "sentence": .string.described("含有目标词的完整英文句子，不留空、不加下划线"),
        "answer": .string.described("目标词在句子里出现的形式，逐字照抄"),
        "translation": .string.described("句子的中文翻译"),
        "choices": .array(of: .string).nullable().described("填空的 4 个备选英文词，其中一个是 answer；给不出就给 null"),
    ])

    private static let instructions = """
    任务：为复习出一道“语境填空”题，考下面这个单词。
    - sentence：新写一个简单的英文句子，用到要复习的词，意思和“卡片上的释义”一致。句子 6 到 14 个词，其余的词都要比它简单。不要照抄学习者见过的原句。目标词在句子里只出现一次。
    - answer：目标词在句子里出现的形式，逐字照抄（句子里是 swallowed 就写 swallowed），必须是“合法形式”之一。
    - translation：这个句子的中文翻译。
    - choices：给填空配的 4 个备选英文词：一个是 answer（照抄），另外 3 个是常见、简单、放进去好像也通顺但其实不对的词。4 个词不能重复，answer 不要总放在第一个。想不出合适的干扰词就把 choices 设为 null。
    句子里不要留空，也不要加下划线：挖空由程序完成。
    """

    public var messages: [LLMMessage] {
        var brief = "要复习的词：\(word)\n合法形式：\(([word] + inflections).joined(separator: ", "))"
        brief += "\n卡片上的释义：\(meaning)"
        if let sourceSentence {
            brief += "\n学习者见过的原句（新句子不要和它相同）：\n<source>\n\(sourceSentence)\n</source>"
        }
        return [Prompt.system(Self.instructions), .user(brief)]
    }

    public func validate(_ output: ReviewQuestionOutput) throws -> ReviewQuestionOutput {
        var output = output
        let answer = try TextMatching.required(output.answer, field: "答案")
        let accepted = Set(([word] + inflections).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        guard accepted.contains(answer.lowercased()) else {
            throw LLMError.rejectedByValidation("答案“\(answer)”不是“\(word)”的已知形式")
        }
        guard let blanked = TextMatching.wholePhraseRanges(of: answer, in: output.sentence).first else {
            throw LLMError.rejectedByValidation("句子里找不到答案“\(answer)”")
        }
        output.sentence = output.sentence.replacingCharacters(in: blanked, with: ReviewQuestionOutput.blank)
        output.answer = answer
        output.translation = try TextMatching.required(output.translation, field: "翻译")
        output.choices = output.choices.flatMap { Self.fourDistinctChoices($0, containing: answer) }
        return output
    }

    /// Four trimmed, distinct words with the answer among them, or nil when the list is unusable.
    private static func fourDistinctChoices(_ choices: [String], containing answer: String) -> [String]? {
        let trimmed = choices.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let lowered = Set(trimmed.map { $0.lowercased() })
        guard trimmed.count == 4, lowered.count == 4, lowered.contains(answer.lowercased()) else { return nil }
        return trimmed
    }
}

/// A checked fill-in-the-blank question. After `validate`, `sentence` holds exactly one `blank` where `answer` goes.
public struct ReviewQuestionOutput: Codable, Sendable, Equatable {
    public static let blank = "____"

    public var sentence: String
    /// The exact words removed from `sentence`.
    public var answer: String
    public var translation: String
    /// Four candidate words for the blank, one of them `answer`, or nil for free recall.
    public var choices: [String]?

    public init(sentence: String, answer: String, translation: String, choices: [String]?) {
        self.sentence = sentence
        self.answer = answer
        self.translation = translation
        self.choices = choices
    }
}
