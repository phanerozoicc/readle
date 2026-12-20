import Foundation
import ReadleCore
import ReadleDictionary
import ReadleLLM
import ReadleSources
import ReadleSpeech

// Service seams. Core's `DictionaryLookup`, `SpeechSpeaking` and `SourceFetching` are the base protocols; the
// others add what the reader needs beyond them. Production adapters wrap one implementation each.

// MARK: - Dictionary

/// The dictionary as the reader uses it: Core's string lookups plus the two lookups that need the tagged sentence.
public protocol DictionaryService: DictionaryLookup {
    var entryCount: Int { get }
    /// The entry behind one tagged token, resolved to its base word with the inflection note.
    func lookup(_ token: TaggedToken) -> WordLookup?
    /// The longest dictionary phrase, 2 to 8 tokens, that starts at `index`.
    func phrase(at index: Int, in tokens: [TaggedToken]) -> PhraseMatch?
    /// Inflected forms listed under `word`, such as `went` and `gone` under `go`.
    func inflectedForms(of word: String) -> [String]
}

/// `ECDictStore` behind `DictionaryService`. Every call is a primary-key lookup on the local database.
public struct ECDictLookup: DictionaryService {
    public let store: ECDictStore

    public init(store: ECDictStore) {
        self.store = store
    }

    public var entryCount: Int { store.entryCount }

    public func lookup(_ word: String) async throws -> DictionaryMatch? {
        store.lookup(inflected: word).map(Self.match)
    }

    public func lookupPhrase(_ phrase: String) async throws -> DictionaryMatch? {
        guard let entry = store.entry(phrase) else { return nil }
        return DictionaryMatch(entry: Self.wordEntry(entry), surface: phrase, inflection: nil)
    }

    public func words(ranked range: ClosedRange<Int>, limit: Int) async throws -> [WordEntry] {
        store.sampledWords(rankRange: range, limit: limit).map(Self.wordEntry)
    }

    public func lookup(_ token: TaggedToken) -> WordLookup? {
        store.lookup(token)
    }

    public func phrase(at index: Int, in tokens: [TaggedToken]) -> PhraseMatch? {
        store.phrase(at: index, in: tokens)
    }

    public func inflectedForms(of word: String) -> [String] {
        store.entry(word)?.forms.map(\.word) ?? []
    }

    private static func match(_ lookup: WordLookup) -> DictionaryMatch {
        DictionaryMatch(entry: wordEntry(lookup.entry), surface: lookup.surface, inflection: lookup.inflection.flatMap(form))
    }

    private static func form(_ inflection: Inflection) -> InflectionForm? {
        switch inflection.kind {
        case .past: .past
        case .pastParticiple: .pastParticiple
        case .presentParticiple: .presentParticiple
        case .thirdPerson: .thirdPerson
        case .comparative: .comparative
        case .superlative: .superlative
        case .plural: .plural
        }
    }

    private static func wordEntry(_ entry: DictionaryEntry) -> WordEntry {
        WordEntry(
            headword: entry.word,
            phonetic: entry.ipa,
            senses: entry.groups.flatMap { group in
                group.senses.map { DictionarySense(partOfSpeech: group.title.isEmpty ? nil : group.title, meaning: $0) }
            },
            frequencyRank: entry.rank
        )
    }
}

// MARK: - Language model

/// What the app asks a language model. Each method is one `LLMTask` from ReadleLLM.
public protocol LLMService: Sendable {
    var modelTag: String { get }

    /// Structured breakdown; the result still has to pass `BreakdownValidator`.
    func breakdown(sentence: String) async throws -> SentenceBreakdown
    /// Only a Chinese translation, for a sentence whose breakdown could not be trusted.
    func translation(of sentence: String) async throws -> String
    func memoryAid(for word: String, senses: [String], sentence: String) async throws -> MnemonicOutput
    func rewrite(text: String, level: ReaderLevel, vocabulary: ArticleRewriteRequest.VocabularyLimit) async throws -> RewrittenText
    func followUp(_ question: String, about sentence: String, breakdown: SentenceBreakdown, dictionarySenses: [WordSenses]) async throws -> String
    func feedback(on request: ReadingFeedbackRequest) async throws -> FeedbackOutput
}

/// Builds the model service for a backend configuration. The key is read on every call, so it is never held here.
public typealias LLMServiceFactory = @Sendable (
    _ configuration: LLMBackendConfiguration,
    _ apiKey: @escaping @Sendable () -> String
) -> any LLMService

/// One OpenAI-compatible backend behind `LLMService`.
public struct LLMBackend: LLMService {
    public let client: LLMClient
    public let modelTag: String

    public init(client: LLMClient, modelTag: String) {
        self.client = client
        self.modelTag = modelTag
    }

    public static let factory: LLMServiceFactory = { configuration, apiKey in
        LLMBackend(
            client: LLMClient(baseURL: configuration.baseURL, model: configuration.model, apiKey: apiKey),
            modelTag: configuration.modelTag
        )
    }

    public func breakdown(sentence: String) async throws -> SentenceBreakdown {
        let output = try await SentenceBreakdownRequest(sentence: sentence).run(client: client)
        return BreakdownConversion.breakdown(from: output, sentence: sentence, modelTag: modelTag)
    }

    public func translation(of sentence: String) async throws -> String {
        try await SentenceTranslationRequest(sentence: sentence).run(client: client).translation
    }

    public func memoryAid(for word: String, senses: [String], sentence: String) async throws -> MnemonicOutput {
        try await WordMnemonicRequest(lemma: word, senses: senses, contextSentence: sentence).run(client: client)
    }

    public func rewrite(text: String, level: ReaderLevel, vocabulary: ArticleRewriteRequest.VocabularyLimit) async throws -> RewrittenText {
        let output = try await ArticleRewriteRequest(
            article: text, level: BreakdownConversion.rewriteLevel(level), vocabulary: vocabulary, wordsToKeep: []
        ).run(client: client)
        return RewrittenText(text: output.paragraphs.joined(separator: "\n\n"), keptWords: [])
    }

    public func followUp(_ question: String, about sentence: String, breakdown: SentenceBreakdown, dictionarySenses: [WordSenses]) async throws -> String {
        let request = FollowUpRequest(
            sentence: sentence,
            breakdown: BreakdownConversion.output(from: breakdown),
            question: question,
            dictionarySenses: dictionarySenses
        )
        return try await request.run(client: client).answer
    }

    public func feedback(on request: ReadingFeedbackRequest) async throws -> FeedbackOutput {
        try await request.run(client: client)
    }
}

// MARK: - Speech

/// System speech as the reader uses it: Core's speak-to-the-end, plus the event stream the article follows along.
@MainActor
public protocol Speaking: SpeechSpeaking, AnyObject, Sendable {
    var accent: SpeechAccent { get set }
    var speed: Double { get set }
    /// Events of one speech request, ending with `didFinish`, `didCancel` or `didFail`.
    func speak(_ text: String, from offset: Int) -> AsyncStream<SpeechEvent>
    func pause()
    func resume()
}

@MainActor extension SpeechService: Speaking {
    public func speak(_ text: String, from offset: Int) -> AsyncStream<SpeechEvent> {
        speak(text, from: offset, accent: nil).events
    }

    public func speak(_ text: String, voice: VoiceLocale, rate: SpeechSpeed) async throws {
        let previous = speed
        speed = rate.rawValue
        defer { speed = previous }
        for await event in speak(text, from: 0, accent: SpeechAccent(rawValue: voice.rawValue)).events {
            if case .didFail(let error) = event {
                throw error
            }
        }
    }
}

/// Microphone plus the system's on-device recognition, for shadowing.
@MainActor
public protocol Transcribing: AnyObject, Sendable {
    var isAvailable: Bool { get }
    /// Called with the transcript so far while a recording runs.
    var onTranscriptChange: (@MainActor (String) -> Void)? { get set }
    func requestAuthorization() async -> Bool
    func recordAndTranscribe() async throws -> TranscriptionResult
    func stop()
}

@MainActor extension TranscriptionService: Transcribing {
    public var isAvailable: Bool { TranscriptionService.canRecognize }

    public func recordAndTranscribe() async throws -> TranscriptionResult {
        try await recordAndTranscribe(locale: Locale(identifier: "en-US"))
    }
}

// MARK: - Sources

/// Web pages and feeds, behind Core's `SourceFetching`.
public struct SourceFetcher: SourceFetching {
    private let extractor: ArticleExtractor
    private let feeds: RSSService

    public init(session: URLSession = URLSession(configuration: .ephemeral)) {
        extractor = ArticleExtractor(session: session)
        feeds = RSSService(session: session)
    }

    public func fetchArticle(at url: URL) async throws -> FetchedArticle {
        let document = try await extractor.extract(from: url)
        return FetchedArticle(
            title: document.title,
            subtitle: nil,
            author: document.author,
            url: url,
            publishedAt: document.published,
            text: document.paragraphs.joined(separator: "\n\n")
        )
    }

    public func fetchFeed(at url: URL) async throws -> FetchedFeed {
        let items = try await feeds.refresh(feedURL: url)
        return FetchedFeed(
            title: items.first?.feedTitle ?? url.host ?? url.absoluteString,
            items: items.compactMap { item in
                item.link.map { FetchedFeedItem(title: item.title, url: $0, publishedAt: item.published) }
            }
        )
    }
}

/// Between Core's stored breakdown and the model's wire format.
enum BreakdownConversion {
    static func rewriteLevel(_ level: ReaderLevel) -> ArticleRewriteRequest.Level {
        switch level {
        case .skeleton: .skeleton
        case .dailyLife: .daily
        case .story: .story
        case .independent: .independent
        case .authentic: .authentic
        }
    }

    /// Core's breakdown from a checked model answer. Core has no attributive term, so a chunk labelled 定语 joins
    /// the noun phrase it modifies.
    static func breakdown(from output: BreakdownOutput, sentence: String, modelTag: String) -> SentenceBreakdown {
        let chunks = output.skeleton
        var ranges: [Range<String.Index>] = []
        var cursor = sentence.startIndex
        for chunk in chunks {
            if let found = sentence.range(of: chunk.text, range: cursor..<sentence.endIndex) {
                ranges.append(found)
                cursor = found.upperBound
            } else {
                ranges.append(cursor..<cursor)
            }
        }
        var merged: [(chunk: BreakdownOutput.Chunk, range: Range<String.Index>)] = []
        var leading: Range<String.Index>?
        for (index, chunk) in chunks.enumerated() {
            let range = ranges[index]
            if chunk.term == .attributive {
                let nounPhrases: [BreakdownOutput.Term] = [.subject, .object, .predicative]
                let joinsNext = index + 1 < chunks.count && nounPhrases.contains(chunks[index + 1].term)
                if joinsNext {
                    leading = leading.map { $0.lowerBound..<range.upperBound } ?? range
                } else if let last = merged.indices.last {
                    merged[last].range = merged[last].range.lowerBound..<range.upperBound
                } else {
                    leading = range
                }
                continue
            }
            let start = leading?.lowerBound ?? range.lowerBound
            leading = nil
            merged.append((chunk, start..<range.upperBound))
        }
        if let leftover = leading, let last = merged.indices.last {
            merged[last].range = merged[last].range.lowerBound..<leftover.upperBound
        }
        let voice: Voice = output.voice == .passive ? .passive : .active
        return SentenceBreakdown(
            sentence: sentence,
            skeleton: merged.map { chunk, range in
                SkeletonChunk(label: chunk.role.rawValue, term: term(chunk.term, role: chunk.role), text: String(sentence[range]), gloss: nil)
            },
            pattern: pattern(output.pattern),
            patternExplanation: patternExplanation(output.pattern),
            modifiers: output.modifiers.map { Modifier(kind: modifierKind($0), text: $0.text, modifies: $0.modifies, gloss: nil) },
            tense: tense(output.tense),
            voice: voice,
            tenseVoiceExplanation: tenseVoiceExplanation(output.tense, voice: voice),
            translation: output.translation,
            explanation: output.explanation,
            tips: output.tips.map { "\($0.title)：\($0.body)" },
            modelTag: modelTag
        )
    }

    /// The model's digest of a stored breakdown, for a follow-up question.
    static func output(from breakdown: SentenceBreakdown) -> BreakdownOutput {
        BreakdownOutput(
            skeleton: breakdown.skeleton.map { chunk in
                BreakdownOutput.Chunk(role: role(chunk.term.role), term: term(chunk.term), text: chunk.text)
            },
            pattern: breakdown.pattern.map(pattern) ?? .subjectPredicate,
            modifiers: breakdown.modifiers.map { BreakdownOutput.Modifier(kind: kind($0.kind), text: $0.text, modifies: $0.modifies) },
            tense: breakdown.tense.map(tense) ?? .unmarked,
            voice: breakdown.voice == .passive ? .passive : .active,
            translation: breakdown.translation,
            explanation: breakdown.explanation,
            tips: []
        )
    }

    private static func term(_ term: BreakdownOutput.Term, role: BreakdownOutput.Role) -> GrammarTerm {
        switch term {
        case .subject: .subject
        case .predicate: .predicate
        case .object: .object
        case .predicative: .predicative
        case .adverbial, .attributive: .adverbial
        case .complement: .objectComplement
        case .clause:
            switch role {
            case .who: .subject
            case .action: .predicate
            case .target: .object
            case .circumstance, .other: .adverbial
            }
        }
    }

    private static func term(_ term: GrammarTerm) -> BreakdownOutput.Term {
        switch term {
        case .subject: .subject
        case .predicate: .predicate
        case .object, .indirectObject: .object
        case .predicative: .predicative
        case .objectComplement: .complement
        case .adverbial: .adverbial
        }
    }

    private static func role(_ role: SkeletonRole) -> BreakdownOutput.Role {
        switch role {
        case .who: .who
        case .doesWhat: .action
        case .toWhat: .target
        case .circumstance: .circumstance
        }
    }

    private static func pattern(_ pattern: SentencePattern) -> BreakdownOutput.Pattern {
        switch pattern {
        case .sv: .subjectPredicate
        case .svo: .subjectVerbObject
        case .svp: .subjectPredicative
        case .svoo: .subjectVerbDoubleObject
        case .svoc: .subjectVerbObjectComplement
        }
    }

    private static func pattern(_ pattern: BreakdownOutput.Pattern) -> SentencePattern {
        switch pattern {
        case .subjectPredicate: .sv
        case .subjectVerbObject: .svo
        case .subjectPredicative: .svp
        case .subjectVerbDoubleObject: .svoo
        case .subjectVerbObjectComplement: .svoc
        }
    }

    private static func tense(_ tense: BreakdownOutput.Tense) -> Tense? {
        switch tense {
        case .simplePresent: .simplePresent
        case .simplePast: .simplePast
        case .simpleFuture: .futureSimple
        case .pastFuture: nil
        case .presentContinuous: .presentContinuous
        case .pastContinuous: .pastContinuous
        case .futureContinuous: .futureContinuous
        case .presentPerfect: .presentPerfect
        case .pastPerfect: .pastPerfect
        case .futurePerfect: nil
        case .presentPerfectContinuous: .presentPerfectContinuous
        case .pastPerfectContinuous: .pastPerfectContinuous
        case .unmarked: nil
        }
    }

    private static func tense(_ tense: Tense) -> BreakdownOutput.Tense {
        switch tense {
        case .simplePresent: .simplePresent
        case .presentContinuous: .presentContinuous
        case .presentPerfect: .presentPerfect
        case .presentPerfectContinuous: .presentPerfectContinuous
        case .simplePast: .simplePast
        case .pastContinuous: .pastContinuous
        case .pastPerfect: .pastPerfect
        case .pastPerfectContinuous: .pastPerfectContinuous
        case .futureSimple: .simpleFuture
        case .futureContinuous: .futureContinuous
        case .futurePerfect: .futurePerfect
        case .futurePerfectContinuous: .futurePerfect
        }
    }

    /// A clause is classified by its first word: `if` makes a condition, a relative pronoun an attributive clause.
    private static func modifierKind(_ modifier: BreakdownOutput.Modifier) -> ModifierKind {
        switch modifier.kind {
        case .attributive: .attributive
        case .adverbial: .adverbial
        case .clause:
            switch modifier.text.lowercased().split(separator: " ").first.map(String.init) ?? "" {
            case "if", "unless": .conditionalClause
            case "who", "whom", "whose", "which", "that": .attributiveClause
            default: .adverbialClause
            }
        }
    }

    private static func kind(_ kind: ModifierKind) -> BreakdownOutput.ModifierKind {
        switch kind {
        case .attributive: .attributive
        case .adverbial: .adverbial
        case .attributiveClause, .adverbialClause, .nounClause, .conditionalClause: .clause
        }
    }

    private static func patternExplanation(_ pattern: BreakdownOutput.Pattern) -> String {
        switch pattern {
        case .subjectPredicate: "这是「主谓」句型，也就是：谁 + 做了什么。"
        case .subjectVerbObject: "这是「主谓宾」句型，也就是：谁 + 做了什么 + 对谁或什么。"
        case .subjectPredicative: "这是「主系表」句型，也就是：谁 + 是什么样。中间的词把两边连起来。"
        case .subjectVerbDoubleObject: "这是「主谓双宾」句型，也就是：谁 + 做了什么 + 给谁 + 什么东西。"
        case .subjectVerbObjectComplement: "这是「主谓宾补」句型，也就是：谁 + 做了什么 + 对谁或什么 + 它变得怎么样。"
        }
    }

    private static func tenseVoiceExplanation(_ tense: BreakdownOutput.Tense, voice: Voice) -> String {
        let time: String = switch tense {
        case .simplePresent: "经常发生或普遍成立的事"
        case .presentContinuous: "此刻正在进行的事"
        case .presentPerfect: "过去发生、和现在有关的事"
        case .presentPerfectContinuous: "从过去一直持续到现在的事"
        case .simplePast: "过去某一刻发生的事"
        case .pastContinuous: "过去某一刻正在进行的事"
        case .pastPerfect: "在过去某一刻之前已经发生的事"
        case .pastPerfectContinuous: "到过去某一刻为止一直持续的事"
        case .simpleFuture: "以后会发生的事"
        case .futureContinuous: "以后某一刻正在进行的事"
        case .futurePerfect: "到以后某一刻为止已经完成的事"
        case .pastFuture: "从过去看以后会发生的事"
        case .unmarked: "看不出具体时间的事"
        }
        let direction = voice == .passive ? "被动：这件事是发生在主语身上的" : "主动：是主语自己做的"
        return tense == .unmarked ? direction : "时态是\(tense.rawValue)，说的是\(time)。语态是\(direction)。"
    }
}
