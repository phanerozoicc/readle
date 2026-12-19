import Foundation

/// Asks for feedback on what the learner produced after reading: a Chinese retelling and sentences with new words.
///
/// The article itself is not sent. `keyFacts` lets the caller say what the article established, so the summary can
/// name what the retelling covered without the model judging it against the full text.
public struct ReadingFeedbackRequest: LLMTask, Equatable {
    public struct LearnerSentence: Codable, Sendable, Equatable {
        /// The new word the sentence was written to use.
        public var word: String
        public var sentence: String

        public init(word: String, sentence: String) {
            self.word = word
            self.sentence = sentence
        }
    }

    /// What the learner wrote back in Chinese about the article. Empty when they only wrote sentences.
    public var retelling: String
    public var newWords: [String]
    public var learnerSentences: [LearnerSentence]
    /// What the article established, each on its own, such as `RewriteOutput.preservedFacts`.
    public var keyFacts: [String]

    public init(
        retelling: String,
        newWords: [String],
        learnerSentences: [LearnerSentence],
        keyFacts: [String] = []
    ) {
        self.retelling = retelling
        self.newWords = newWords
        self.learnerSentences = learnerSentences
        self.keyFacts = keyFacts
    }

    public static let schemaName = "reading_feedback"
    public static let temperature: Double? = 0.3

    public static let outputSchema = LLMSchema.object([
        "summary": .string.described("1 到 3 句简体中文，只说学习者的输出做到了什么"),
        "corrections": .array(of: .object([
            "original": .string.described("学习者的原句，逐字照抄"),
            "corrected": .string.described("改好的句子"),
            "explanation": .string.described("一句大白话，说明改了哪里"),
        ])).described("只列真实错误；没有就给空数组"),
        "encouragement": .string.described("一句具体的鼓励，30 字以内"),
    ])

    private static let instructions = """
    任务：学习者读完一篇英文文章后做了输出，请点评。原则是“只报喜”：只说做到了什么，不提没做到的，不批评，不比较。
    - summary：1 到 3 句简体中文，说出学习者的输出做到了什么：复述讲到了哪些要点、写了几个句子、用上了哪些新词。没讲到的要点不要提。没有原文可以核对，不要评价复述对不对，也不要补充文章内容。
    - corrections：只列学习者写的英文句子里的真实错误（语法、用词、拼写）。original 逐字照抄学习者的原句，corrected 是改好的句子，explanation 用一句大白话说明改了哪里。没有错误或没有写句子就给空数组。
    - encouragement：一句具体的鼓励，30 字以内，像朋友说话，不夸张，不提“坚持”“别偷懒”之类的话。
    """

    public var messages: [LLMMessage] {
        let sentences = learnerSentences.enumerated().map { "\($0.offset + 1).（\($0.element.word)）\($0.element.sentence)" }
        return [
            Prompt.system(Self.instructions),
            .user("""
            <retelling>
            \(retelling.isEmpty ? "（这次没有写复述）" : retelling)
            </retelling>
            新学的词：\(newWords.isEmpty ? "（无）" : newWords.joined(separator: ", "))
            学习者用新词造的句子：
            \(sentences.isEmpty ? "（无）" : sentences.joined(separator: "\n"))
            文章要点（只用来判断复述讲到了哪些）：
            \(Prompt.list(keyFacts))
            """),
        ]
    }

    public func validate(_ output: FeedbackOutput) throws -> FeedbackOutput {
        var output = output
        output.summary = try TextMatching.required(output.summary, field: "总结")
        let encouragement = output.encouragement.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        output.encouragement = try TextMatching.required(encouragement, field: "鼓励语")
        var corrections: [FeedbackOutput.Correction] = []
        for correction in output.corrections {
            guard let written = learnerSentences.first(where: {
                TextMatching.trimmed($0.sentence) == TextMatching.trimmed(correction.original)
            }) else { continue }
            let corrected = try TextMatching.required(correction.corrected, field: "改好的句子")
            guard TextMatching.trimmed(corrected) != TextMatching.trimmed(written.sentence) else { continue }
            corrections.append(.init(
                original: written.sentence,
                corrected: corrected,
                explanation: try TextMatching.required(correction.explanation, field: "修改说明")
            ))
        }
        output.corrections = corrections
        return output
    }
}

/// A checked feedback. Every correction quotes a sentence the learner actually wrote.
public struct FeedbackOutput: Codable, Sendable, Equatable {
    public struct Correction: Codable, Sendable, Equatable {
        public var original: String
        public var corrected: String
        public var explanation: String

        public init(original: String, corrected: String, explanation: String) {
            self.original = original
            self.corrected = corrected
            self.explanation = explanation
        }
    }

    /// What the learner's output achieved. Good news only.
    public var summary: String
    public var corrections: [Correction]
    /// One line.
    public var encouragement: String

    public init(summary: String, corrections: [Correction], encouragement: String) {
        self.summary = summary
        self.corrections = corrections
        self.encouragement = encouragement
    }
}
