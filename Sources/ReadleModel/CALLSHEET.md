# ReadleAppModel call sheet

Temporary scaffolding for the interface workers. `import ReadleModel` also re-exports `ReadleCore`, `ReadleScheduler`,
`ReadleLLM`, `ReadleDictionary`, `ReadleSpeech` and `ReadleSources`, so domain types (`Article`, `WordState`,
`AppSettings`, `DailyPlan`, `SentenceBreakdown`, `ReviewGrade`, `FeedbackOutput`) need no extra import.
All members are `@MainActor`. Every method that shows or changes something returns `Void`; failures land in `toast`
(Simplified Chinese). Nothing here is implemented yet where marked; the file is kept current with the source.

## Construction

```swift
@MainActor @Observable
public final class ReadleAppModel {
    public init(services: AppServices)
    /// Default store, installed dictionary, local Magpie backend, Keychain, system speech. Call `start()` next.
    public static func live() throws -> ReadleAppModel
    /// Ready-to-render model over a temporary database: catalog seeded, words in every state, one breakdown,
    /// 13 study minutes, first article open, installed dictionary when present. No network, no LLM call.
    public static func preview() -> ReadleAppModel

    public func start() async
    public private(set) var isStarted: Bool

    /// Short status line for `readleToast($model.toast)`. Set it to nil to dismiss.
    public var toast: String?
}
```

```swift
public struct AppServices: Sendable {
    public let store: ReadleStore
    public let dictionary: (any DictionaryService)?
    public let makeModel: LLMServiceFactory
    public let speech: any Speaking
    public let transcription: (any Transcribing)?
    public let sources: any SourceFetching
    public let secrets: SecretStore
    public let defaults: UserDefaults
    public let clock: any AppClock
    public let calendar: Calendar

    public init(
        store: ReadleStore, dictionary: (any DictionaryService)?, makeModel: @escaping LLMServiceFactory,
        speech: any Speaking, transcription: (any Transcribing)?, sources: any SourceFetching,
        secrets: SecretStore, defaults: UserDefaults, clock: any AppClock, calendar: Calendar
    )
    public static func live(defaults: UserDefaults = .standard) throws -> AppServices
}

public typealias LLMServiceFactory = @Sendable (
    _ configuration: LLMBackendConfiguration, _ apiKey: @escaping @Sendable () -> String
) -> any LLMService

public protocol AppClock: Sendable {
    var now: Date { get }
    var uptime: TimeInterval { get }
}
public struct SystemClock: AppClock { public init() }

public struct SecretStore: Sendable {
    public static let defaultService: String
    public static let llmKeyAccount: String
    public init(service: String = SecretStore.defaultService)
    public func read(_ account: String) throws -> String?
    public func write(_ secret: String, to account: String) throws
    public func delete(_ account: String) throws
}

public struct LLMBackendConfiguration: Codable, Hashable, Sendable {
    public var baseURL: URL
    public var model: String
    public var isEnabled: Bool                                   // default true; false sends nothing and disables the model
    public static let localMagpie: LLMBackendConfiguration   // http://127.0.0.1:3425/v1, auto/glm-5.4
    public var isConfigured: Bool                                // isEnabled, a host, and a non-empty model
    public var modelTag: String
}

// Seams. Production adapters: ECDictLookup, LLMBackend, SpeechService (+ TranscriptionService), SourceFetcher.
public protocol DictionaryService: DictionaryLookup {
    var entryCount: Int { get }
    func lookup(_ token: TaggedToken) -> WordLookup?
    func phrase(at index: Int, in tokens: [TaggedToken]) -> PhraseMatch?
}
public struct ECDictLookup: DictionaryService { public init(store: ECDictStore) }

public protocol LLMService: Sendable {
    var modelTag: String { get }
    func breakdown(sentence: String) async throws -> SentenceBreakdown
    func translation(of sentence: String) async throws -> String
    func memoryAid(for word: String, senses: [String], sentence: String) async throws -> MnemonicOutput
    func rewrite(text: String, level: ReaderLevel, vocabulary: ArticleRewriteRequest.VocabularyLimit) async throws -> RewrittenText
    func followUp(_ question: String, about sentence: String, breakdown: SentenceBreakdown) async throws -> String
    func feedback(on request: ReadingFeedbackRequest) async throws -> FeedbackOutput
}
public struct LLMBackend: LLMService {
    public init(client: LLMClient, modelTag: String)
    public static let factory: LLMServiceFactory
}

@MainActor public protocol Speaking: AnyObject, Sendable {
    var accent: SpeechAccent { get set }
    var speed: Double { get set }
    func speak(_ text: String, from offset: Int) -> AsyncStream<SpeechEvent>
    func pause()
    func resume()
    func stop()
}
@MainActor public protocol Transcribing: AnyObject, Sendable {
    var isAvailable: Bool { get }
    var onTranscriptChange: (@MainActor (String) -> Void)? { get set }
    func requestAuthorization() async -> Bool
    func recordAndTranscribe() async throws -> TranscriptionResult
    func stop()
}
public struct SourceFetcher: SourceFetching {
    public init(session: URLSession = URLSession(configuration: .ephemeral))
}
```

## Settings and backend

```swift
public enum DictionaryStatus: Sendable, Equatable { case ready(entryCount: Int, path: String), notInstalled, failed(String) }
public enum BackendCheck: Sendable, Equatable { case idle, checking, ok(modelTag: String), failed(String) }

public private(set) var settings: AppSettings
public func updateSettings(_ settings: AppSettings)          // persists, applies speech voice and speed, refreshes the daily plan
/// Article type size in points, 17...27, default 21. Set it directly; it is stored outside the database.
public var readingSizePoints: Int
/// True while a backend is configured and enabled; false means dictionary-only reading and `.unavailable` sentence panels.
public var isModelConfigured: Bool { get }
public private(set) var backend: LLMBackendConfiguration
public private(set) var hasAPIKey: Bool
public private(set) var backendCheck: BackendCheck
/// Persists base URL and model; a non-nil key is written to the Keychain (an empty string deletes it).
public func updateBackend(_ backend: LLMBackendConfiguration, apiKey: String?) throws
public func deleteAPIKey() throws
public func testBackend() async                           // one small translation request to the configured backend
public private(set) var dictionaryStatus: DictionaryStatus
public private(set) var isInstallingDictionary: Bool
public private(set) var dictionaryInstallProgress: Double?          // 0...1 while installing, nil when idle
public func installDictionary(from url: URL) async         // ecdict.csv or stardict.db
public func exportBackup() async throws -> Data
@discardableResult public func importBackup(_ data: Data) async throws -> ImportSummary
```

## Progress, plan, path

```swift
public private(set) var vocabularyEstimate: VocabularyEstimate?
public private(set) var vocabularyCurve: [VocabularyEstimate]       // oldest first
/// Words by frequency rank the learner is assumed to know. The first placement band before any estimate.
public var knownWordCeiling: Int
public private(set) var needsOnboarding: Bool                      // true while no estimate exists
public private(set) var dailyPlan: DailyPlan?                      // nil before start()
public private(set) var dueCount: Int
public private(set) var weekly: WeeklyStatistics?
public private(set) var grammarProgress: GrammarMapProgress
public private(set) var learningPath: LearningPathProgress?
public private(set) var wordCounts: [WordState: Int]               // every state present
public private(set) var totalMinutes: Int
public private(set) var widgetSnapshot: WidgetSnapshot?
public func refreshProgress() async

/// Up to three sentences from the learner's own cached breakdowns that cover `node`, easiest articles first.
public func grammarExamples(for node: GrammarNode) async -> [GrammarExample]
/// Marks the node `.practiced` and refreshes `grammarProgress` and `weekly`.
public func passGrammarExercise(_ node: GrammarNode) async

public struct GrammarExample: Sendable, Equatable, Identifiable {
    public let sentence: String
    public let translation: String
    public let articleTitle: String?
    public var id: String { get }
}

public struct WeeklyStatistics: Sendable, Equatable {
    public let weekStart: Date
    public let minutes: Int
    public let daysStudied: Int
    public let masteredWords: Int
    public let articlesRead: Int
    public let newsRead: Int
    public let grammarNodesLit: Int
    public let grammarNodes: [GrammarNode]                          // lit this week, in map order
    public let summary: String                                      // one sentence, good news only
}
public struct LearningPathProgress: Sendable, Equatable {
    public let stage: LearningStage
    public let level: ReaderLevel
    public let nextStage: LearningStage?
    public let masteredWords: Int
    public let targetWords: Int                                     // upper bound of the stage
    public let progress: Double
}
public struct GrammarMapProgress: Sendable, Equatable {
    public let states: [String: GrammarProgressState]
    public let litCount: Int
    public func state(of node: GrammarNode) -> GrammarProgressState
    public func litCount(in layer: GrammarLayer) -> Int
    public var ratio: Double
}
public struct WidgetSnapshot: Sendable, Equatable {
    public let date: Date
    public let minutesDone: Int
    public let minutesGoal: Int
    public let remainingMinutes: Int
    public let progress: Double
    public let tasks: [DailyTask]
    public let dueCount: Int
    public let stageName: String
    public let articleTitle: String?
    public let card: KnowledgeCard?                                // due cards for today, in review order
    public let cardIndex: Int
    public let cardCount: Int
}
/// Step through the due cards of `widgetSnapshot.card`; both stay put at the ends.
public func nextWidgetCard() async
public func previousWidgetCard() async

public struct KnowledgeCard: Sendable, Equatable, Codable {
    public let cardID: Int64
    public let word: String                                         // the answer
    public let meaning: String?
    public let prompt: String                                       // sentence with ____
    public let sentence: String                                     // full sentence
}
```

## Placement (PRD §4.1 B)

```swift
public private(set) var placement: PlacementSession?               // nil until startPlacement()
public func startPlacement() async
public func answerPlacement(known: Bool) async                     // 认识 / 不认识
public func skipPlacement() async                                  // records the first band, ends onboarding
public func completePlacement() async -> VocabularyEstimate?       // records the result, ends onboarding

public struct PlacementSession: Sendable, Equatable {
    public let test: PlacementTest
    public let word: String?                                        // headword being asked; nil while sampling
    public let result: VocabularyEstimate?                          // set once finished
    public let recommendedLevel: ReaderLevel?                       // set once finished
    public var isFinished: Bool { get }
    public var progress: Double { get }                             // asked / PlacementTest.questionCount
}
public struct PlacementTest: Sendable, Equatable {
    public static let questionCount: Int                            // 30
    public private(set) var bandIndex: Int
    public private(set) var askedCount: Int
    public private(set) var knownCount: Int
    public var isFinished: Bool { get }
    public var band: VocabularyBand { get }
    public func estimate(at date: Date) -> VocabularyEstimate
}
public struct VocabularyBand: Sendable, Equatable, Identifiable {
    public static let all: [VocabularyBand]                         // 1-300, 301-600, 601-1000, 1001-1500, 1501-2200, 2201-3000, 3001-5000, 5001-8000
    public let rankRange: ClosedRange<Int>
    public var lowerBound: Int { get }
    public var upperBound: Int { get }
    public var estimate: Int { get }
    public var name: String { get }
}
```

## Library and reading

```swift
public private(set) var articles: [Article]                        // not archived, newest first
public func articles(in source: ArticleSourceKind) -> [Article]
public var recommendedArticle: Article?                            // first unread catalog article
public private(set) var currentArticle: Article?
public private(set) var prepared: PreparedText?                    // tokens and sentences of the shown variant
public private(set) var variant: ArticleVariant                    // .original or .rewritten
public private(set) var isLoadingArticle: Bool
public func openArticle(_ id: Int64) async                         // opens the variant that fits the learner
public func openRecommendedArticle() async
public func showVariant(_ variant: ArticleVariant) async
public func archiveArticle(_ id: Int64) async
public func closeArticle()

public enum ArticleVariant: String, Sendable, Codable, CaseIterable, Identifiable { case original, rewritten
    public var name: String { get }                                // 原文 / 改写版
}
public enum WordMark: String, Sendable, Codable, Hashable { case none, newWord, learning }
public struct PreparedText: Sendable, Equatable {
    public let variant: ArticleVariant
    public let text: String
    public let tokens: [ReaderToken]
    public let sentences: [ReaderSentence]
    public let difficulty: DifficultyReport                        // live assessment against knownWordCeiling
    public var unknownWords: [ReaderToken] { get }
    public func tokenIndex(atUTF16Offset offset: Int) -> Int?
    public func sentenceIndex(atUTF16Offset offset: Int) -> Int?
    public func sentenceIndex(containingToken index: Int) -> Int?
}
public struct ReaderToken: Sendable, Equatable, Identifiable, Hashable {
    public let id: Int                                              // index in PreparedText.tokens
    public let text: String
    public let lemma: String
    public let headword: String                                     // went -> go
    public let partOfSpeech: PartOfSpeech
    public let range: Range<Int>                                    // UTF-16 in PreparedText.text
    public let rank: Int?                                           // frequency rank of the headword
    public let isProperNoun: Bool
    public let isWord: Bool                                         // false for punctuation and symbols
    public let isUnknown: Bool                                      // by rank against knownWordCeiling
    public let state: WordState                                     // .unseen when never looked up
    public let mark: WordMark                                       // what the article shows
}
public struct ReaderSentence: Sendable, Equatable, Identifiable {
    public let id: Int
    public let text: String
    public let range: Range<Int>                                    // UTF-16 in PreparedText.text
    public let tokenRange: Range<Int>
    public let unknownWordCount: Int
}
```

### Reader selection, sentence mode, listening

```swift
public private(set) var selection: ReaderSelection?
public private(set) var inspectorTab: InspectorTab                 // default .word
public private(set) var isSentenceMode: Bool
public private(set) var currentSentenceIndex: Int
public private(set) var listening: ListeningState
public func selectToken(_ index: Int) async                        // word card; phrase first when a dictionary phrase covers the token
public func selectPhrase(_ range: Range<Int>) async                // token range; a whole sentence becomes a sentence selection
public func selectSentence(_ index: Int) async
public func clearSelection()
public func setInspectorTab(_ tab: InspectorTab) async                  // switches the selection between word and sentence views
public func enterSentenceMode(at index: Int) async
public func exitSentenceMode()
public func nextSentence() async
public func previousSentence() async
public func playArticle()                                          // from the current sentence, highlights as it speaks
public func playSentence(_ index: Int)
public func pauseListening()
public func resumeListening()
public func stopListening()
public func speakWord(_ text: String) async                        // the speaker button

public enum ReaderSelection: Sendable, Equatable {
    case token(Int)
    case phrase(Range<Int>)
    case sentence(Int)
    public var tokenRange: Range<Int>? { get }
    public var sentenceIndex: Int? { get }
}
public enum InspectorTab: String, Sendable, CaseIterable, Identifiable {
    case word, sentence
    public var name: String { get }                                // 词汇 / 句子
}
public struct ListeningState: Sendable, Equatable {
    public enum Phase: Sendable, Equatable { case idle, speaking, paused }
    public enum Scope: Sendable, Equatable { case article, sentence(Int), word, dictation, review }
    public let phase: Phase
    public let scope: Scope
    public let sentenceIndex: Int?                                  // sentence being spoken
    public let spokenRange: Range<Int>?                             // UTF-16 in the article text, scope .article only
    public static let idle: ListeningState
    public var isPlaying: Bool { get }
}
```

### Word card

```swift
public private(set) var wordPanel: WordPanel?                       // nil when no word or phrase is selected
public func showPhrase()
public func showWord()
public func addToReview() async                                     // acts on wordPanel.active
public func markKnown() async
public func ignoreWord() async
public func saveOwnMnemonic(_ text: String) async                   // permanent override
public func regenerateMnemonic() async                              // LLM; only with a backend; never replaces the user's own
public private(set) var isGeneratingMnemonic: Bool

public struct WordPanel: Sendable, Equatable {
    public let phrase: PhraseCard?                                  // a dictionary phrase or a drag selection
    public let word: WordCard                                       // the single word (first token of a selection)
    public let showsPhrase: Bool
    public var active: ActiveWordCard { get }
}
public enum ActiveWordCard: Sendable, Equatable { case phrase(PhraseCard), word(WordCard) }
public struct WordCard: Sendable, Equatable {
    public let tokenIndex: Int
    public let surface: String                                      // went
    public let headword: String                                     // go
    public let inflectionNote: String?                              // 这是 go 的过去式
    public let phonetic: String?                                    // /gou/
    public let partOfSpeech: PartOfSpeech?                          // as tagged in this sentence
    public let partOfSpeechName: String?                            // 动词
    public let partOfSpeechExplanation: String?                     // 动词，就是表示动作的词
    public let primarySenses: [String]                              // 1-2 senses of this sentence's part of speech
    public let otherSenses: [String]                                // folded: "n. 去, 尝试"
    public let forms: [WordForm]                                    // inflected forms of the headword
    public let frequencyRank: Int?
    public let state: WordState
    public let isInReview: Bool { get }
    public let contextSentence: String
    public let contextTranslation: String?                          // cached sentence translation
    public let memoryAid: MemoryAid?
    public let isUnknownToDictionary: Bool
}
public struct MemoryAid: Sendable, Equatable {
    public let tip: Mnemonic?                                       // 记忆技巧
    public let etymology: Mnemonic?                                 // 真实词源
}
public struct PhraseCard: Sendable, Equatable {
    public let tokenRange: Range<Int>
    public let phrase: String                                       // as written in the article
    public let headword: String                                     // dictionary headword, e.g. give up
    public let isInflected: Bool                                    // gave up found as give up
    public let primarySenses: [String]                              // empty when the dictionary lacks the phrase
    public let otherSenses: [String]
    public let wordGlosses: [WordGloss]                             // word by word
    public let isInReview: Bool
    public let isDictionaryPhrase: Bool
}
public struct WordGloss: Sendable, Equatable, Identifiable {
    public let id: Int                                              // token index
    public let surface: String
    public let headword: String
    public let meaning: String?
}
```

### Sentence card

```swift
public private(set) var sentencePanel: SentencePanel?
public func ask(question: String) async
public func retryBreakdown() async                                  // asks again after a translation-only or failed result
public func reportWrongBreakdown() async                            // records the feedback and asks again

public struct SentencePanel: Sendable, Equatable {
    public let sentenceIndex: Int
    public let sentence: String
    public let status: SentencePanelStatus
    public let breakdown: SentenceBreakdown?                        // skeleton chunks, pattern, tense, translation, tips
    public let followUps: [FollowUp]
    public let isAsking: Bool
    public let isRegenerating: Bool
}
public enum SentencePanelStatus: Sendable, Equatable {
    case loading, ready, translationOnly, failed(String), unavailable
}
public struct FollowUp: Sendable, Equatable, Identifiable {
    public let id: Int
    public let question: String
    public let answer: String?                                      // nil while the model answers
}
```

### Rewrite (confirmed by the learner before anything is sent)

```swift
public private(set) var rewrite: RewriteFlow?
public func requestRewrite()                                       // records the pending confirmation for currentArticle
public func confirmRewrite() async                                 // sends; one retry when the result is still above 5% unknown
public func cancelRewrite()                                        // sends nothing

public struct RewriteFlow: Sendable, Equatable {
    public let articleID: Int64
    public let title: String
    public let wordCount: Int
    public let targetLevel: ReaderLevel
    public let vocabularyCeiling: Int
    public let phase: RewritePhase
}
public enum RewritePhase: Sendable, Equatable {
    case awaitingConfirmation
    case generating(attempt: Int)                                   // 1 or 2
    case done(ArticleRewrite)
    case failed(String)
}
```

### Finish reading and output

```swift
public private(set) var readingSummary: ReadingSummary?
public private(set) var outputFeedback: FeedbackOutput?
public func finishReading() async
public func submitOutput(retelling: String, sentences: [ReadingFeedbackRequest.LearnerSentence]) async
public func closeSummary()

public struct ReadingSummary: Sendable, Equatable {
    public let articleID: Int64
    public let title: String
    public let newWords: [String]                                   // words queued for review from this article
    public let breakdownCount: Int
    public let grammarNodes: [GrammarNode]                          // lit by this article's breakdowns
}
```

## Review (PRD §4.1 E)

```swift
public private(set) var review: ReviewSession?                      // nil when no session
public func startReview() async                                     // due cards, then new cards, within the daily limits
public func revealAnswer()                                          // 想好了，看答案
public func grade(_ grade: ReviewGrade) async                       // again hard good easy; moves on
public func replayReviewAudio() async
public func closeReview()

public struct ReviewSession: Sendable, Equatable {
    public let total: Int
    public let index: Int
    public let isRevealed: Bool
    public let answered: Int
    public let againCount: Int
    public let isFinished: Bool
    public let summary: ReviewSummary?
    public var current: ReviewItem? { get }
}
public struct ReviewItem: Sendable, Equatable, Identifiable {
    public let id: Int64                                            // review card id
    public let kind: ReviewCardKind
    public let key: String                                          // headword or phrase
    public let form: ReviewForm
    public let prompt: String                                       // sentence with ____, or the word
    public let answer: String                                       // what was blanked
    public let meaning: String?                                     // dictionary gloss
    public let sentence: String                                     // the full source sentence
    public let translation: String?                                 // cached, when any
    public let isNew: Bool
}
public enum ReviewForm: String, Sendable, Codable { case context, listening, recall }
// Form by position in the session: every third card (0-based 2, 5, 8…) listens; the rest show the blanked
// sentence, or recall the word when the key cannot be found in it. The model speaks a `.listening` card itself
// when it comes up; `replayReviewAudio()` repeats it. The blank is exactly "____". `preview()` seeds four due
// word cards, so `startReview()` there yields context, context, listening, context.
public struct ReviewSummary: Sendable, Equatable {
    public let reviewed: Int
    public let again: Int
    public let remainingDue: Int
}
```

## Dictation and shadowing

```swift
public private(set) var dictation: DictationSession?
public func startDictation() async                                  // a sentence of currentArticle with one new word blanked, spoken
public func typeDictation(_ text: String)
public func checkDictation()                                        // ignores case and surrounding whitespace
public func nextDictation() async
public func replayDictation()
public func endDictation()

public struct DictationSession: Sendable, Equatable {
    public let item: DictationItem
    public let typed: String
    public let verdict: DictationVerdict?
    public let done: Int
    public let correct: Int
}
public struct DictationItem: Sendable, Equatable, Identifiable {
    public let id: Int                                              // sentence index
    public let sentence: String
    public let prompt: String                                       // with ____
    public let answer: String
    public let headword: String
    public let meaning: String?                                     // dictionary gloss, as ReviewItem.meaning
}
public enum DictationVerdict: String, Sendable { case correct, wrong }

public private(set) var shadowing: ShadowingSession?
public func startShadowing(sentence: String)                        // plays the sentence
public func recordShadowing() async                                 // microphone, system recognition, word comparison
public func replayShadowing()
public func stopShadowing()                                  // ends the recording early; the result so far still lands
public func endShadowing()                                      // leaves shadowing and forgets the session

public struct ShadowingSession: Sendable, Equatable {
    public let sentence: String
    public let status: ShadowingStatus
}
public enum ShadowingStatus: Sendable, Equatable {
    case playing, ready
    /// `isStopping` is true after `stopShadowing()` until the result lands; `heard` is the transcript so far, nil until speech.
    case recording(isStopping: Bool, heard: String?)
    case compared(SpeechComparisonResult)
    /// Refused permission, no transcription service, or a recognition failure, in Chinese.
    case failed(String)
}
```

## Study time

```swift
public private(set) var visibleActivity: StudyActivity?             // review reading listening breakdown; nil when idle
public func setVisibleActivity(_ activity: StudyActivity?)         // logs whole minutes of the activity that ended
public func appDidEnterBackground()
public func appDidBecomeActive()
/// Waits for study minutes that were just logged, so a test or the app's shutdown path sees them.
public func settleStudyTime() async
```

Dictation, shadowing and retelling count as `.listening`.

## Feeds, inbox, import

```swift
public private(set) var feeds: [Feed]
public private(set) var newsInbox: [FeedHeadline]
public private(set) var savedHeadlineURLs: Set<String>              // headlines already in the library
public private(set) var isRefreshingFeeds: Bool
public private(set) var lastFeedRefresh: FeedRefreshResult?
public private(set) var isImporting: Bool
public private(set) var lastImport: ImportAssessment?               // the assessment card after an import
public func addFeed(url: URL) async
public func setFeed(_ feed: Feed, isEnabled: Bool) async
public func removeFeed(_ feed: Feed) async
public func refreshFeeds() async
public func openHeadline(_ headline: FeedHeadline) async            // fetches the page, imports it as news, opens it
@discardableResult public func importText(_ text: String) async throws -> ImportAssessment
@discardableResult public func importFile(at url: URL) async throws -> ImportAssessment   // .txt or .md
@discardableResult public func importArticle(from url: URL) async throws -> ImportAssessment
public func dismissImportAssessment()

public struct FeedRefreshResult: Sendable, Equatable {
    public let feeds: Int                                          // feeds refreshed
    public let newHeadlines: Int                                   // headlines stored for the first time
    public let date: Date
}
public struct ImportAssessment: Sendable, Equatable, Identifiable {
    public let article: Article
    public let report: DifficultyReport                             // wordCount, uniqueWordCount, unknownWordCount, unknownRate, band, estimatedMinutes
    public let isDuplicate: Bool
    public let guidance: String                                     // what to do at this band
}
```

Import methods throw only when nothing was imported (empty text, unreachable page). A duplicate returns
`isDuplicate == true` with the stored article and leaves the library unchanged.
