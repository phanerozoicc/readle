import Foundation

/// Where the ECDICT data comes from and how it may be used; shown in Settings.
public enum DictionarySource {
    public static let title = "ECDICT"
    public static let repositoryURL = URL(string: "https://github.com/skywind3000/ECDICT")!
    /// The current ecdict.csv, the file `DictionaryInstaller` imports.
    public static let csvURL = URL(string: "https://raw.githubusercontent.com/skywind3000/ECDICT/master/ecdict.csv")!
    public static let releasesURL = URL(string: "https://github.com/skywind3000/ECDICT/releases")!
    public static let licenseName = "MIT"
    public static let attribution = "词典数据来自 skywind3000 的 ECDICT 项目，MIT 许可。"
    public static let licenseText = """
    MIT License

    Copyright (c) 2025 Linwei

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
    """
}

/// Builds the slim dictionary database that `ECDictStore` opens, from an ecdict.csv or an official stardict.db.
public enum DictionaryInstaller {
    public enum Source: Sendable {
        /// An ecdict.csv file whose first row names the columns.
        case csv(URL)
        /// An ECDICT database with a `stardict` table.
        case database(URL)

        var path: String {
            switch self {
            case .csv(let url), .database(let url): url.path
            }
        }
    }

    private static let chunk = 50_000

    private static let schema = """
    CREATE TABLE stardict (
        word TEXT NOT NULL UNIQUE COLLATE NOCASE,
        phonetic TEXT NOT NULL DEFAULT '',
        translation TEXT NOT NULL DEFAULT '',
        tag TEXT NOT NULL DEFAULT '',
        collins INTEGER NOT NULL DEFAULT 0,
        oxford INTEGER NOT NULL DEFAULT 0,
        bnc INTEGER NOT NULL DEFAULT 0,
        frq INTEGER NOT NULL DEFAULT 0,
        exchange TEXT NOT NULL DEFAULT ''
    )
    """

    /// Writes the slim database to `destination`, replacing whatever is there, and reports progress from 0 to 1. The destination only changes once the new database is complete.
    public static func install(_ source: Source, to destination: URL = ECDictStore.preferredURL, progress: ((Double) -> Void)? = nil) throws {
        let directory = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(".ecdict-import-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            try build(source, at: temporary.path, progress: progress)
            let entries = try ECDictStore(path: temporary.path).entryCount
            guard entries > 0 else { throw DictionaryError.emptySource(source.path) }
            guard rename(temporary.path, destination.path) == 0 else {
                throw DictionaryError.cannotSave(path: destination.path, reason: String(cString: strerror(errno)))
            }
        } catch let failure as SQLiteFailure {
            throw DictionaryError.importFailed(path: source.path, reason: failure.reason)
        }
    }

    private static func build(_ source: Source, at path: String, progress: ((Double) -> Void)?) throws {
        let connection = try SQLiteConnection(path: path, readOnly: false)
        try connection.execute("PRAGMA journal_mode = OFF")
        try connection.execute("PRAGMA synchronous = OFF")
        try connection.execute("PRAGMA temp_store = MEMORY")
        try connection.execute(schema)
        switch source {
        case .csv(let url): try importCSV(at: url, into: connection, progress: progress)
        case .database(let url): try copyDatabase(at: url, into: connection, progress: progress)
        }
    }

    private static func importCSV(at url: URL, into connection: SQLiteConnection, progress: ((Double) -> Void)?) throws {
        let reader = try CSVReader(url: url)
        guard let header = try reader.readRecord() else { throw DictionaryError.emptySource(url.path) }
        let names = header.map { range in String(decoding: reader.bytes[range], as: UTF8.self) }
        func column(_ name: String) -> Int { names.firstIndex(of: name) ?? -1 }
        let wordColumn = column("word")
        let translationColumn = column("translation")
        guard wordColumn >= 0, translationColumn >= 0 else { throw DictionaryError.notECDICT(url.path) }
        let phoneticColumn = column("phonetic")
        let tagColumn = column("tag")
        let collinsColumn = column("collins")
        let oxfordColumn = column("oxford")
        let bncColumn = column("bnc")
        let frqColumn = column("frq")
        let exchangeColumn = column("exchange")

        let insert = try connection.prepare("""
        INSERT OR REPLACE INTO stardict (word, phonetic, translation, tag, collins, oxford, bnc, frq, exchange)
        VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
        """)
        try connection.execute("BEGIN")
        do {
            var inserted = 0
            while let fields = try reader.readRecord() {
                func field(_ column: Int) -> Range<Int> {
                    fields.indices.contains(column) ? fields[column] : 0..<0
                }
                let word = field(wordColumn)
                guard !word.isEmpty, !field(translationColumn).isEmpty else { continue }
                try reader.withBytes { bytes in
                    try insert.bind(bytes, in: word, at: 1)
                    try insert.bind(bytes, in: field(phoneticColumn), at: 2)
                    try insert.bind(bytes, in: field(translationColumn), at: 3)
                    try insert.bind(bytes, in: field(tagColumn), at: 4)
                    try insert.bind(integer(bytes, field(collinsColumn)), at: 5)
                    try insert.bind(integer(bytes, field(oxfordColumn)), at: 6)
                    try insert.bind(integer(bytes, field(bncColumn)), at: 7)
                    try insert.bind(integer(bytes, field(frqColumn)), at: 8)
                    try insert.bind(bytes, in: field(exchangeColumn), at: 9)
                }
                _ = try insert.step()
                insert.reset()
                inserted += 1
                if inserted % 10_000 == 0 { progress?(reader.progress) }
            }
            try connection.execute("COMMIT")
        } catch {
            try? connection.execute("ROLLBACK")
            throw error
        }
        progress?(1)
    }

    private static func integer(_ bytes: UnsafeBufferPointer<UInt8>, _ range: Range<Int>) -> Int {
        Int(String(decoding: bytes[range], as: UTF8.self)) ?? 0
    }

    private static func copyDatabase(at url: URL, into connection: SQLiteConnection, progress: ((Double) -> Void)?) throws {
        let escapedPath = url.path.replacingOccurrences(of: "'", with: "''")
        let hasTable: Int
        do {
            try connection.execute("ATTACH DATABASE '\(escapedPath)' AS src")
            hasTable = try connection.integer("SELECT count(*) FROM src.sqlite_master WHERE type = 'table' AND name = 'stardict'")
        } catch is SQLiteFailure {
            throw DictionaryError.notECDICT(url.path)
        }
        defer { try? connection.execute("DETACH DATABASE src") }
        guard hasTable == 1 else { throw DictionaryError.notECDICT(url.path) }
        let first = try connection.integer("SELECT min(rowid) FROM src.stardict")
        let last = try connection.integer("SELECT max(rowid) FROM src.stardict")
        let copy = try connection.prepare("""
        INSERT OR REPLACE INTO main.stardict (word, phonetic, translation, tag, collins, oxford, bnc, frq, exchange)
        SELECT COALESCE(word, ''), COALESCE(phonetic, ''), COALESCE(translation, ''), COALESCE(tag, ''),
               CAST(COALESCE(collins, 0) AS INTEGER), CAST(COALESCE(oxford, 0) AS INTEGER),
               CAST(COALESCE(bnc, 0) AS INTEGER), CAST(COALESCE(frq, 0) AS INTEGER), COALESCE(exchange, '')
        FROM src.stardict
        WHERE rowid >= ?1 AND rowid < ?2 AND COALESCE(word, '') <> '' AND COALESCE(translation, '') <> ''
        """)
        try connection.execute("BEGIN")
        do {
            var cursor = first
            repeat {
                try copy.bind(cursor, at: 1)
                try copy.bind(cursor + chunk, at: 2)
                _ = try copy.step()
                copy.reset()
                cursor += chunk
                progress?(last > first ? min(1, Double(cursor - first) / Double(last - first)) : 1)
            } while cursor <= last
            try connection.execute("COMMIT")
        } catch {
            try? connection.execute("ROLLBACK")
            throw error
        }
    }
}
