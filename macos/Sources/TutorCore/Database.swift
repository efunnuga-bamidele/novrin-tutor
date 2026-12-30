import Foundation
import SQLite3

/// SQLite, as little of it as is needed.
final class Database {
    struct Fault: Error, LocalizedError {
        let code: Int32, text: String
        var isDamage: Bool { [SQLITE_CORRUPT, SQLITE_NOTADB].contains(code & 0xFF) }
        var errorDescription: String? { text }
    }
    enum Value { case int(Int64), text(String), blob([UInt8]), real(Double), null }
    struct Row {
        fileprivate let s: OpaquePointer
        func int(_ n: Int32) -> Int64 { sqlite3_column_int64(s, n) }
        func real(_ n: Int32) -> Double { sqlite3_column_double(s, n) }
        func text(_ n: Int32) -> String { sqlite3_column_text(s, n).map { String(cString: $0) } ?? "" }
        func optional(_ n: Int32) -> String? { sqlite3_column_type(s, n) == SQLITE_NULL ? nil : text(n) }
        func isNull(_ n: Int32) -> Bool { sqlite3_column_type(s, n) == SQLITE_NULL }
        func blob(_ n: Int32) -> UnsafeRawBufferPointer { UnsafeRawBufferPointer(start: sqlite3_column_blob(s, n), count: Int(sqlite3_column_bytes(s, n))) }
    }
    private var db: OpaquePointer?
    private var kept: [String: OpaquePointer] = [:]
    private static let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(_ url: URL, readOnly: Bool = false) throws {
        let r = sqlite3_open_v2(url.path, &db, (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE) | SQLITE_OPEN_FULLMUTEX, nil)
        guard r == SQLITE_OK else { let f = fault(r); sqlite3_close_v2(db); db = nil; throw f }
        sqlite3_extended_result_codes(db, 1)
        sqlite3_busy_timeout(db, 5_000)
        // What SQLite needs for sorting stays in memory: a temporary file would hold texts too
        try run("pragma temp_store=memory")
    }
    deinit { close() }
    func close() { for s in kept.values { sqlite3_finalize(s) }; kept = [:]; if let d = db { sqlite3_close_v2(d) }; db = nil }
    /// The one call that is allowed while another thread uses it.
    func interrupt() { if let db { sqlite3_interrupt(db) } }
    private func fault(_ code: Int32) -> Fault { Fault(code: code, text: db.map { String(cString: sqlite3_errmsg($0)) } ?? "The file cannot be opened.") }

    private func statement(_ sql: String) throws -> OpaquePointer {
        if let s = kept[sql] { return s }
        guard db != nil else { throw Fault(code: SQLITE_MISUSE, text: "The file is closed.") }
        var s: OpaquePointer?
        let r = sqlite3_prepare_v3(db, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &s, nil)
        guard r == SQLITE_OK, let s else { throw fault(r) }
        if kept.count > 80 { for x in kept.values { sqlite3_finalize(x) }; kept = [:] }
        kept[sql] = s
        return s
    }
    func query(_ sql: String, _ values: [Value] = [], _ body: (Row) throws -> Void) throws {
        let s = try statement(sql)
        defer { sqlite3_reset(s); sqlite3_clear_bindings(s) }
        for (n, v) in values.enumerated() {
            let k = Int32(n + 1)
            switch v {
            case .int(let x): sqlite3_bind_int64(s, k, x)
            case .real(let x): sqlite3_bind_double(s, k, x)
            case .text(let x): sqlite3_bind_text(s, k, x, Int32(x.utf8.count), Self.copy)
            case .blob(let x): _ = x.withUnsafeBytes { sqlite3_bind_blob(s, k, $0.baseAddress, Int32($0.count), Self.copy) }
            case .null: sqlite3_bind_null(s, k)
            }
        }
        while true {
            let r = sqlite3_step(s)
            if r == SQLITE_ROW { try body(Row(s: s)) } else if r == SQLITE_DONE { return } else { throw fault(r) }
        }
    }
    func run(_ sql: String, _ values: [Value] = []) throws { try query(sql, values) { _ in } }
    func number(_ sql: String, _ values: [Value] = []) throws -> Int64 { var x: Int64 = 0; try query(sql, values) { x = $0.int(0) }; return x }
    func string(_ sql: String, _ values: [Value] = []) throws -> String? { var x: String?; try query(sql, values) { x = $0.optional(0) }; return x }
    var changes: Int32 { sqlite3_changes(db) }
    var newRow: Int64 { sqlite3_last_insert_rowid(db) }
    /// All or nothing.
    func whole<T>(_ body: () throws -> T) throws -> T {
        try run("begin immediate")
        do { let x = try body(); try run("commit"); return x } catch { try? run("rollback"); throw error }
    }
}
