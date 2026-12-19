// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import SQLite3

// Minimal SQLite3 wrapper replacing the FMDB calls of LemonPrivacyClean.

private let PVSQLiteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// One row of a query result; columns are looked up by (case-insensitive) name like FMResultSet.
struct PVSQLiteRow {
    fileprivate let statement: OpaquePointer
    fileprivate let columns: [String: Int32]

    func string(_ column: String) -> String? {
        guard let index = columns[column.lowercased()],
              sqlite3_column_type(statement, index) != SQLITE_NULL,
              let text = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: text)
    }

    func int(_ column: String) -> Int {
        guard let index = columns[column.lowercased()] else { return 0 }
        return Int(sqlite3_column_int64(statement, index))
    }
}

final class PVSQLiteDatabase {
    private var handle: OpaquePointer?
    let databasePath: String

    /// Opens an existing database read/write (never creates one, unlike FMDB's default open).
    init?(path: String) {
        databasePath = path
        var db: OpaquePointer?
        let result = sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil)
        guard result == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            NSLog("[privacy] sqlite open failed %@ (%d)", path, result)
            return nil
        }
        handle = db
        sqlite3_busy_timeout(db, 3000)
    }

    deinit { close() }

    var lastErrorCode: Int32 { handle.map { sqlite3_errcode($0) } ?? SQLITE_MISUSE }
    var lastErrorMessage: String {
        guard let handle, let message = sqlite3_errmsg(handle) else { return "database closed" }
        return String(cString: message)
    }

    func close() {
        if let handle { sqlite3_close(handle) }
        handle = nil
    }

    private func prepare(_ sql: String, _ arguments: [String?]) -> OpaquePointer? {
        guard let handle else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            NSLog("[privacy] sqlite prepare failed: %@", lastErrorMessage)
            return nil
        }
        for (i, argument) in arguments.enumerated() {
            if let argument {
                sqlite3_bind_text(statement, Int32(i + 1), argument, -1, PVSQLiteTransient)
            } else {
                sqlite3_bind_null(statement, Int32(i + 1))
            }
        }
        return statement
    }

    /// Port of -executeQuery: + while([rs next]).
    func query(_ sql: String, _ arguments: [String?] = [], row: (PVSQLiteRow) -> Void) {
        guard let statement = prepare(sql, arguments) else { return }
        defer { sqlite3_finalize(statement) }
        var columns: [String: Int32] = [:]
        for i in 0..<sqlite3_column_count(statement) {
            if let name = sqlite3_column_name(statement, i) {
                columns[String(cString: name).lowercased()] = i
            }
        }
        while sqlite3_step(statement) == SQLITE_ROW {
            row(PVSQLiteRow(statement: statement, columns: columns))
        }
    }

    /// Port of -executeUpdate:.
    @discardableResult
    func executeUpdate(_ sql: String, _ arguments: [String?] = []) -> Bool {
        guard let statement = prepare(sql, arguments) else { return false }
        defer { sqlite3_finalize(statement) }
        let result = sqlite3_step(statement)
        return result == SQLITE_DONE || result == SQLITE_ROW
    }

    @discardableResult
    func beginTransaction() -> Bool { executeUpdate("BEGIN EXCLUSIVE TRANSACTION") }

    @discardableResult
    func commit() -> Bool { executeUpdate("COMMIT TRANSACTION") }
}
