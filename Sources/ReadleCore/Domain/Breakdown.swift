import Foundation

/// The plain-language block a chunk of the sentence belongs to.
public enum SkeletonRole: String, Codable, Sendable, CaseIterable, Hashable {
    case who
    case doesWhat
    case toWhat
    case circumstance

    public var name: String {
        switch self {
        case .who: "谁"
        case .doesWhat: "做了什么"
        case .toWhat: "对谁或什么"
        case .circumstance: "在什么情况下"
        }
    }
}

/// The grammar label shown in small text under a chunk.
public enum GrammarTerm: String, Codable, Sendable, CaseIterable, Hashable {
    case subject
    case predicate
    case object
    case indirectObject
    case predicative
    case objectComplement
    case adverbial

    public var name: String {
        switch self {
        case .subject: "主语"
        case .predicate: "谓语"
        case .object: "宾语"
        case .indirectObject: "间接宾语"
        case .predicative: "表语"
        case .objectComplement: "宾语补足语"
        case .adverbial: "状语"
        }
    }

    public var role: SkeletonRole {
        switch self {
        case .subject: .who
        case .predicate: .doesWhat
        case .object, .indirectObject, .predicative, .objectComplement: .toWhat
        case .adverbial: .circumstance
        }
    }
}

public struct SkeletonChunk: Codable, Sendable, Equatable, Hashable {
    /// The specific question this chunk answers, e.g. "吞下什么".
    public var label: String
    public var term: GrammarTerm
    /// Verbatim text from the sentence.
    public var text: String
    /// Chinese meaning of this chunk.
    public var gloss: String?

    public var role: SkeletonRole { term.role }

    public init(label: String, term: GrammarTerm, text: String, gloss: String?) {
        self.label = label
        self.term = term
        self.text = text
        self.gloss = gloss
    }
}

/// The five basic sentence patterns.
public enum SentencePattern: String, Codable, Sendable, CaseIterable, Hashable {
    case sv
    case svo
    case svp
    case svoo
    case svoc

    public var name: String {
        switch self {
        case .sv: "主谓"
        case .svo: "主谓宾"
        case .svp: "主系表"
        case .svoo: "主谓双宾"
        case .svoc: "主谓宾补"
        }
    }
}

public enum ModifierKind: String, Codable, Sendable, CaseIterable, Hashable {
    case attributive
    case adverbial
    case attributiveClause
    case adverbialClause
    case nounClause
    case conditionalClause

    public var name: String {
        switch self {
        case .attributive: "定语"
        case .adverbial: "状语"
        case .attributiveClause: "定语从句"
        case .adverbialClause: "状语从句"
        case .nounClause: "宾语从句"
        case .conditionalClause: "条件从句"
        }
    }

    /// Grammar map node lit when this modifier has been broken down.
    public var grammarNodeID: String? {
        switch self {
        case .attributive, .adverbial: nil
        case .attributiveClause: "clause.attributive"
        case .adverbialClause: "clause.adverbial"
        case .nounClause: "clause.noun"
        case .conditionalClause: "clause.conditional"
        }
    }
}

/// Something that modifies a chunk of the skeleton.
public struct Modifier: Codable, Sendable, Equatable, Hashable {
    public var kind: ModifierKind
    /// Verbatim text from the sentence.
    public var text: String
    /// Text of the chunk it attaches to.
    public var modifies: String
    public var gloss: String?

    public init(kind: ModifierKind, text: String, modifies: String, gloss: String?) {
        self.kind = kind
        self.text = text
        self.modifies = modifies
        self.gloss = gloss
    }
}

public enum Tense: String, Codable, Sendable, CaseIterable, Hashable {
    case simplePresent
    case presentContinuous
    case presentPerfect
    case presentPerfectContinuous
    case simplePast
    case pastContinuous
    case pastPerfect
    case pastPerfectContinuous
    case futureSimple
    case futureContinuous
    case futurePerfect
    case futurePerfectContinuous

    public var name: String {
        switch self {
        case .simplePresent: "一般现在时"
        case .presentContinuous: "现在进行时"
        case .presentPerfect: "现在完成时"
        case .presentPerfectContinuous: "现在完成进行时"
        case .simplePast: "一般过去时"
        case .pastContinuous: "过去进行时"
        case .pastPerfect: "过去完成时"
        case .pastPerfectContinuous: "过去完成进行时"
        case .futureSimple: "一般将来时"
        case .futureContinuous: "将来进行时"
        case .futurePerfect: "将来完成时"
        case .futurePerfectContinuous: "将来完成进行时"
        }
    }
}

public enum Voice: String, Codable, Sendable, CaseIterable, Hashable {
    case active
    case passive

    public var name: String {
        switch self {
        case .active: "主动"
        case .passive: "被动"
        }
    }
}

public enum BreakdownFeedback: Int, Codable, Sendable, CaseIterable, Hashable {
    case unset
    case correct
    case wrong
}

/// One sentence's explanation. An empty `skeleton` means validation failed and only the translation is shown.
public struct SentenceBreakdown: Codable, Sendable, Equatable, Hashable, Identifiable {
    public internal(set) var id: Int64 = 0
    public var sentence: String
    public var skeleton: [SkeletonChunk]
    public var pattern: SentencePattern?
    /// Why the sentence has this pattern.
    public var patternExplanation: String
    public var modifiers: [Modifier]
    public var tense: Tense?
    public var voice: Voice
    /// One plain sentence covering "did it happen" and "active or passive".
    public var tenseVoiceExplanation: String
    public var translation: String
    /// Plain summary: who did what to whom.
    public var explanation: String
    public var tips: [String]
    public var modelTag: String
    public internal(set) var feedback: BreakdownFeedback = .unset
    public internal(set) var createdAt: Date = Date()

    public init(
        sentence: String,
        skeleton: [SkeletonChunk],
        pattern: SentencePattern?,
        patternExplanation: String,
        modifiers: [Modifier],
        tense: Tense?,
        voice: Voice,
        tenseVoiceExplanation: String,
        translation: String,
        explanation: String,
        tips: [String],
        modelTag: String
    ) {
        self.sentence = sentence
        self.skeleton = skeleton
        self.pattern = pattern
        self.patternExplanation = patternExplanation
        self.modifiers = modifiers
        self.tense = tense
        self.voice = voice
        self.tenseVoiceExplanation = tenseVoiceExplanation
        self.translation = translation
        self.explanation = explanation
        self.tips = tips
        self.modelTag = modelTag
    }

    public var showsSkeleton: Bool { !skeleton.isEmpty }

    /// Grammar map nodes this sentence lights up.
    public var grammarNodeIDs: [String] {
        var ids = Set<String>()
        if let pattern { ids.insert("skeleton.\(pattern.rawValue)") }
        if let tense { ids.insert("tense.\(tense.rawValue)") }
        if voice == .passive { ids.insert("specialPattern.passive") }
        for modifier in modifiers {
            if let nodeID = modifier.kind.grammarNodeID { ids.insert(nodeID) }
        }
        return ids.filter { GrammarMap.node(id: $0) != nil }.sorted()
    }
}

/// A layer of the grammar map.
public enum GrammarLayer: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case skeleton
    case partsOfSpeech
    case tense
    case clause
    case nonFinite
    case specialPattern

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .skeleton: "句子骨架"
        case .partsOfSpeech: "词性"
        case .tense: "时态"
        case .clause: "从句"
        case .nonFinite: "非谓语"
        case .specialPattern: "特殊句式"
        }
    }
}

/// One knowledge point on the grammar map.
public struct GrammarNode: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// Stable id such as "skeleton.svo"; `SentenceBreakdown.grammarNodeIDs` refers to it.
    public var id: String
    public var layer: GrammarLayer
    public var name: String
    /// Position within the layer.
    public var order: Int
}

/// The grammar map: six layers in path order, three to six nodes each.
public enum GrammarMap {
    public static let nodes: [GrammarNode] = {
        var result: [GrammarNode] = []
        for layer in GrammarLayer.allCases {
            for (order, (suffix, name)) in catalog[layer]!.enumerated() {
                result.append(GrammarNode(id: "\(layer.rawValue).\(suffix)", layer: layer, name: name, order: order))
            }
        }
        return result
    }()

    private static let catalog: [GrammarLayer: [(String, String)]] = [
        .skeleton: [("sv", "主谓"), ("svo", "主谓宾"), ("svp", "主系表"), ("svoo", "主谓双宾"), ("svoc", "主谓宾补")],
        .partsOfSpeech: [("noun", "名词"), ("verb", "动词"), ("pronoun", "代词"), ("adjective", "形容词"), ("adverb", "副词"), ("preposition", "介词")],
        .tense: [("simplePresent", "一般现在时"), ("presentContinuous", "现在进行时"), ("simplePast", "一般过去时"), ("futureSimple", "一般将来时"), ("presentPerfect", "现在完成时")],
        .clause: [("attributive", "定语从句"), ("adverbial", "状语从句"), ("noun", "宾语从句"), ("conditional", "条件从句")],
        .nonFinite: [("infinitive", "不定式"), ("gerund", "动名词"), ("participle", "分词")],
        .specialPattern: [("question", "疑问句"), ("negative", "否定句"), ("modal", "情态动词"), ("comparative", "比较级"), ("passive", "被动语态"), ("parallel", "并列句")],
    ]

    public static func node(id: String) -> GrammarNode? {
        nodes.first { $0.id == id }
    }

    public static func nodes(in layer: GrammarLayer) -> [GrammarNode] {
        nodes.filter { $0.layer == layer }
    }
}

/// How far the user has got with a node. Only moves forward.
public enum GrammarProgressState: Int, Codable, Sendable, CaseIterable, Identifiable, Comparable, Hashable {
    case untouched
    case seen
    case brokenDown
    case practiced

    public var id: Int { rawValue }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var name: String {
        switch self {
        case .untouched: "未接触"
        case .seen: "在文章里见过"
        case .brokenDown: "拆解过"
        case .practiced: "练习通过"
        }
    }
}

public struct GrammarProgress: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { nodeID }
    public var nodeID: String
    public var state: GrammarProgressState
    /// When the state last moved forward.
    public var updatedAt: Date
}
