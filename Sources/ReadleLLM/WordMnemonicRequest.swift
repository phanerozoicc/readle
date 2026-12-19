import Foundation

/// Asks for a memory aid for one word as it is used in one sentence.
public struct WordMnemonicRequest: LLMTask, Equatable {
    public var lemma: String
    /// Glosses copied from the dictionary. `MnemonicOutput.senseInContext` has to be one of them, so this is not empty.
    public var senses: [String]
    public var contextSentence: String

    public init(lemma: String, senses: [String], contextSentence: String) {
        self.lemma = lemma
        self.senses = senses
        self.contextSentence = contextSentence
    }

    public static let schemaName = "word_mnemonic"
    public static let temperature: Double? = 0.7

    public static let outputSchema = LLMSchema.object([
        "senseInContext": .string.described("这个词在原句里的意思：逐字照抄一条词典义项"),
        "tip": .string.described("记忆技巧：好记的联想或画面，不是词源"),
        "etymology": LLMSchema.object([
            "text": .string,
            "isCertain": .boolean.described("是否完全确定这是真实词源"),
        ]).nullable().described("真实词源；不确定就给 null"),
        "roots": .array(of: .object([
            "part": .string.described("单词里的片段，前缀和后缀带连字符"),
            "meaning": .string.described("这部分的意思，简体中文"),
        ])).described("真实的构词拆分，从左到右拼起来正好是单词原形；没有就给空数组"),
        "related": .array(of: .string).described("2 到 3 个同根词或同族词，只写英文单词"),
    ])

    private static let instructions = """
    任务：为下面这个单词写助记，并选出它在原句里的意思。
    - senseInContext：这个词在原句里的意思。必须从给出的词典义项里原样照抄一条，一个字都不能改。
    - tip：一到两句好记的联想或画面，帮学习者记住这个词和它在原句里的意思。这是“记忆技巧”，不是词的来历，不要把谐音或联想说成词源。可以举一个简单的英文例子并配中文说明。
    - etymology：真实词源。只有完全确定时才写，并把 isCertain 设为 true；只要有一点不确定，就把 etymology 设为 null。不要为了好记而编造词源。
    - roots：真实的构词拆分。part 是单词里的片段，前缀和后缀要带连字符（如 con-、-ion），meaning 是简体中文含义。从左到右把 part 拼起来必须正好是单词原形；没有可靠的拆分就给空数组。
    - related：2 到 3 个同根词或同族词，只写英文单词。没有就给空数组。
    """

    public var messages: [LLMMessage] {
        let glosses = senses.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return [
            Prompt.system(Self.instructions),
            .user("""
            单词原形：\(lemma)
            词典义项（senseInContext 只能从其中逐字照抄一条）：
            \(glosses)
            <context>
            \(contextSentence)
            </context>
            """),
        ]
    }

    public func validate(_ output: MnemonicOutput) throws -> MnemonicOutput {
        let chosen = output.senseInContext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sense = senses.first(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == chosen }) else {
            throw LLMError.rejectedByValidation("义项“\(chosen)”不在词典给出的义项里")
        }
        var output = output
        output.senseInContext = sense
        output.tip = try TextMatching.required(output.tip, field: "记忆技巧")
        if let etymology = output.etymology,
           !etymology.isCertain || etymology.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            output.etymology = nil
        }
        output.roots = spellsLemma(output.roots) ? trimmed(output.roots) : []
        var seen = Set<String>()
        output.related = output.related.compactMap { word in
            let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty, word.lowercased() != lemma.lowercased(), seen.insert(word.lowercased()).inserted else {
                return nil
            }
            return word
        }
        return output
    }

    /// Whether the roots, read left to right, spell exactly the lemma with no blank meaning.
    private func spellsLemma(_ roots: [MnemonicOutput.Root]) -> Bool {
        guard roots.count >= 2 else { return false }
        let affixEdges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-‐‑–—"))
        let spelled = roots.map { $0.part.trimmingCharacters(in: affixEdges).lowercased() }.joined()
        return spelled == lemma.lowercased()
            && roots.allSatisfy { !$0.meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func trimmed(_ roots: [MnemonicOutput.Root]) -> [MnemonicOutput.Root] {
        roots.map { .init(part: $0.part.trimmingCharacters(in: .whitespaces), meaning: $0.meaning.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}

/// A checked memory aid. `etymology` is nil unless the model was certain, so it is only ever shown as real etymology.
public struct MnemonicOutput: Codable, Sendable, Equatable {
    public struct Etymology: Codable, Sendable, Equatable {
        public var text: String
        public var isCertain: Bool

        public init(text: String, isCertain: Bool) {
            self.text = text
            self.isCertain = isCertain
        }
    }

    public struct Root: Codable, Sendable, Equatable {
        public var part: String
        public var meaning: String

        public init(part: String, meaning: String) {
            self.part = part
            self.meaning = meaning
        }
    }

    /// The dictionary gloss that fits the context, verbatim.
    public var senseInContext: String
    /// A memory technique. Never a word origin.
    public var tip: String
    public var etymology: Etymology?
    /// Empty unless the parts spell the lemma exactly.
    public var roots: [Root]
    public var related: [String]

    public init(senseInContext: String, tip: String, etymology: Etymology?, roots: [Root], related: [String]) {
        self.senseInContext = senseInContext
        self.tip = tip
        self.etymology = etymology
        self.roots = roots
        self.related = related
    }
}
