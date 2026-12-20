import Foundation

/// Why the dictionary could not be opened or installed. Descriptions are shown in Settings.
public enum DictionaryError: Error, LocalizedError, Sendable, Equatable {
    case fileNotFound(String)
    case cannotOpen(path: String, reason: String)
    case notECDICT(String)
    case emptySource(String)
    case importFailed(path: String, reason: String)
    case cannotSave(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path): "找不到词典文件：\(path)"
        case .cannotOpen(let path, let reason): "无法打开词典 \(path)：\(reason)"
        case .notECDICT(let path): "这个文件不是 ECDICT 词典数据：\(path)"
        case .emptySource(let path): "文件里没有可导入的词条：\(path)"
        case .importFailed(let path, let reason): "导入词典失败（\(path)）：\(reason)"
        case .cannotSave(let path, let reason): "无法保存词典文件（\(path)）：\(reason)"
        }
    }
}

/// A word as the reader clicked it, resolved to the entry the card should show and the vocabulary should track.
public struct WordLookup: Sendable, Hashable {
    /// The clicked text, such as "went".
    public var surface: String
    /// The entry to show and to track. For an inflection it is the base word (went gives go) unless the dictionary defines the form on its own, as it does for better.
    public var entry: DictionaryEntry
    /// How the clicked form relates to its base word, so the card can say “这是 go 的过去式”. Nil when the clicked form is its own base word, or when the sentence reads it as a different word, such as saw the tool.
    public var inflection: Inflection?

    public init(surface: String, entry: DictionaryEntry, inflection: Inflection? = nil) {
        self.surface = surface
        self.entry = entry
        self.inflection = inflection
    }
}

/// The base word behind an inflected form.
public struct Inflection: Sendable, Hashable {
    public var lemma: DictionaryEntry
    public var kind: InflectionKind

    public init(lemma: DictionaryEntry, kind: InflectionKind) {
        self.lemma = lemma
        self.kind = kind
    }

    /// Such as “这是 go 的过去式”.
    public var note: String {
        "这是 \(lemma.word) 的\(kind.name)"
    }
}

/// A dictionary phrase that covers the clicked token.
public struct PhraseMatch: Sendable, Hashable {
    public var entry: DictionaryEntry
    /// Indices into the tokens that were searched.
    public var tokenRange: Range<Int>
    /// True when the phrase was found through the base forms of the tokens, as in "gave up".
    public var isInflected: Bool

    public init(entry: DictionaryEntry, tokenRange: Range<Int>, isInflected: Bool) {
        self.entry = entry
        self.tokenRange = tokenRange
        self.isInflected = isInflected
    }

    public var phrase: String { entry.word }
    public var length: Int { tokenRange.count }
}

/// Read-only access to an ECDICT database, either the official stardict.db or one built by `DictionaryInstaller`.
public final class ECDictStore: @unchecked Sendable {
    /// The longest phrase the store looks for.
    public static let maximumPhraseLength = 8

    /// ~/Library/Application Support/Readle
    public static var directoryURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Readle", isDirectory: true)
    }

    /// Where `DictionaryInstaller` writes the slim database.
    public static var preferredURL: URL {
        directoryURL.appendingPathComponent("ecdict.db")
    }

    /// The installed database: ecdict.db, or stardict.db when only the official file is present.
    public static var defaultURL: URL {
        let official = directoryURL.appendingPathComponent("stardict.db")
        let hasPreferred = FileManager.default.fileExists(atPath: preferredURL.path)
        let hasOfficial = FileManager.default.fileExists(atPath: official.path)
        return hasOfficial && !hasPreferred ? official : preferredURL
    }

    public static func openDefault() throws -> ECDictStore {
        try ECDictStore(url: defaultURL)
    }

    public let path: String
    private let connection: SQLiteConnection
    private static let selectEntry = "SELECT word, phonetic, translation, tag, collins, oxford, bnc, frq, exchange FROM stardict WHERE word = ?1"
    private static let sampleRank = "CASE WHEN frq > 0 THEN frq ELSE bnc END"
    private static let selectRankedWords = """
    SELECT word FROM stardict
    WHERE (\(sampleRank)) BETWEEN ?1 AND ?2 AND translation <> '' AND word NOT GLOB '*[^a-z]*'
    ORDER BY \(sampleRank), word
    """

    public convenience init(path: String) throws {
        guard FileManager.default.fileExists(atPath: path) else { throw DictionaryError.fileNotFound(path) }
        let connection: SQLiteConnection
        do {
            connection = try SQLiteConnection(path: path, readOnly: true)
        } catch let failure as SQLiteFailure {
            throw DictionaryError.cannotOpen(path: path, reason: failure.reason)
        }
        do {
            _ = try connection.prepare(Self.selectEntry)
        } catch is SQLiteFailure {
            throw DictionaryError.notECDICT(path)
        }
        self.init(connection: connection, path: path)
    }

    public convenience init(url: URL) throws {
        try self.init(path: url.path)
    }

    private init(connection: SQLiteConnection, path: String) {
        self.connection = connection
        self.path = path
    }

    /// The number of headwords in the database.
    public var entryCount: Int {
        (try? connection.integer("SELECT count(*) FROM stardict")) ?? 0
    }

    /// The entry for a headword, matched without regard to case.
    public func entry(_ word: String) -> DictionaryEntry? {
        let statement: SQLiteStatement
        do {
            statement = try connection.prepare(Self.selectEntry)
            try statement.bind(word, at: 1)
            guard try statement.step() else { return nil }
        } catch {
            return nil
        }
        return DictionaryEntry(
            word: statement.text(0),
            phonetic: statement.text(1),
            translation: statement.text(2),
            tags: statement.text(3).split(separator: " ").map(String.init),
            collins: statement.integer(4),
            oxford: statement.integer(5),
            bnc: statement.integer(6),
            frq: statement.integer(7),
            exchange: statement.text(8)
        )
    }

    /// At most `limit` entries whose frequency rank falls inside `rankRange`, from common to rare and spread evenly over the range, for the vocabulary placement test. The rank is `frq`, or `bnc` when the dictionary has none, which differs from `DictionaryEntry.rank`. A candidate needs a translation and a headword made of lowercase letters only, which leaves out phrases and anything capitalized or punctuated, such as USA, Mr or e.g. Equal arguments always give equal entries.
    public func sampledWords(rankRange: ClosedRange<Int>, limit: Int) -> [DictionaryEntry] {
        guard limit > 0, let words = try? rankedWords(in: rankRange) else { return [] }
        guard words.count > limit else { return words.compactMap { entry($0) } }
        let last = words.count - 1
        let kept = limit == 1 ? [words[last / 2]] : (0..<limit).map { words[$0 * last / (limit - 1)] }
        return kept.compactMap { entry($0) }
    }

    private func rankedWords(in rankRange: ClosedRange<Int>) throws -> [String] {
        let statement = try connection.prepare(Self.selectRankedWords)
        try statement.bind(rankRange.lowerBound, at: 1)
        try statement.bind(rankRange.upperBound, at: 2)
        var words: [String] = []
        while try statement.step() { words.append(statement.text(0)) }
        return words
    }

    /// Resolves an inflected form to its base word. `partOfSpeech` is the clicked word's part of speech in the sentence when known; it decides between readings such as saw the tool and saw the past tense.
    public func lookup(inflected surface: String, partOfSpeech: PartOfSpeech? = nil) -> WordLookup? {
        guard let surfaceEntry = entry(surface) else { return nil }
        guard let lemma = surfaceEntry.lemma, let kind = lemma.kind(matching: partOfSpeech), let base = entry(lemma.word) else {
            return WordLookup(surface: surface, entry: surfaceEntry, inflection: nil)
        }
        if showsSurfaceEntry(surfaceEntry, kind: kind, partOfSpeech: partOfSpeech) {
            let isDegree = kind == .comparative || kind == .superlative
            return WordLookup(surface: surface, entry: surfaceEntry, inflection: isDegree ? Inflection(lemma: base, kind: kind) : nil)
        }
        return WordLookup(surface: surface, entry: base, inflection: Inflection(lemma: base, kind: kind))
    }

    /// Resolves a tagged token. When the dictionary only says what a form is, as in “was: be的过去式”, or does not know the form, the NaturalLanguage base form supplies the entry.
    public func lookup(_ token: TaggedToken) -> WordLookup? {
        let partOfSpeech = token.partOfSpeech.helpsChooseSense ? token.partOfSpeech : nil
        let found = lookup(inflected: token.text, partOfSpeech: partOfSpeech)
        if let found, found.inflection != nil || found.entry.groups.contains(where: { $0.partOfSpeech != nil }) {
            return found
        }
        let isOwnBaseForm = token.lemma.caseInsensitiveCompare(token.text) == .orderedSame
        guard !isOwnBaseForm, let base = entry(token.lemma) else { return found }
        let kind = base.forms.first { $0.word.caseInsensitiveCompare(token.text) == .orderedSame }?.kind
        return WordLookup(surface: token.text, entry: base, inflection: kind.map { Inflection(lemma: base, kind: $0) })
    }

    /// The longest dictionary phrase, 2 to 8 tokens, that starts at `index`. Surface text is tried first, then the base forms of the tokens, so "gave up" finds give up.
    public func phrase(at index: Int, in tokens: [TaggedToken]) -> PhraseMatch? {
        guard tokens.indices.contains(index), tokens[index].isWord else { return nil }
        let longest = min(Self.maximumPhraseLength, tokens.count - index)
        guard longest >= 2 else { return nil }
        for length in stride(from: longest, through: 2, by: -1) {
            let window = tokens[index..<index + length]
            guard window.allSatisfy(\.isWord) else { continue }
            let surface = window.map(\.text).joined(separator: " ")
            if let entry = entry(surface) {
                return PhraseMatch(entry: entry, tokenRange: index..<index + length, isInflected: false)
            }
            let lemmas = window.map(\.lemma).joined(separator: " ")
            if lemmas != surface, let entry = entry(lemmas) {
                return PhraseMatch(entry: entry, tokenRange: index..<index + length, isInflected: true)
            }
        }
        return nil
    }

    /// A comparative or superlative that the dictionary defines on its own ("better: 较好的") is shown as is; so is an inflection whose reading differs from the clicked word's part of speech, like saw used as a noun. Everything else shows the base word.
    private func showsSurfaceEntry(_ entry: DictionaryEntry, kind: InflectionKind, partOfSpeech: PartOfSpeech?) -> Bool {
        let labelled = entry.groups.filter { $0.partOfSpeech != nil }
        guard !labelled.isEmpty else { return false }
        if kind == .comparative || kind == .superlative { return true }
        guard let partOfSpeech, kind.partOfSpeech != partOfSpeech else { return false }
        return labelled.contains { $0.partOfSpeech == partOfSpeech }
    }
}
