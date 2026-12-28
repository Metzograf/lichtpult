import Foundation

public struct PhotoGroup: Identifiable, Hashable, Sendable {
    public var ids: [String]     // nach Aufnahmezeit
    public var best: String
    public var id: String { ids[0] }
    public var rest: [String] { ids.filter { $0 != best } }
}

public enum Grouping {
    public struct Options: Sendable, Equatable {
        /// Höchstabstand zwischen zwei Aufnahmen derselben Strecke
        public var gap: TimeInterval = 180
        public var seriesSimilarity: Float = 0.80
        public var duplicateSimilarity: Float = 0.97
        public init() {}
    }

    /// Strecken: zeitlich dicht beieinander und inhaltlich ähnlich.
    public static func series(_ items: [Item], _ vectors: VectorIndex, _ o: Options = .init(), pick: PickRule = .init()) -> [PhotoGroup] {
        let sorted = items.filter { $0.kind == .photo && $0.state == .analyzed && !$0.screenshot && $0.created != nil && vectors.row[$0.id] != nil }
            .sorted { ($0.created!, $0.id) < ($1.created!, $1.id) }
        var uf = UnionFind(sorted.count)
        for i in sorted.indices {
            // Auch über einen Ausreißer hinweg verbinden, etwa ein Blick zur Seite mitten in der Strecke.
            for j in stride(from: i - 1, through: max(0, i - 6), by: -1) where j >= 0 {
                if sorted[i].created!.timeIntervalSince(sorted[j].created!) > o.gap { break }
                let sameBurst = sorted[i].burst != nil && sorted[i].burst == sorted[j].burst
                if sameBurst || (vectors.similarity(sorted[i].id, sorted[j].id) ?? 0) >= o.seriesSimilarity { uf.union(i, j) }
            }
        }
        return uf.groups().sorted { ($0.count, $0.max()!) > ($1.count, $1.max()!) }.map { make($0.map { sorted[$0] }, pick) }
    }

    /// Fast identische Bilder, egal wann aufgenommen. Paare innerhalb einer Strecke stehen schon dort.
    public static func duplicates(_ items: [Item], _ vectors: VectorIndex, series: [PhotoGroup],
                                  judge: Judge, _ o: Options = .init(), pick: PickRule = .init()) -> [PhotoGroup] {
        var seriesOf: [String: Int] = [:]
        for (n, g) in series.enumerated() { for id in g.ids { seriesOf[id] = n } }
        var byRow: [Int: Item] = [:]
        for i in items where i.kind == .photo && i.state == .analyzed {
            // Schwarze und leere Bilder sehen alle gleich aus und wären ein einziges Riesen-Duplikat.
            if let f = judge.finding(for: i), [.black, .white, .blank].contains(f) { continue }
            if let r = vectors.row[i.id] { byRow[r] = i }
        }
        let rows = byRow.keys.sorted()
        let position = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1, $0) })
        var uf = UnionFind(rows.count)
        for (a, b) in vectors.pairs(among: rows, above: o.duplicateSimilarity) {
            let x = byRow[a]!, y = byRow[b]!
            if let s = seriesOf[x.id], s == seriesOf[y.id] { continue }
            guard abs(ratio(x) - ratio(y)) < 0.03 else { continue }
            uf.union(position[a]!, position[b]!)
        }
        return uf.groups().sorted { ($0.count, $0.max()!) > ($1.count, $1.max()!) }.map { g in make(g.map { byRow[rows[$0]]! }.sorted { ($0.created ?? .distantPast, $0.id) < ($1.created ?? .distantPast, $1.id) }, pick) }
    }

    static func ratio(_ i: Item) -> Double { Double(max(i.width, i.height)) / Double(max(1, min(i.width, i.height))) }

    static func make(_ items: [Item], _ pick: PickRule) -> PhotoGroup {
        PhotoGroup(ids: items.map(\.id), best: items.max { pick.quality($0) < pick.quality($1) }!.id)
    }
}

struct UnionFind {
    private var parent: [Int]
    init(_ n: Int) { parent = Array(0..<n) }
    mutating func find(_ i: Int) -> Int {
        var r = i
        while parent[r] != r { parent[r] = parent[parent[r]]; r = parent[r] }
        return r
    }
    mutating func union(_ a: Int, _ b: Int) { let x = find(a), y = find(b); if x != y { parent[max(x, y)] = min(x, y) } }
    mutating func groups() -> [[Int]] {
        var g: [Int: [Int]] = [:]
        for i in parent.indices { g[find(i), default: []].append(i) }
        return g.values.filter { $0.count > 1 }.map { $0.sorted() }
    }
}
