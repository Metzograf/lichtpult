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
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw error() }
        try exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA secure_delete=ON;")
        try exec("""
        CREATE TABLE IF NOT EXISTS items(id TEXT PRIMARY KEY, data BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS vectors(id TEXT, kind TEXT, data BLOB NOT NULL, PRIMARY KEY(id, kind));
        CREATE TABLE IF NOT EXISTS marks(id TEXT PRIMARY KEY, mark TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS deletions(at REAL NOT NULL, count INTEGER NOT NULL, bytes INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS lessons(id TEXT, kind TEXT, keep INTEGER NOT NULL, at REAL NOT NULL, data BLOB NOT NULL, PRIMARY KEY(id, kind));
        CREATE TABLE IF NOT EXISTS decisions(id TEXT PRIMARY KEY, keep INTEGER NOT NULL, weight REAL NOT NULL, at REAL NOT NULL, item BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS decision_vectors(id TEXT, kind TEXT, data BLOB NOT NULL, PRIMARY KEY(id, kind));
        CREATE TABLE IF NOT EXISTS preferences(grp TEXT, win TEXT, lose TEXT, at REAL NOT NULL, data BLOB NOT NULL, PRIMARY KEY(grp, win, lose));
        CREATE INDEX IF NOT EXISTS preferences_win ON preferences(win);
        CREATE INDEX IF NOT EXISTS preferences_lose ON preferences(lose);
        """)
        // Bis Version 1.2 behielten Lektionen die Kennung gelöschter Bilder.
        try exec("UPDATE lessons SET id='entfernt-'||hex(randomblob(16)) WHERE id NOT LIKE 'entfernt-%' AND id NOT IN (SELECT id FROM items)")
        clearJournal()
    }
    /// Gelöschtes steht sonst noch lesbar in der WAL-Datei. Gelingt es gerade nicht, holt es der nächste Start nach.
    private func clearJournal() { lock.lock(); defer { lock.unlock() }; try? exec("PRAGMA wal_checkpoint(TRUNCATE)") }
    deinit { sqlite3_close_v2(db) }

    private func error() -> Failure { Failure(errorDescription: L("Database: \(String(cString: sqlite3_errmsg(db)))")) }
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
        // Leere Werte liefert SQLite als nil, auch aus einer beschädigten Datenbank.
        guard let p = sqlite3_column_blob(s, i) else { return Data() }
        return Data(bytes: p, count: Int(sqlite3_column_bytes(s, i)))
    }
    private func string(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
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
                    if let before, !before.isSameFile(as: item) {
                        try run("DELETE FROM marks WHERE id=? AND mark='out'", { self.text($0, 1, item.id) })
                        try run("DELETE FROM vectors WHERE id=?", { self.text($0, 1, item.id) })
                        for t in ["lessons", "decisions", "decision_vectors"] { try run("DELETE FROM \(t) WHERE id=?", { self.text($0, 1, item.id) }) }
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
            index.set(self.string(s, 0), self.column(s, 1).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) })
        })
        return index
    }

    public func vectorCounts() throws -> [VectorKind: Int] {
        lock.lock(); defer { lock.unlock() }
        var out: [VectorKind: Int] = [:]
        try run("SELECT kind, COUNT(*) FROM vectors GROUP BY kind", row: { s in if let k = VectorKind(rawValue: self.string(s, 0)) { out[k] = Int(sqlite3_column_int64(s, 1)) } })
        return out
    }

    /// Entfernt nur Einträge aus dieser Datenbank, niemals Bilder. Gelerntes bleibt, verliert aber jeden Verweis auf das Bild.
    public func forget(_ ids: [String]) throws {
        try transaction {
            for id in ids { for t in ["items", "vectors", "marks"] { try run("DELETE FROM \(t) WHERE id=?", { self.text($0, 1, id) }) } }
            for id in ids {
                let alias = "entfernt-\(UUID().uuidString)"
                for (t, c) in [("lessons", "id"), ("decisions", "id"), ("decision_vectors", "id"), ("preferences", "grp"), ("preferences", "win"), ("preferences", "lose")] {
                    try run("UPDATE \(t) SET \(c)=? WHERE \(c)=?", { self.text($0, 1, alias); self.text($0, 2, id) })
                }
            }
        }
        if !ids.isEmpty { clearJournal() }
    }
    /// Zum Lernen reichen Messwerte, Maße und der Tag. Name, Kennung, Serie und Uhrzeit kommen nicht in den Datensatz.
    private static func slim(_ i: Item) -> Item {
        let day = i.created.map { Date(timeIntervalSince1970: (($0.timeIntervalSince1970 / 86400).rounded(.down) + 0.5) * 86400) }
        var s = Item(id: "", name: "", created: day, modified: nil, width: i.width, height: i.height, favorite: i.favorite)
        s.state = i.state; s.metrics = i.metrics; return s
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
            out.append(Lesson(id: self.string(s, 0), keep: sqlite3_column_int64(s, 1) == 1, vector: self.column(s, 2).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }))
        })
        return out
    }
    public func forgetLessons() throws {
        try transaction { for t in ["lessons", "decisions", "decision_vectors", "preferences"] { try exec("DELETE FROM \(t)") } }
        clearJournal()
    }

    /// Entscheidungen für das persönliche Modell. `nil` nimmt eine zurück. Auch sie überdauern das Löschen des Bildes.
    public func decide(_ c: [String: Decision?], kind: VectorKind, at: Date = Date()) throws {
        let enc = JSONEncoder()
        try transaction {
            for (id, d) in c {
                for t in ["decisions", "decision_vectors"] { try run("DELETE FROM \(t) WHERE id=?", { self.text($0, 1, id) }) }
                guard let d else { continue }
                let raw = try enc.encode(Self.slim(d.item)), v = d.vector.withUnsafeBytes { Data($0) }
                try run("INSERT INTO decisions VALUES(?,?,?,?,?)", { self.text($0, 1, id); sqlite3_bind_int64($0, 2, d.keep ? 1 : 0); sqlite3_bind_double($0, 3, Double(d.weight)); sqlite3_bind_double($0, 4, at.timeIntervalSince1970); self.blob($0, 5, raw) })
                if !d.vector.isEmpty { try run("INSERT INTO decision_vectors VALUES(?,?,?)", { self.text($0, 1, id); self.text($0, 2, kind.rawValue); self.blob($0, 3, v) }) }
            }
        }
    }
    /// Die jüngsten Entscheidungen. Der Vektor kommt vom gewünschten Modell, wenn es das Bild kennt, sonst ist er leer.
    public func decisions(_ kind: VectorKind, limit: Int = 4000) throws -> [Decision] {
        lock.lock(); defer { lock.unlock() }
        var out: [Decision] = []; let dec = JSONDecoder()
        try run("SELECT d.item, d.keep, d.weight, COALESCE(a.data, b.data), d.id FROM decisions d LEFT JOIN vectors a ON a.id=d.id AND a.kind=?1 LEFT JOIN decision_vectors b ON b.id=d.id AND b.kind=?1 ORDER BY d.at DESC LIMIT ?2",
                { self.text($0, 1, kind.rawValue); sqlite3_bind_int64($0, 2, Int64(limit)) }, row: { s in
            guard var i = try? dec.decode(Item.self, from: self.column(s, 0)) else { return }
            i.id = self.string(s, 4)
            let v = sqlite3_column_type(s, 3) == SQLITE_NULL ? [] : self.column(s, 3).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            out.append(Decision(item: i, vector: v, keep: sqlite3_column_int64(s, 1) == 1, weight: Float(sqlite3_column_double(s, 2))))
        })
        return out
    }
    /// Bilder in der Ablage, die vor einem Zeitpunkt einzeln und nicht in einem Schwung dort landeten
    public func singleOuts(before: Date) throws -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        var out = Set<String>()
        try run("SELECT id FROM decisions WHERE keep=0 AND at<? AND at IN (SELECT at FROM decisions GROUP BY at HAVING count(*)=1) AND id IN (SELECT id FROM marks WHERE mark='out')",
                { sqlite3_bind_double($0, 1, before.timeIntervalSince1970) }, row: { s in out.insert(self.string(s, 0)) })
        return out
    }
    /// Ersetzt, was aus den genannten Strecken gelernt wurde.
    public func prefer(_ new: [Preference], groups: [String], at: Date = Date()) throws {
        let enc = JSONEncoder()
        try transaction {
            for g in groups { try run("DELETE FROM preferences WHERE grp=?", { self.text($0, 1, g) }) }
            for p in new {
                let raw = try enc.encode(Preference(win: Self.slim(p.win), lose: Self.slim(p.lose), weight: p.weight, group: ""))
                try run("INSERT OR REPLACE INTO preferences VALUES(?,?,?,?,?)", { self.text($0, 1, p.group); self.text($0, 2, p.win.id); self.text($0, 3, p.lose.id); sqlite3_bind_double($0, 4, at.timeIntervalSince1970); self.blob($0, 5, raw) })
            }
        }
    }
    public func preferences(limit: Int = 6000) throws -> [Preference] {
        lock.lock(); defer { lock.unlock() }
        var out: [Preference] = []; let dec = JSONDecoder()
        try run("SELECT data, grp, win, lose FROM preferences ORDER BY at DESC LIMIT ?", { sqlite3_bind_int64($0, 1, Int64(limit)) }, row: { s in
            guard var p = try? dec.decode(Preference.self, from: self.column(s, 0)) else { return }
            p.group = self.string(s, 1); p.win.id = self.string(s, 2); p.lose.id = self.string(s, 3); out.append(p)
        })
        return out
    }
    /// Ob Markierungen aus früheren Versionen schon als Entscheidungen übernommen sind
    public var adopted: Bool {
        get { lock.lock(); defer { lock.unlock() }; var v = 0; try? run("PRAGMA user_version", row: { v = Int(sqlite3_column_int64($0, 0)) }); return v >= 1 }
        set { lock.lock(); defer { lock.unlock() }; try? exec("PRAGMA user_version=\(newValue ? 1 : 0)") }
    }

    public func marks() throws -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        var out: [String: String] = [:]
        try run("SELECT id, mark FROM marks", row: { s in out[self.string(s, 0)] = self.string(s, 1) })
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
