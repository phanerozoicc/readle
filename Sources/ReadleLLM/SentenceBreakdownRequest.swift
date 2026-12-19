import Foundation

/// Asks for one sentence to be split into a plain-language skeleton, then labelled with grammar terms.
public struct SentenceBreakdownRequest: LLMTask, Equatable {
    public var sentence: String

    public init(sentence: String) {
        self.sentence = sentence
    }

    public static let schemaName = "sentence_breakdown"
    public static let temperature: Double? = 0.2

    public static let outputSchema = LLMSchema.object([
        "skeleton": .array(of: .object([
            "role": BreakdownOutput.Role.caseSchema.described("这一块用大白话回答的问题"),
            "term": BreakdownOutput.Term.caseSchema.described("这一块的语法名称"),
            "text": .string.described("这一块的原文：原句里逐字连续的一段，不改大小写、空格和标点"),
        ])),
        "pattern": BreakdownOutput.Pattern.caseSchema.described("整句主干属于哪种句型"),
        "modifiers": .array(of: .object([
            "kind": BreakdownOutput.ModifierKind.caseSchema,
            "text": .string.described("修饰成分的原文"),
            "modifies": .string.described("它所修饰的词或词组的原文"),
        ])).described("修饰关系，没有就给空数组"),
        "tense": BreakdownOutput.Tense.caseSchema,
        "voice": BreakdownOutput.Voice.caseSchema,
        "translation": .string.described("通顺的中文翻译"),
        "explanation": .string.described("大白话讲解，术语第一次出现时带括号解释"),
        "tips": .array(of: .object([
            "title": .string,
            "body": .string,
        ])).described("0 到 3 条小提示：固定搭配、用法提醒、更口语化的说法"),
    ])

    private static let instructions = """
    任务：把下面这个英文句子拆开，讲给零基础的学习者听。
    skeleton 是“大白话骨架”：按原文顺序把整句切成连续的几块，像积木一样首尾相接、盖住整句，一块都不能漏。
    - text：这一块的原文，逐字照抄，大小写、空格、标点都不改；块与块之间不能跳过任何词。
    - role：这一块回答的是哪个问题，只能是 谁 / 做了什么 / 对谁或什么 / 在什么情况下 / 其他。
    - term：这一块的语法名称，只能是 主语 / 谓语 / 宾语 / 表语 / 状语 / 定语 / 补语 / 从句。
    pattern 是整句主干属于五种基本句型里的哪一种：主谓 / 主谓宾 / 主谓表 / 主谓双宾 / 主谓宾补。
    modifiers 是修饰关系：kind 只能是 定语 / 状语 / 从句；text 是修饰成分的原文；modifies 是它所修饰的词或词组的原文，两者都必须是原句里逐字出现的片段。没有修饰成分就给空数组。
    tense 是这句的时态，voice 是主动或被动。
    translation 是通顺的中文翻译。
    explanation 先用大白话讲这句话“谁、做了什么、对谁或什么、在什么情况下”，再讲为什么是这种句型，以及时态和语态在这句里说明了什么。每个术语第一次出现都要带括号里的大白话解释。150 字以内。
    tips 是 0 到 3 条小提示，每条一个 title 和一句 body，讲固定搭配、用法提醒或更口语化的说法。没有就给空数组。
    """

    public var messages: [LLMMessage] {
        [Prompt.system(Self.instructions), .user("<sentence>\n\(sentence)\n</sentence>")]
    }

    public func validate(_ output: BreakdownOutput) throws -> BreakdownOutput {
        var output = output
        switch output.layingSkeleton(over: sentence) {
        case .failure(let error):
            throw error
        case .success(let laid):
            output.skeleton = laid
        }
        output.translation = try TextMatching.required(output.translation, field: "翻译")
        output.modifiers = output.modifiers.compactMap { modifier in
            let text = TextMatching.trimmed(modifier.text)
            let modifies = TextMatching.trimmed(modifier.modifies)
            guard !text.isEmpty, !modifies.isEmpty,
                  sentence.range(of: text) != nil, sentence.range(of: modifies) != nil else { return nil }
            return .init(kind: modifier.kind, text: text, modifies: modifies)
        }
        output.tips = output.tips.compactMap { tip in
            let title = tip.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = tip.body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !body.isEmpty else { return nil }
            return .init(title: title, body: body)
        }
        return output
    }
}

/// A checked sentence breakdown. After `validate`, every `text` is an exact substring of the sentence.
public struct BreakdownOutput: Codable, Sendable, Equatable {
    /// The plain-language question a skeleton chunk answers.
    public enum Role: String, Codable, Sendable, CaseIterable {
        case who = "谁"
        case action = "做了什么"
        case target = "对谁或什么"
        case circumstance = "在什么情况下"
        case other = "其他"
    }

    /// The grammar name of a skeleton chunk.
    public enum Term: String, Codable, Sendable, CaseIterable {
        case subject = "主语"
        case predicate = "谓语"
        case object = "宾语"
        case predicative = "表语"
        case adverbial = "状语"
        case attributive = "定语"
        case complement = "补语"
        case clause = "从句"
    }

    /// The five basic sentence patterns.
    public enum Pattern: String, Codable, Sendable, CaseIterable {
        case subjectPredicate = "主谓"
        case subjectVerbObject = "主谓宾"
        case subjectPredicative = "主谓表"
        case subjectVerbDoubleObject = "主谓双宾"
        case subjectVerbObjectComplement = "主谓宾补"
    }

    public enum ModifierKind: String, Codable, Sendable, CaseIterable {
        case attributive = "定语"
        case adverbial = "状语"
        case clause = "从句"
    }

    public enum Tense: String, Codable, Sendable, CaseIterable {
        case simplePresent = "一般现在时"
        case simplePast = "一般过去时"
        case simpleFuture = "一般将来时"
        case pastFuture = "过去将来时"
        case presentContinuous = "现在进行时"
        case pastContinuous = "过去进行时"
        case futureContinuous = "将来进行时"
        case presentPerfect = "现在完成时"
        case pastPerfect = "过去完成时"
        case futurePerfect = "将来完成时"
        case presentPerfectContinuous = "现在完成进行时"
        case pastPerfectContinuous = "过去完成进行时"
        /// Imperatives, fragments, and other sentences that carry no time marker.
        case unmarked = "无时态标记"
    }

    public enum Voice: String, Codable, Sendable, CaseIterable {
        case active = "主动"
        case passive = "被动"
    }

    public struct Chunk: Codable, Sendable, Equatable {
        public var role: Role
        public var term: Term
        public var text: String

        public init(role: Role, term: Term, text: String) {
            self.role = role
            self.term = term
            self.text = text
        }
    }

    public struct Modifier: Codable, Sendable, Equatable {
        public var kind: ModifierKind
        public var text: String
        public var modifies: String

        public init(kind: ModifierKind, text: String, modifies: String) {
            self.kind = kind
            self.text = text
            self.modifies = modifies
        }
    }

    public struct Tip: Codable, Sendable, Equatable {
        public var title: String
        public var body: String

        public init(title: String, body: String) {
            self.title = title
            self.body = body
        }
    }

    public var skeleton: [Chunk]
    public var pattern: Pattern
    public var modifiers: [Modifier]
    public var tense: Tense
    public var voice: Voice
    public var translation: String
    public var explanation: String
    public var tips: [Tip]

    public init(
        skeleton: [Chunk],
        pattern: Pattern,
        modifiers: [Modifier],
        tense: Tense,
        voice: Voice,
        translation: String,
        explanation: String,
        tips: [Tip]
    ) {
        self.skeleton = skeleton
        self.pattern = pattern
        self.modifiers = modifiers
        self.tense = tense
        self.voice = voice
        self.translation = translation
        self.explanation = explanation
        self.tips = tips
    }

    /// Lays the skeleton over `sentence` in order without gaps. Chunk texts come back copied from the sentence's own
    /// characters, so highlighting can always find them. A failure carries the reason.
    func layingSkeleton(over sentence: String) -> Result<[Chunk], LLMError> {
        guard !skeleton.isEmpty else { return .failure(.rejectedByValidation("骨架是空的")) }
        var cursor = sentence.startIndex
        var laid: [Chunk] = []
        for chunk in skeleton {
            let core = TextMatching.trimmed(chunk.text)
            guard !core.isEmpty else { return .failure(.rejectedByValidation("骨架里有一块是空的")) }
            guard let found = sentence.range(of: core, range: cursor..<sentence.endIndex) else {
                return .failure(.rejectedByValidation("“\(chunk.text)”不是原句里按顺序出现的一段原文"))
            }
            let skipped = sentence[cursor..<found.lowerBound]
            if skipped.contains(where: TextMatching.isContent) {
                return .failure(.rejectedByValidation("原句里的“\(skipped)”没有分到任何一块"))
            }
            laid.append(.init(role: chunk.role, term: chunk.term, text: String(sentence[found])))
            cursor = found.upperBound
        }
        let tail = sentence[cursor..<sentence.endIndex]
        if tail.contains(where: TextMatching.isContent) {
            return .failure(.rejectedByValidation("原句里的“\(tail)”没有分到任何一块"))
        }
        return .success(laid)
    }

    /// The skeleton and verdicts as labelled lines, used to ground a follow-up question.
    var digest: String {
        var lines = skeleton.map { "- \($0.role.rawValue)（\($0.term.rawValue)）：\($0.text)" }
        lines.append("- 句型：\(pattern.rawValue)；时态：\(tense.rawValue)；语态：\(voice.rawValue)")
        if !modifiers.isEmpty {
            let pairs = modifiers.map { "\($0.kind.rawValue) \($0.text) 修饰 \($0.modifies)" }
            lines.append("- 修饰：" + pairs.joined(separator: "；"))
        }
        lines.append("- 翻译：\(translation)")
        lines.append("- 讲解：\(explanation)")
        return lines.joined(separator: "\n")
    }
}
