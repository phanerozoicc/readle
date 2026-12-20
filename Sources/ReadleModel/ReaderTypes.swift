import Foundation
import ReadleCore
import ReadleDictionary

/// What the reader has selected.
public enum ReaderSelection: Sendable, Equatable {
    case token(Int)
    case phrase(Range<Int>)
    case sentence(Int)

    /// The token indices a word or phrase selection covers.
    public var tokenRange: Range<Int>? {
        switch self {
        case .token(let index): index..<index + 1
        case .phrase(let range): range
        case .sentence: nil
        }
    }

    public var sentenceIndex: Int? {
        if case .sentence(let index) = self {
            index
        } else {
            nil
        }
    }
}

/// The two views of the inspector, as in PRD §16.5.
public enum InspectorTab: String, Sendable, CaseIterable, Identifiable {
    case word
    case sentence

    public var id: String { rawValue }

    public var name: String {
        self == .word ? "词汇" : "句子"
    }
}

/// What the speech service is doing for the reader.
public struct ListeningState: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case idle, speaking, paused
    }

    public enum Scope: Sendable, Equatable {
        case article
        case sentence(Int)
        case word
        case dictation
        case review
    }

    public let phase: Phase
    public let scope: Scope
    /// The sentence being spoken, when the article is loaded.
    public let sentenceIndex: Int?
    /// UTF-16 range in the article text being spoken right now; only for the `.article` scope.
    public let spokenRange: Range<Int>?

    public static let idle = ListeningState(phase: .idle, scope: .article, sentenceIndex: nil, spokenRange: nil)

    public var isPlaying: Bool { phase == .speaking }
}

/// One word of a phrase, with its own dictionary gloss.
public struct WordGloss: Sendable, Equatable, Identifiable {
    public let id: Int
    public let surface: String
    public let headword: String
    public let meaning: String?
}

/// The dictionary phrase that covers the selection, or the selection itself when the dictionary has no entry for it.
public struct PhraseCard: Sendable, Equatable {
    public let tokenRange: Range<Int>
    /// As written in the article.
    public let phrase: String
    /// The dictionary headword, such as `give up`, or the selection text when the dictionary lacks it.
    public let headword: String
    /// `gave up` was found through its base form `give up`.
    public let isInflected: Bool
    public let primarySenses: [String]
    public let otherSenses: [String]
    public let wordGlosses: [WordGloss]
    public let isInReview: Bool
    public let isDictionaryPhrase: Bool
}

/// The memory texts stored for a word: a hook and, when the model was certain, the real origin.
public struct MemoryAid: Sendable, Equatable {
    public let tip: Mnemonic?
    public let etymology: Mnemonic?

    public static let tipNote = "记忆联想，不是词源解释"
}

/// Everything the word card shows for one token.
public struct WordCard: Sendable, Equatable {
    public let tokenIndex: Int
    /// The clicked text, such as `went`.
    public let surface: String
    /// The base word, such as `go`.
    public let headword: String
    /// Such as 这是 go 的过去式.
    public let inflectionNote: String?
    public let phonetic: String?
    /// As tagged in this sentence; nil for punctuation-like tokens.
    public let partOfSpeech: PartOfSpeech?
    public let partOfSpeechName: String?
    /// 大白话说明, such as 动词，就是表示动作的词.
    public let partOfSpeechExplanation: String?
    /// One or two senses of this sentence's part of speech.
    public let primarySenses: [String]
    /// Every other sense, folded, such as `n. 去, 尝试`.
    public let otherSenses: [String]
    /// Inflected forms of the headword.
    public let forms: [WordForm]
    public let frequencyRank: Int?
    public let state: WordState
    public let contextSentence: String
    /// The cached translation of that sentence, when one exists.
    public let contextTranslation: String?
    public let memoryAid: MemoryAid?
    public let isUnknownToDictionary: Bool

    public var isInReview: Bool { state == .reviewing }
}

/// What the word card is acting on: the phrase or the single word.
public enum ActiveWordCard: Sendable, Equatable {
    case phrase(PhraseCard)
    case word(WordCard)

    /// The review card key.
    public var key: String {
        switch self {
        case .phrase(let card): card.headword.lowercased()
        case .word(let card): card.headword
        }
    }

    public var isInReview: Bool {
        switch self {
        case .phrase(let card): card.isInReview
        case .word(let card): card.isInReview
        }
    }
}

/// The inspector's word view: a phrase when one covers the selection, always the single word beside it.
public struct WordPanel: Sendable, Equatable {
    public let phrase: PhraseCard?
    public let word: WordCard
    public internal(set) var showsPhrase: Bool

    public var active: ActiveWordCard {
        if showsPhrase, let phrase {
            .phrase(phrase)
        } else {
            .word(word)
        }
    }
}

public struct FollowUp: Sendable, Equatable, Identifiable {
    public let id: Int
    public let question: String
    /// Nil until the model answered.
    public internal(set) var answer: String?
    /// Why there is no answer, in Chinese.
    public internal(set) var failure: String?
}

public enum SentencePanelStatus: Sendable, Equatable {
    case loading
    case ready
    /// Only a translation could be trusted; the skeleton could not.
    case translationOnly
    case failed(String)
    /// No model is configured, so only the dictionary is available.
    case unavailable
}

/// The inspector's sentence view.
public struct SentencePanel: Sendable, Equatable {
    public let sentenceIndex: Int
    public let sentence: String
    public internal(set) var status: SentencePanelStatus
    public internal(set) var breakdown: SentenceBreakdown?
    public internal(set) var followUps: [FollowUp]
    public internal(set) var isAsking: Bool
    public internal(set) var isRegenerating: Bool
}

/// The two senses shown on top of a card and the rest, folded by part of speech.
enum SenseFormatting {
    static func split(_ groups: [PosGroup]) -> (primary: [String], others: [String]) {
        let flat = groups.flatMap { group in group.senses.map { (label: group.title, sense: $0) } }
        var others: [String] = []
        var label: String?
        var buffer: [String] = []
        func flush() {
            if let label, !buffer.isEmpty {
                others.append((label.isEmpty ? "" : label + " ") + buffer.joined(separator: ", "))
            }
            buffer = []
        }
        for item in flat.dropFirst(2) {
            if item.label != label {
                flush()
                label = item.label
            }
            buffer.append(item.sense)
        }
        flush()
        return (Array(flat.prefix(2).map(\.sense)), others)
    }

    /// Sense groups from Core's flat senses, keeping their order.
    static func groups(_ senses: [DictionarySense]) -> [PosGroup] {
        var groups: [PosGroup] = []
        for sense in senses {
            let label = sense.partOfSpeech ?? ""
            if let last = groups.indices.last, groups[last].label == label {
                groups[last].senses.append(sense.meaning)
            } else {
                groups.append(PosGroup(label: label, senses: [sense.meaning]))
            }
        }
        return groups
    }
}

/// Replaces one word or phrase with `____`.
enum TextBlanking {
    static let blank = "____"

    /// Blanks the first whole-word occurrence of any of `forms`, tried in order, ignoring case.
    static func blank(_ forms: [String], in sentence: String) -> (prompt: String, answer: String)? {
        for form in forms where !form.isEmpty {
            var start = sentence.startIndex
            while let found = sentence.range(of: form, options: .caseInsensitive, range: start..<sentence.endIndex) {
                start = found.upperBound
                let touchesBefore = found.lowerBound > sentence.startIndex
                    && joinsWord(sentence[sentence.index(before: found.lowerBound)])
                let touchesAfter = found.upperBound < sentence.endIndex && joinsWord(sentence[found.upperBound])
                if touchesBefore || touchesAfter {
                    continue
                }
                return (sentence.replacingCharacters(in: found, with: blank), String(sentence[found]))
            }
        }
        return nil
    }

    /// Blanks the UTF-16 `range` of `text`.
    static func blank(_ range: Range<Int>, in text: String) -> String {
        guard let range = Range(NSRange(location: range.lowerBound, length: range.count), in: text) else { return text }
        return text.replacingCharacters(in: range, with: blank)
    }

    private static func joinsWord(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "'" || character == "\u{2019}"
    }
}
