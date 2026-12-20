import NaturalLanguage

/// The part of speech of a token or of one dictionary sense group.
public enum PartOfSpeech: String, Sendable, Hashable, CaseIterable {
    case noun
    case verb
    case adjective
    case adverb
    case pronoun
    case determiner
    case preposition
    case conjunction
    case particle
    case number
    case interjection
    case abbreviation
    case affix
    case punctuation
    case symbol
    case other

    /// 中文名，如“名词”。
    public var name: String {
        switch self {
        case .noun: "名词"
        case .verb: "动词"
        case .adjective: "形容词"
        case .adverb: "副词"
        case .pronoun: "代词"
        case .determiner: "限定词"
        case .preposition: "介词"
        case .conjunction: "连词"
        case .particle: "小品词"
        case .number: "数词"
        case .interjection: "感叹词"
        case .abbreviation: "缩写"
        case .affix: "词缀"
        case .punctuation: "标点"
        case .symbol: "符号"
        case .other: "其他"
        }
    }

    /// 大白话说明，给不懂语法术语的人看。
    public var explanation: String {
        switch self {
        case .noun: "名词，就是表示人、东西、地点或概念的词"
        case .verb: "动词，就是表示动作的词，也可以表示状态，比如 be 动词"
        case .adjective: "形容词，就是描述名词“是什么样的”的词"
        case .adverb: "副词，用来说明怎么做、什么时候、在哪里，常跟在动词后面"
        case .pronoun: "代词，就是用来代替名词的词，比如 I、you、he"
        case .determiner: "限定词，说明“哪一个、多少”的小词，比如 a、the、this"
        case .preposition: "介词，表示位置、时间或关系，比如 in、on、at"
        case .conjunction: "连词，把词或句子连起来，比如 and、but、because"
        case .particle: "小品词，和动词搭配后整体意思会变，比如 give up 里的 up"
        case .number: "数词，就是表示数量或顺序的词"
        case .interjection: "感叹词，表示情绪或语气，比如 oh、wow"
        case .abbreviation: "缩写，是一个较长说法的简短写法"
        case .affix: "词缀，加在词的前面或后面，会改变意思"
        case .punctuation: "标点"
        case .symbol: "符号"
        case .other: "其他"
        }
    }

    /// Whether the token is something a reader can look up or select as a word.
    public var isWord: Bool {
        self != .punctuation && self != .symbol
    }

    /// Whether the part of speech can steer dictionary sense selection.
    var helpsChooseSense: Bool {
        isWord && self != .other
    }

    /// The part of speech an ECDICT sense label stands for, or nil for labels Readle does not know.
    init?(dictionaryLabel label: String) {
        let words = label.split(whereSeparator: { $0 == "&" || $0 == "/" || $0 == " " || $0 == "." }).map(String.init)
        for word in words {
            switch word.lowercased() {
            case "n", "pl": self = .noun
            case "v", "vt", "vi", "aux": self = .verb
            case "a", "adj", "j": self = .adjective
            case "adv": self = .adverb
            case "pron": self = .pronoun
            case "art", "det": self = .determiner
            case "prep": self = .preposition
            case "conj": self = .conjunction
            case "int", "interj": self = .interjection
            case "num": self = .number
            case "abbr": self = .abbreviation
            case "suf", "pref", "prefix", "suffix": self = .affix
            default: continue
            }
            return
        }
        return nil
    }

    init(lexicalClass tag: NLTag, surface: String) {
        switch tag {
        case .noun: self = .noun
        case .verb: self = .verb
        case .adjective: self = .adjective
        case .adverb: self = .adverb
        case .pronoun: self = .pronoun
        case .determiner: self = .determiner
        case .preposition: self = .preposition
        case .conjunction: self = .conjunction
        case .particle: self = .particle
        case .number: self = .number
        case .interjection: self = .interjection
        case .punctuation, .sentenceTerminator, .openQuote, .closeQuote, .openParenthesis, .closeParenthesis, .wordJoiner, .dash:
            self = .punctuation
        case .otherWord: self = surface.contains(where: \.isLetter) ? .other : .symbol
        case .other: self = .symbol
        default: self = .other
        }
    }
}
