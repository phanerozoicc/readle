import Foundation
import GRDB

/// Everything that moves between machines: words, review cards, grammar progress, study time, vocabulary
/// estimates, and mnemonics. Articles and cached breakdowns stay in the database file.
public struct ReadleBackup: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public var version: Int
    public var exportedAt: Date
    public var words: [WordRecord]
    public var mnemonics: [Mnemonic]
    public var reviewCards: [ReviewCard]
    public var grammarProgress: [GrammarProgress]
    public var studyLog: [StudyLog]
    public var vocabularyEstimates: [VocabularyEstimate]

    init(
        exportedAt: Date,
        words: [WordRecord],
        mnemonics: [Mnemonic],
        reviewCards: [ReviewCard],
        grammarProgress: [GrammarProgress],
        studyLog: [StudyLog],
        vocabularyEstimates: [VocabularyEstimate]
    ) {
        self.version = Self.currentVersion
        self.exportedAt = exportedAt
        self.words = words
        self.mnemonics = mnemonics
        self.reviewCards = reviewCards
        self.grammarProgress = grammarProgress
        self.studyLog = studyLog
        self.vocabularyEstimates = vocabularyEstimates
    }
}

/// How many rows an import wrote or merged. Rows a newer local copy already covered are not counted.
public struct ImportSummary: Sendable, Equatable {
    public var words = 0
    public var mnemonics = 0
    public var reviewCards = 0
    public var grammarNodes = 0
    public var studyDays = 0
    public var vocabularyEstimates = 0

    public init(
        words: Int = 0,
        mnemonics: Int = 0,
        reviewCards: Int = 0,
        grammarNodes: Int = 0,
        studyDays: Int = 0,
        vocabularyEstimates: Int = 0
    ) {
        self.words = words
        self.mnemonics = mnemonics
        self.reviewCards = reviewCards
        self.grammarNodes = grammarNodes
        self.studyDays = studyDays
        self.vocabularyEstimates = vocabularyEstimates
    }
}

/// Backup JSON is ISO 8601 with milliseconds, independent of the database date format.
private enum BackupCoding {
    static let iso8601 = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(iso8601))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            try iso8601.parse(decoder.singleValueContainer().decode(String.self))
        }
        return decoder
    }()
}

extension ReadleStore {
    /// One consistent read of everything the backup holds.
    public func makeBackup() async throws -> ReadleBackup {
        try await database.read { db in
            try ReadleBackup(
                exportedAt: Date(),
                words: WordRepository.all(in: db),
                mnemonics: MnemonicRepository.all(in: db),
                reviewCards: ReviewRepository.all(in: db),
                grammarProgress: GrammarRepository.progress(in: db),
                studyLog: StudyRepository.all(in: db),
                vocabularyEstimates: VocabularyRepository.all(in: db))
        }
    }

    public func exportJSON() async throws -> Data {
        try BackupCoding.encoder.encode(try await makeBackup())
    }

    /// Merges a backup into this database: for words and cards the copy changed last wins, a user's own mnemonic
    /// beats any generated one, grammar progress and study minutes only grow, and an estimate is kept per date.
    /// Importing the same backup twice changes nothing the second time.
    @discardableResult
    public func importBackup(_ backup: ReadleBackup) async throws -> ImportSummary {
        guard backup.version == ReadleBackup.currentVersion else {
            throw ReadleStoreError.invalidBackup("版本 \(backup.version) 不受支持")
        }
        return try await database.write { db in
            var summary = ImportSummary()
            for word in backup.words where try WordRepository.merge(word, in: db) {
                summary.words += 1
            }
            for mnemonic in backup.mnemonics where try MnemonicRepository.store(mnemonic, in: db).written {
                summary.mnemonics += 1
            }
            for card in backup.reviewCards where try ReviewRepository.merge(card, in: db) {
                summary.reviewCards += 1
            }
            for progress in backup.grammarProgress
            where try GrammarRepository.apply(progress.nodeID, progress.state, at: progress.updatedAt, in: db).changed {
                summary.grammarNodes += 1
            }
            for log in backup.studyLog where try StudyRepository.merge(log, in: db) {
                summary.studyDays += 1
            }
            for estimate in backup.vocabularyEstimates where try VocabularyRepository.merge(estimate, in: db) {
                summary.vocabularyEstimates += 1
            }
            return summary
        }
    }

    @discardableResult
    public func importJSON(_ data: Data) async throws -> ImportSummary {
        let backup: ReadleBackup
        do {
            backup = try BackupCoding.decoder.decode(ReadleBackup.self, from: data)
        } catch {
            throw ReadleStoreError.invalidBackup("\(error)")
        }
        return try await importBackup(backup)
    }
}
