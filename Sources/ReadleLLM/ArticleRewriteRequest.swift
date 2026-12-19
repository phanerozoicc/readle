import Foundation

/// Asks for a whole article to be rewritten at the learner's current level while keeping every fact.
///
/// The whole article leaves the machine, so the app runs this only after the learner confirms the rewrite.
public struct ArticleRewriteRequest: LLMTask, Equatable {
    /// The learner's stage on the reading path (PRD §11.2).
    public enum Level: String, Codable, Sendable, CaseIterable {
        case skeleton = "骨架期"
        case daily = "日常期"
        case story = "故事期"
        case independent = "独立期"
        case authentic = "真实期"

        var briefing: String {
            switch self {
            case .skeleton:
                "词汇量约 500 词。只用最常见的基础词。句子要短，以“谁 + 做了什么（+ 对谁或什么）”和 be 动词为主，时态基本只用一般现在时和一般过去时。"
            case .daily:
                "词汇量约 1000 词。可以用一般过去时、将来时、can/should、比较级和常见介词。句子要短，少用从句。"
            case .story:
                "词汇量约 1800 词。可以用现在完成时、简单的被动语态、定语从句和条件句。句子不要太长。"
            case .independent:
                "词汇量约 2800 词。可以用非谓语、状语从句和间接引语，但句子仍然要清楚易读。"
            case .authentic:
                "词汇量 2800 词以上。只需要缩短长句、解释专业词，不必刻意简化用词。"
            }
        }
    }

    /// Which words the rewrite may use.
    public enum VocabularyLimit: Sendable, Equatable {
        /// Only these words, besides names and the words to keep.
        case allowedWords([String])
        /// Only words within this frequency rank, besides names, domain words of the article, and the words to keep.
        case frequencyCeiling(rank: Int)

        var briefing: String {
            switch self {
            case .allowedWords(let words):
                "只能使用下面词表里的词（专有名词和必须保留的词除外）。\n词表：" + words.sorted().joined(separator: ", ")
            case .frequencyCeiling(let rank):
                "除专有名词、必须保留的词和原文出现过的领域词外，只用词频排名前 \(rank) 以内的高频词。"
            }
        }
    }

    public var article: String
    public var level: Level
    public var vocabulary: VocabularyLimit
    /// Words worth learning from the original. They have to appear in the rewrite unchanged (PRD §12.3).
    public var wordsToKeep: [String]

    public init(article: String, level: Level, vocabulary: VocabularyLimit, wordsToKeep: [String]) {
        self.article = article
        self.level = level
        self.vocabulary = vocabulary
        self.wordsToKeep = wordsToKeep
    }

    public static let schemaName = "article_rewrite"
    public static let temperature: Double? = 0.3

    public static let outputSchema = LLMSchema.object([
        "paragraphs": .array(of: .string).described("改写后的英文段落，每项一个段落，不带 Markdown 和编号"),
        "changes": .array(of: .object([
            "original": .string.described("原文里逐字出现的词或短语"),
            "replacement": .string.described("改写稿里替换它的说法"),
        ])).described("最重要的 5 到 15 处替换"),
        "preservedFacts": .array(of: .string).described("改写稿保留的事实要点，简体中文，每条一句，至少 3 条"),
    ])

    private static let instructions = """
    任务：把下面这篇英文文章改写到学习者当前的难度。只降低难度，不改变事实。
    改写规则：
    - 人名、地名、机构名、数字、日期、时间、计量单位、因果关系原样保留；数字仍然写成阿拉伯数字。
    - 原文没有说明的信息不补写、不猜测，不加入原文没有的观点和细节；必须提到时，写明原文没有说明。原文说“可能”的，不要写成“一定”。
    - 按原文的段落顺序改写，意思和段落大致对应。
    - 句子要短，一句只说一件事，先说谁，再说做了什么。
    - “必须原样保留的词”要在改写稿里原样出现，拼写不变。
    - 遵守下面的目标级别和词汇限制。
    输出字段：
    - paragraphs：改写后的英文段落，每项是一个段落的纯文本，不带 Markdown 和编号。
    - changes：最重要的替换，列 5 到 15 条。original 是原文里逐字出现的词或短语，replacement 是改写稿里替换它的说法。
    - preservedFacts：改写稿保留的事实要点，用简体中文，每条一句，例如谁做了什么、数量是多少、结果怎样。至少 3 条。
    """

    public var messages: [LLMMessage] {
        var brief = "目标级别：\(level.rawValue)。\(level.briefing)\n词汇限制：\(vocabulary.briefing)"
        if !wordsToKeep.isEmpty {
            brief += "\n必须原样保留的词：" + wordsToKeep.joined(separator: ", ")
        }
        brief += "\n<article>\n\(article)\n</article>"
        return [Prompt.system(Self.instructions), .user(brief)]
    }

    public func validate(_ output: RewriteOutput) throws -> RewriteOutput {
        var output = output
        output.paragraphs = output.paragraphs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !output.paragraphs.isEmpty else {
            throw LLMError.rejectedByValidation("改写稿是空的")
        }
        let rewrite = output.paragraphs.joined(separator: "\n")

        let missingWords = wordsToKeep.filter { TextMatching.wholePhraseRanges(of: $0, in: rewrite).isEmpty }
        guard missingWords.isEmpty else {
            throw LLMError.rejectedByValidation("改写稿里没有保留必须保留的词：\(missingWords.joined(separator: "、"))")
        }
        let missingNumbers = TextMatching.numbers(in: article).subtracting(TextMatching.numbers(in: rewrite)).sorted()
        guard missingNumbers.isEmpty else {
            throw LLMError.rejectedByValidation("改写稿改动了原文里的数字：\(missingNumbers.joined(separator: "、"))")
        }
        output.preservedFacts = output.preservedFacts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !output.preservedFacts.isEmpty else {
            throw LLMError.rejectedByValidation("没有列出保留的事实要点")
        }

        output.changes = output.changes.compactMap { change in
            let original = TextMatching.trimmed(change.original)
            let replacement = TextMatching.trimmed(change.replacement)
            guard !original.isEmpty, original != replacement,
                  article.range(of: original) != nil, rewrite.range(of: replacement) != nil else { return nil }
            return .init(original: original, replacement: replacement)
        }
        return output
    }
}

/// A checked rewrite. Every kept `changes` entry quotes the original article and the rewrite verbatim.
public struct RewriteOutput: Codable, Sendable, Equatable {
    public struct Change: Codable, Sendable, Equatable {
        public var original: String
        public var replacement: String

        public init(original: String, replacement: String) {
            self.original = original
            self.replacement = replacement
        }
    }

    public var paragraphs: [String]
    public var changes: [Change]
    public var preservedFacts: [String]

    public init(paragraphs: [String], changes: [Change], preservedFacts: [String]) {
        self.paragraphs = paragraphs
        self.changes = changes
        self.preservedFacts = preservedFacts
    }
}
