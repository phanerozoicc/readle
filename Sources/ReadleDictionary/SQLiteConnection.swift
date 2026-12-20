import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct SQLiteFailure: Error {
    let reason: String
}

/// One SQLite connection. Statements are prepared per call, and the connection is opened in serialized mode, so use from any thread is safe.
final class SQLiteConnection {
    private let handle: OpaquePointer
    let path: String

    init(path: String, readOnly: Bool) throws {
        var handle: OpaquePointer?
        let flags: Int32 = readOnly
            ? SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
            : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let code = sqlite3_open_v2(path, &handle, flags, nil)
        guard code == SQLITE_OK, let handle else {
            let reason = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite 错误码 \(code)"
            if let handle { sqlite3_close_v2(handle) }
            throw SQLiteFailure(reason: reason)
        }
        self.handle = handle
        self.path = path
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    private var reason: String {
        String(cString: sqlite3_errmsg(handle))
    }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
            throw SQLiteFailure(reason: reason)
        }
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw SQLiteFailure(reason: reason)
        }
        return SQLiteStatement(handle: statement, database: handle)
    }

    func integer(_ sql: String) throws -> Int {
        let statement = try prepare(sql)
        guard try statement.step() else { return 0 }
        return statement.integer(0)
    }
}

final class SQLiteStatement {
    private let handle: OpaquePointer
    private let database: OpaquePointer

    init(handle: OpaquePointer, database: OpaquePointer) {
        self.handle = handle
        self.database = database
    }

    deinit {
        sqlite3_finalize(handle)
    }

    /// Returns true when a row is available.
    func step() throws -> Bool {
        switch sqlite3_step(handle) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw failure
        }
    }

    func reset() {
        sqlite3_reset(handle)
        sqlite3_clear_bindings(handle)
    }

    func bind(_ value: Int, at index: Int32) throws {
        guard sqlite3_bind_int64(handle, index, Int64(value)) == SQLITE_OK else {
            throw failure
        }
    }

    func bind(_ value: String, at index: Int32) throws {
        guard sqlite3_bind_text(handle, index, value, -1, sqliteTransient) == SQLITE_OK else {
            throw failure
        }
    }

    func bind(_ bytes: UnsafeBufferPointer<UInt8>, in range: Range<Int>, at index: Int32) throws {
        let pointer: UnsafePointer<UInt8>? = bytes.isEmpty ? nil : bytes.baseAddress.map { $0 + range.lowerBound }
        guard sqlite3_bind_text(handle, index, pointer, Int32(range.count), sqliteTransient) == SQLITE_OK else {
            throw failure
        }
    }

    private var failure: SQLiteFailure {
        SQLiteFailure(reason: String(cString: sqlite3_errmsg(database)))
    }

    func text(_ column: Int32) -> String {
        guard let pointer = sqlite3_column_text(handle, column) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: pointer, count: Int(sqlite3_column_bytes(handle, column))), as: UTF8.self)
    }

    func integer(_ column: Int32) -> Int {
        Int(sqlite3_column_int64(handle, column))
    }
}
