import Foundation

// Service seams. ReadleDictionary, ReadleLLM, ReadleSpeech, and ReadleSources implement them;
// ReadleCore only depends on these protocols.

// MARK: - Dictionary

public struct DictionarySense: Codable, Sendable, Equatable, Hashable {
    /// Part of speech as the dictionary writes it, e.g. "v." or "n.".
    public var partOfSpeech: String?
    /// One Chinese meaning.
    public var meaning: String

    public init(partOfSpeech: String?, meaning: String) {
        self.partOfSpeech = partOfSpeech
        self.meaning = meaning
    }
}

public struct WordEntry: Codable, Sendable, Equatable, Hashable {
    public var headword: String
    /// IPA.
    public var phonetic: String?
    public var senses: [DictionarySense]
    /// Lower is more frequent; nil when the dictionary has no rank.
    public var frequencyRank: Int?

    public init(headword: String, phonetic: String?, senses: [DictionarySense], frequencyRank: Int?) {
        self.headword = headword
        self.phonetic = phonetic
        self.senses = senses
        self.frequencyRank = frequencyRank
    }
}

public enum InflectionForm: String, Codable, Sendable, CaseIterable, Hashable {
    case plural
    case past
    case pastParticiple
    case presentParticiple
    case thirdPerson
    case comparative
    case superlative

    public var name: String {
        switch self {
        case .plural: "复数"
        case .past: "过去式"
        case .pastParticiple: "过去分词"
        case .presentParticiple: "现在分词"
        case .thirdPerson: "第三人称单数"
        case .comparative: "比较级"
        case .superlative: "最高级"
        }
    }
}

/// A lookup result for a surface form such as "went".
public struct DictionaryMatch: Sendable, Equatable {
    /// The entry of the headword, e.g. "go".
    public var entry: WordEntry
    public var surface: String
    /// nil when the surface form is the headword itself.
    public var inflection: InflectionForm?

    public init(entry: WordEntry, surface: String, inflection: InflectionForm?) {
        self.entry = entry
        self.surface = surface
        self.inflection = inflection
    }

    /// "went 是 go 的过去式".
    public var inflectionNote: String? {
        inflection.map { "\(surface) 是 \(entry.headword) 的\($0.name)" }
    }
}

public protocol DictionaryLookup: Sendable {
    /// Looks up one word form and resolves it to its headword.
    func lookup(_ word: String) async throws -> DictionaryMatch?
    /// Looks up a multi-word expression such as "give up".
    func lookupPhrase(_ phrase: String) async throws -> DictionaryMatch?
    /// Words whose frequency rank falls in `range`, for the placement quiz.
    func words(ranked range: ClosedRange<Int>, limit: Int) async throws -> [WordEntry]
}

// MARK: - LLM

/// The text an LLM rewrote to a stage's difficulty.
public struct RewrittenText: Sendable, Equatable, Codable, Hashable {
    public var text: String
    /// Real words kept in the rewrite so they can be pre-marked for learning.
    public var keptWords: [String]

    public init(text: String, keptWords: [String]) {
        self.text = text
        self.keptWords = keptWords
    }
}

/// One OpenAI-compatible backend. `modelTag` tags every cached result.
public protocol LLMProvider: Sendable {
    var modelTag: String { get }

    /// Structured sentence breakdown; the result still has to pass NaturalLanguage validation.
    func breakdown(sentence: String) async throws -> SentenceBreakdown
    /// One line a beginner can remember.
    func mnemonic(for word: String, kind: MnemonicKind, senses: [DictionarySense]) async throws -> String
    /// Lowers the difficulty of a whole article without changing its facts.
    func rewrite(title: String, text: String, to level: ReaderLevel) async throws -> RewrittenText
    /// A new sentence that contains `word`, for review.
    func reviewSentence(for word: String, meaning: String) async throws -> String
    /// Answers a follow-up question about one sentence.
    func followUp(_ question: String, about sentence: String, breakdown: SentenceBreakdown) async throws -> String
}

// MARK: - Speech

public protocol SpeechSpeaking: Sendable {
    func speak(_ text: String, voice: VoiceLocale, rate: SpeechSpeed) async throws
    func stop()
}

// MARK: - Sources

/// Main text extracted from a page the user linked.
public struct FetchedArticle: Sendable, Equatable {
    public var title: String
    public var subtitle: String?
    public var author: String?
    public var url: URL
    public var publishedAt: Date?
    public var text: String

    public init(title: String, subtitle: String?, author: String?, url: URL, publishedAt: Date?, text: String) {
        self.title = title
        self.subtitle = subtitle
        self.author = author
        self.url = url
        self.publishedAt = publishedAt
        self.text = text
    }
}

public struct FetchedFeedItem: Sendable, Equatable {
    public var title: String
    public var url: URL
    public var publishedAt: Date?

    public init(title: String, url: URL, publishedAt: Date?) {
        self.title = title
        self.url = url
        self.publishedAt = publishedAt
    }
}

public struct FetchedFeed: Sendable, Equatable {
    public var title: String
    public var items: [FetchedFeedItem]

    public init(title: String, items: [FetchedFeedItem]) {
        self.title = title
        self.items = items
    }
}

public protocol SourceFetching: Sendable {
    /// Fetches the body of a page the user explicitly gave.
    func fetchArticle(at url: URL) async throws -> FetchedArticle
    /// Fetches an RSS feed's title, links, and dates only.
    func fetchFeed(at url: URL) async throws -> FetchedFeed
}
