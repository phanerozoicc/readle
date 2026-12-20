import Foundation

/// One exam syllabus an ECDICT word is marked with. Raw values are ECDICT tag codes.
public enum ExamLabel: String, Sendable, Hashable, CaseIterable {
    case juniorHigh = "zk"
    case seniorHigh = "gk"
    case cet4
    case cet6
    case postgraduate = "ky"
    case toefl
    case ielts
    case gre

    /// 中文名。
    public var name: String {
        switch self {
        case .juniorHigh: "中考"
        case .seniorHigh: "高考"
        case .cet4: "四级"
        case .cet6: "六级"
        case .postgraduate: "考研"
        case .toefl: "托福"
        case .ielts: "雅思"
        case .gre: "GRE"
        }
    }
}

/// How an inflected word differs from its base word. Raw values are ECDICT exchange codes.
public enum InflectionKind: String, Sendable, Hashable, CaseIterable {
    case past = "p"
    case pastParticiple = "d"
    case presentParticiple = "i"
    case thirdPerson = "3"
    case comparative = "r"
    case superlative = "t"
    case plural = "s"

    /// 中文名。
    public var name: String {
        switch self {
        case .past: "过去式"
        case .pastParticiple: "过去分词"
        case .presentParticiple: "现在分词"
        case .thirdPerson: "第三人称单数"
        case .comparative: "比较级"
        case .superlative: "最高级"
        case .plural: "复数"
        }
    }

    /// The part of speech the word has when it carries this inflection.
    public var partOfSpeech: PartOfSpeech {
        switch self {
        case .past, .pastParticiple, .presentParticiple, .thirdPerson: .verb
        case .comparative, .superlative: .adjective
        case .plural: .noun
        }
    }
}

/// An inflected form listed under a base word, such as went under go.
public struct WordForm: Sendable, Hashable {
    public var kind: InflectionKind
    public var word: String

    public init(kind: InflectionKind, word: String) {
        self.kind = kind
        self.word = word
    }
}

/// The base word an entry is an inflection of, plus every way the entry differs from it.
public struct LemmaReference: Sendable, Hashable {
    public var word: String
    public var kinds: [InflectionKind]

    public init(word: String, kinds: [InflectionKind]) {
        self.word = word
        self.kinds = kinds
    }

    /// The inflection that fits the clicked word's part of speech; falls back to the most common reading.
    public func kind(matching partOfSpeech: PartOfSpeech?) -> InflectionKind? {
        if let partOfSpeech, let match = InflectionKind.allCases.first(where: { kinds.contains($0) && $0.partOfSpeech == partOfSpeech }) {
            return match
        }
        return InflectionKind.allCases.first { kinds.contains($0) }
    }
}

/// The senses of one part of speech, or of one subject area such as [医].
public struct PosGroup: Sendable, Hashable {
    /// The ECDICT abbreviation before the senses, such as "n" or "vt.& vi"; empty for unlabeled senses.
    public var label: String
    /// The subject area inside brackets at the start of the line, such as "医".
    public var domain: String?
    public var senses: [String]
    public var partOfSpeech: PartOfSpeech?

    /// What the card shows next to the senses: "n.", "[医]" or nothing.
    public var title: String {
        if let domain { return "[\(domain)]" }
        return label.isEmpty ? "" : label + "."
    }

    public init(label: String, domain: String? = nil, senses: [String]) {
        self.label = label
        self.domain = domain
        self.senses = senses
        self.partOfSpeech = PartOfSpeech(dictionaryLabel: label)
    }
}

/// One ECDICT headword with everything the word card shows.
public struct DictionaryEntry: Sendable, Hashable {
    /// The headword as the dictionary spells it, so "China" keeps its capital.
    public var word: String
    /// The phonetic transcription without slashes; empty when the dictionary has none.
    public var phonetic: String
    public var groups: [PosGroup]
    /// The raw space-separated tags from the dictionary.
    public var tags: [String]
    /// Ranks in the British National Corpus and in the contemporary corpus; 1 is the most frequent word.
    public var bnc: Int?
    public var frq: Int?
    /// Collins star rating, 0 to 5.
    public var collinsStar: Int
    /// Whether the word belongs to the Oxford 3000 core vocabulary.
    public var isOxfordCore: Bool
    /// Inflected forms the dictionary lists under this headword.
    public var forms: [WordForm]
    /// Set when this headword is itself an inflection of another word.
    public var lemma: LemmaReference?

    public init(
        word: String,
        phonetic: String = "",
        groups: [PosGroup] = [],
        tags: [String] = [],
        bnc: Int? = nil,
        frq: Int? = nil,
        collinsStar: Int = 0,
        isOxfordCore: Bool = false,
        forms: [WordForm] = [],
        lemma: LemmaReference? = nil
    ) {
        self.word = word
        self.phonetic = phonetic
        self.groups = groups
        self.tags = tags
        self.bnc = bnc
        self.frq = frq
        self.collinsStar = collinsStar
        self.isOxfordCore = isOxfordCore
        self.forms = forms
        self.lemma = lemma
    }

    init(word: String, phonetic: String, translation: String, tags: [String], collins: Int, oxford: Int, bnc: Int, frq: Int, exchange: String) {
        let parsed = Self.parse(exchange, of: word)
        self.init(
            word: word,
            phonetic: phonetic,
            groups: Self.parseGroups(translation),
            tags: tags,
            bnc: bnc > 0 ? bnc : nil,
            frq: frq > 0 ? frq : nil,
            collinsStar: collins,
            isOxfordCore: oxford != 0,
            forms: parsed.forms,
            lemma: parsed.lemma
        )
    }

    /// Every part of speech that has senses, in dictionary order.
    public var partsOfSpeech: [PartOfSpeech] {
        var seen: Set<PartOfSpeech> = []
        return groups.compactMap { group in
            guard let part = group.partOfSpeech else { return nil }
            return seen.insert(part).inserted ? part : nil
        }
    }

    /// The exam syllabuses the word belongs to.
    public var examLabels: [ExamLabel] {
        tags.compactMap(ExamLabel.init(rawValue:))
    }

    /// The better of the two corpus ranks, for sorting words from common to rare.
    public var rank: Int? {
        switch (bnc, frq) {
        case let (left?, right?): min(left, right)
        case let (left?, nil): left
        case let (nil, right?): right
        case (nil, nil): nil
        }
    }

    /// The transcription ready to show, such as "/hʊd/".
    public var ipa: String? {
        phonetic.isEmpty ? nil : "/\(phonetic)/"
    }

    /// The first sense of the first part of speech, for lists and review cards.
    public var summary: String? {
        let plain = groups.first { $0.partOfSpeech != nil } ?? groups.first
        return plain?.senses.first
    }

    /// Whether this headword is an inflection of another word, such as went.
    public var isInflection: Bool {
        lemma != nil
    }

    /// The sense groups with the ones matching `partOfSpeech` first, so the card can show the in-context meaning on top.
    public func groups(matching partOfSpeech: PartOfSpeech?) -> [PosGroup] {
        guard let partOfSpeech else { return groups }
        return groups.filter { $0.partOfSpeech == partOfSpeech } + groups.filter { $0.partOfSpeech != partOfSpeech }
    }

    private static func parse(_ exchange: String, of word: String) -> (forms: [WordForm], lemma: LemmaReference?) {
        var forms: [WordForm] = []
        var lemmaWord: String?
        var kinds: [InflectionKind] = []
        for item in exchange.split(separator: "/", omittingEmptySubsequences: true) {
            guard let colon = item.firstIndex(of: ":") else { continue }
            let code = item[item.startIndex..<colon]
            let value = item[item.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch code {
            case "0": lemmaWord = value
            case "1": kinds = value.compactMap { InflectionKind(rawValue: String($0)) }
            default:
                if let kind = InflectionKind(rawValue: String(code)), !value.isEmpty {
                    forms.append(WordForm(kind: kind, word: value))
                }
            }
        }
        if let lemmaWord, !lemmaWord.isEmpty, !kinds.isEmpty, lemmaWord.caseInsensitiveCompare(word) != .orderedSame {
            return (forms, LemmaReference(word: lemmaWord, kinds: kinds))
        }
        return (forms, nil)
    }

    static func parseGroups(_ translation: String) -> [PosGroup] {
        var groups: [PosGroup] = []
        let lines = translation.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for rawLine in lines.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            var label = ""
            var domain: String?
            var body: Substring
            if line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                domain = line[line.index(after: line.startIndex)..<close].trimmingCharacters(in: .whitespaces)
                body = line[line.index(after: close)...]
            } else if let (found, rest) = splitLabel(line) {
                label = found
                body = rest
            } else {
                body = line[...]
            }
            let senses = splitSenses(body)
            guard !senses.isEmpty else { continue }
            if let last = groups.indices.last, groups[last].label == label, groups[last].domain == domain {
                groups[last].senses += senses
            } else {
                groups.append(PosGroup(label: label, domain: domain, senses: senses))
            }
        }
        return groups
    }

    private static func splitLabel(_ line: String) -> (label: String, body: Substring)? {
        var index = line.startIndex
        var endsWithPeriod = false
        while true {
            let lettersStart = index
            while index < line.endIndex, line[index].isASCII, line[index].isLetter {
                index = line.index(after: index)
            }
            guard index > lettersStart else { return nil }
            endsWithPeriod = false
            if index < line.endIndex, line[index] == "." {
                index = line.index(after: index)
                endsWithPeriod = true
            }
            if index == line.endIndex || line[index] == " " { break }
            if line[index] == "&" || line[index] == "/" {
                index = line.index(after: index)
                while index < line.endIndex, line[index] == " " { index = line.index(after: index) }
                continue
            }
            break
        }
        guard endsWithPeriod else { return nil }
        let label = line[line.startIndex..<index].trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return (label, line[index...])
    }

    private static func splitSenses(_ body: Substring) -> [String] {
        let openers: Set<Character> = ["(", "（", "[", "【", "〔", "［"]
        let closers: Set<Character> = [")", "）", "]", "】", "〕", "］"]
        let separators: Set<Character> = [",", "，", ";", "；"]
        var senses: [String] = []
        var depth = 0
        var start = body.startIndex
        var index = body.startIndex
        func flush(upTo end: String.Index) {
            let sense = body[start..<end].trimmingCharacters(in: .whitespaces)
            if !sense.isEmpty { senses.append(sense) }
        }
        while index < body.endIndex {
            let character = body[index]
            if openers.contains(character) {
                depth += 1
            } else if closers.contains(character) {
                depth = max(0, depth - 1)
            } else if depth == 0, separators.contains(character) {
                flush(upTo: index)
                start = body.index(after: index)
            }
            index = body.index(after: index)
        }
        flush(upTo: body.endIndex)
        return senses
    }
}
