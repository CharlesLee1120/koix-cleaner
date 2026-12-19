// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import SQLite3

/// Minimal SQLite wrapper replacing the FMDatabase calls of Owl2Manager+Database.
/// Not thread safe: Owl only touches the database from the main thread.
final class OWLDatabase {
    private var handle: OpaquePointer?
    let path: String

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(path: String) {
        self.path = path
    }

    deinit { close() }

    var isOpen: Bool { handle != nil }

    @discardableResult
    func open() -> Bool {
        if handle != nil { return true }
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else {
            if let db { sqlite3_close(db) }
            return false
        }
        handle = db
        // Both the main app (UI) and the status bar monitor (engine) open this file.
        sqlite3_busy_timeout(db, 3000)
        return true
    }

    func close() {
        if let handle { sqlite3_close(handle) }
        handle = nil
    }

    var lastErrorMessage: String {
        guard let handle, let message = sqlite3_errmsg(handle) else { return "not open" }
        return String(cString: message)
    }

    var lastErrorCode: Int32 {
        guard let handle else { return -1 }
        return sqlite3_errcode(handle)
    }

    private func prepare(_ sql: String, _ args: [Any?]) -> OpaquePointer? {
        guard let handle else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            NSLog("Owl db prepare failed: \(lastErrorMessage) sql: \(sql)")
            return nil
        }
        for (offset, value) in args.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case nil:
                sqlite3_bind_null(statement, index)
            case let b as Bool:
                sqlite3_bind_int64(statement, index, b ? 1 : 0)
            case let i as Int:
                sqlite3_bind_int64(statement, index, Int64(i))
            case let i as Int64:
                sqlite3_bind_int64(statement, index, i)
            case let n as NSNumber:
                if CFNumberIsFloatType(n) {
                    sqlite3_bind_double(statement, index, n.doubleValue)
                } else {
                    sqlite3_bind_int64(statement, index, n.int64Value)
                }
            case let d as Double:
                sqlite3_bind_double(statement, index, d)
            case let s as String:
                sqlite3_bind_text(statement, index, s, -1, Self.transient)
            default:
                sqlite3_bind_text(statement, index, "\(value!)", -1, Self.transient)
            }
        }
        return statement
    }

    /// `executeUpdate:`
    @discardableResult
    func execute(_ sql: String, _ args: Any?...) -> Bool {
        guard let statement = prepare(sql, args) else { return false }
        defer { sqlite3_finalize(statement) }
        let result = sqlite3_step(statement)
        return result == SQLITE_DONE || result == SQLITE_ROW
    }

    /// `executeQuery:` returning every row as a column-name dictionary.
    func query(_ sql: String, _ args: Any?...) -> [[String: Any]]? {
        guard let statement = prepare(sql, args) else { return nil }
        defer { sqlite3_finalize(statement) }
        var rows: [[String: Any]] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else { return rows.isEmpty ? nil : rows }
            var row: [String: Any] = [:]
            for column in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, column))
                switch sqlite3_column_type(statement, column) {
                case SQLITE_INTEGER:
                    row[name] = NSNumber(value: sqlite3_column_int64(statement, column))
                case SQLITE_FLOAT:
                    row[name] = NSNumber(value: sqlite3_column_double(statement, column))
                case SQLITE_TEXT:
                    row[name] = String(cString: sqlite3_column_text(statement, column))
                case SQLITE_BLOB:
                    if let bytes = sqlite3_column_blob(statement, column) {
                        row[name] = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
                    }
                default:
                    break
                }
            }
            rows.append(row)
        }
        return rows
    }
}
