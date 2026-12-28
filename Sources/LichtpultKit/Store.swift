import Foundation
import SQLite3

/// Lokale Datenbank: Messwerte, Vektoren und deine Markierungen. Bilder selbst werden nie kopiert.
public final class Store: @unchecked Sendable {
    public enum VectorKind: String, Sendable { case vision, siglip, so400m = "siglip-so400m" }
    struct Failure: LocalizedError { let errorDescription: String? }

    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw error() }
        try exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;")
        try exec("""
        CREATE TABLE IF NOT EXISTS items(id TEXT PRIMARY KEY, data BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS vectors(id TEXT, kind TEXT, data BLOB NOT NULL, PRIMARY KEY(id, kind));
        CREATE TABLE IF NOT EXISTS marks(id TEXT PRIMARY KEY, mark TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS deletions(at REAL NOT NULL, count INTEGER NOT NULL, bytes INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS lessons(id TEXT, kind TEXT, keep INTEGER NOT NULL, at REAL NOT NULL, data BLOB NOT NULL, PRIMARY KEY(id, kind));
        """)
    }
    deinit { sqlite3_close_v2(db) }

    private func error() -> Failure { Failure(errorDescription: "Datenbank: " + String(cString: sqlite3_errmsg(db))) }
    private func exec(_ sql: String) throws { guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error() } }

    private func run(_ sql: String, _ bind: (OpaquePointer) -> Void = { _ in }, row: (OpaquePointer) -> Void = { _ in }) throws {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { throw error() }
        defer { sqlite3_finalize(s) }
        bind(s)
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: row(s)
            case SQLITE_DONE: return
            default: throw error()
            }
        }
    }
    private func text(_ s: OpaquePointer, _ i: Int32, _ v: String) { sqlite3_bind_text(s, i, v, -1, Self.transient) }
    private func blob(_ s: OpaquePointer, _ i: Int32, _ d: Data) {
        _ = d.withUnsafeBytes { sqlite3_bind_blob(s, i, $0.baseAddress, Int32(d.count), Self.transient) }
    }
    private func column(_ s: OpaquePointer, _ i: Int32) -> Data {
        Data(bytes: sqlite3_column_blob(s, i), count: Int(sqlite3_column_bytes(s, i)))
    }
    private func transaction(_ body: () throws -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        try exec("BEGIN")
        do { try body(); try exec("COMMIT") } catch { try? exec("ROLLBACK"); throw error }
    }

    public func items() throws -> [Item] {
        lock.lock(); defer { lock.unlock() }
        var out: [Item] = []
        let dec = JSONDecoder()
        try run("SELECT data FROM items", row: { s in if let i = try? dec.decode(Item.self, from: self.column(s, 0)) { out.append(i) } })
        return out
    }

    /// `clearingStaleMarks`: Hat sich eine Datei geändert, verfallen Löschmarke und alte Vektoren in derselben Transaktion.
    public func save(_ batch: [(Item, [VectorKind: [Float]])], clearingStaleMarks: Bool = false) throws {
        let enc = JSONEncoder(), dec = JSONDecoder()
        try transaction {
            for (item, vectors) in batch {
                let d = try enc.encode(item)
                if clearingStaleMarks {
                    var before: Item?
                    try run("SELECT data FROM items WHERE id=?", { self.text($0, 1, item.id) }, row: { before = try? dec.decode(Item.self, from: self.column($0, 0)) })
                    if let before, before.modified != item.modified {
                        try run("DELETE FROM marks WHERE id=? AND mark='out'", { self.text($0, 1, item.id) })
                        try run("DELETE FROM vectors WHERE id=?", { self.text($0, 1, item.id) })
                        try run("DELETE FROM lessons WHERE id=?", { self.text($0, 1, item.id) })
                    }
                }
                try run("INSERT OR REPLACE INTO items VALUES(?,?)", { self.text($0, 1, item.id); self.blob($0, 2, d) })
                for (k, v) in vectors {
                    let raw = v.withUnsafeBytes { Data($0) }
                    try run("INSERT OR REPLACE INTO vectors VALUES(?,?,?)", { self.text($0, 1, item.id); self.text($0, 2, k.rawValue); self.blob($0, 3, raw) })
                }
            }
        }
    }

    public func vectors(_ kind: VectorKind, dim: Int = 768) throws -> VectorIndex {
        lock.lock(); defer { lock.unlock() }
        var index = VectorIndex(dim: dim)
        try run("SELECT id, data FROM vectors WHERE kind=?", { self.text($0, 1, kind.rawValue) }, row: { s in
            index.set(String(cString: sqlite3_column_text(s, 0)), self.column(s, 1).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) })
        })
        return index
    }

    public func vectorCounts() throws -> [VectorKind: Int] {
        lock.lock(); defer { lock.unlock() }
        var out: [VectorKind: Int] = [:]
        try run("SELECT kind, COUNT(*) FROM vectors GROUP BY kind", row: { s in if let k = VectorKind(rawValue: String(cString: sqlite3_column_text(s, 0))) { out[k] = Int(sqlite3_column_int64(s, 1)) } })
        return out
    }

    /// Entfernt nur Einträge aus dieser Datenbank, niemals Bilder.
    public func forget(_ ids: [String]) throws {
        try transaction {
            for id in ids { for t in ["items", "vectors", "marks"] { try run("DELETE FROM \(t) WHERE id=?", { self.text($0, 1, id) }) } }
        }
    }

    public struct Deleted: Equatable, Sendable { public var count = 0; public var bytes: Int64 = 0; public var since: Date?; public init() {} }

    /// Nur für die Bilanz. Wird nach jedem erfolgreichen Löschen geschrieben.
    public func logDeletion(count: Int, bytes: Int64, at: Date = Date()) throws {
        lock.lock(); defer { lock.unlock() }
        try run("INSERT INTO deletions VALUES(?,?,?)", { sqlite3_bind_double($0, 1, at.timeIntervalSince1970); sqlite3_bind_int64($0, 2, Int64(count)); sqlite3_bind_int64($0, 3, bytes) })
    }
    public func deleted() throws -> Deleted {
        lock.lock(); defer { lock.unlock() }
        var d = Deleted()
        try run("SELECT COALESCE(SUM(count),0), COALESCE(SUM(bytes),0), MIN(at) FROM deletions", row: { s in
            d.count = Int(sqlite3_column_int64(s, 0)); d.bytes = sqlite3_column_int64(s, 1)
            if d.count > 0 { d.since = Date(timeIntervalSince1970: sqlite3_column_double(s, 2)) }
        })
        return d
    }

    /// Entscheidungen zu Zweckfotos. Sie bleiben auch nach dem Löschen eines Bildes, sonst wäre das Gelernte gleich wieder weg.
    public func learn(_ new: [Lesson], forget: [String] = [], kind: VectorKind, at: Date = Date()) throws {
        try transaction {
            for id in forget { try run("DELETE FROM lessons WHERE id=?", { self.text($0, 1, id) }) }
            for l in new {
                let raw = l.vector.withUnsafeBytes { Data($0) }
                try run("INSERT OR REPLACE INTO lessons VALUES(?,?,?,?,?)", { self.text($0, 1, l.id); self.text($0, 2, kind.rawValue); sqlite3_bind_int64($0, 3, l.keep ? 1 : 0); sqlite3_bind_double($0, 4, at.timeIntervalSince1970); self.blob($0, 5, raw) })
            }
        }
    }
    /// Die jüngsten Entscheidungen für ein Modell
    public func lessons(_ kind: VectorKind, limit: Int = 800) throws -> [Lesson] {
        lock.lock(); defer { lock.unlock() }
        var out: [Lesson] = []
        try run("SELECT id, keep, data FROM lessons WHERE kind=? ORDER BY at DESC LIMIT ?", { self.text($0, 1, kind.rawValue); sqlite3_bind_int64($0, 2, Int64(limit)) }, row: { s in
            out.append(Lesson(id: String(cString: sqlite3_column_text(s, 0)), keep: sqlite3_column_int64(s, 1) == 1, vector: self.column(s, 2).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }))
        })
        return out
    }
    public func forgetLessons() throws { lock.lock(); defer { lock.unlock() }; try exec("DELETE FROM lessons") }

    public func marks() throws -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        var out: [String: String] = [:]
        try run("SELECT id, mark FROM marks", row: { s in out[String(cString: sqlite3_column_text(s, 0))] = String(cString: sqlite3_column_text(s, 1)) })
        return out
    }

    public func setMarks(_ changes: [String: String?]) throws {
        try transaction {
            for (id, m) in changes {
                if let m { try run("INSERT OR REPLACE INTO marks VALUES(?,?)", { self.text($0, 1, id); self.text($0, 2, m) }) }
                else { try run("DELETE FROM marks WHERE id=?", { self.text($0, 1, id) }) }
            }
        }
    }
}
