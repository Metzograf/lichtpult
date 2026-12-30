import Foundation
@testable import LichtpultKit

/// Tests the personal model on a COPY of the database with simulated preferences and real favorites. Prints only totals.
func tasteStatistics(_ db: URL) throws {
    guard !db.path.hasPrefix(URL.applicationSupportDirectory.path) else { print("Pass a copy of the database."); exit(2) }
    let s = try Store(url: db), v = try s.vectors(.siglip)
    let items = try s.items().filter { $0.kind == .photo && $0.state == .analyzed && !$0.screenshot && v.row[$0.id] != nil }.sorted { $0.id < $1.id }
    var rng = Seeded(s: 7)
    func dec(_ i: Item, _ keep: Bool) -> Decision { Decision(item: i, vector: v.vector(i.id)!, keep: keep) }
    func evaluate(_ name: String, _ gone: (Item) -> Bool, noise: Double = 0) {
        let g = items.filter(gone), k = items.filter { !gone($0) }
        for n in [25, 50, 100, 200, 400] where g.count > n * 2 {
            var real: [Double] = [], said: [Double] = [], hits: [Double] = []; var time = 0.0
            for _ in 0..<4 {
                let a = g.shuffled(using: &rng), b = k.shuffled(using: &rng), used = Set((a.prefix(n) + b.prefix(n)).map(\.id))
                let d = a.prefix(n).map { dec($0, Double.random(in: 0...1, using: &rng) < noise) } + b.prefix(n).map { dec($0, Double.random(in: 0...1, using: &rng) >= noise) }
                let bg = items.shuffled(using: &rng).filter { !used.contains($0.id) }.prefix(800).map { ($0, v.vector($0.id)!) }
                let t = Date(); guard let m = Taste.train(d, background: bg) else { continue }; time = Date().timeIntervalSince(t)
                let days = Set(d.map { Int(($0.item.created ?? .distantPast).timeIntervalSince1970 / 86400) })
                let test = items.filter { !used.contains($0.id) && !days.contains(Int(($0.created ?? .distantPast).timeIntervalSince1970 / 86400)) }
                let sc = m.values(test, v), order = test.sorted { sc[$0.id]! > sc[$1.id]! }
                real.append(Taste.auc(test.map { sc[$0.id]! }, test.map(gone))); said.append(m.quality); hits.append(Double(order.prefix(100).count(where: gone)) / 100)
            }
            if !real.isEmpty { let c = Double(real.count); print(String(format: "%@ with %d each: real %.2f, self-reported %.2f (%.2f to %.2f), top 100 right %.0f %%, %.2f s", name, n, real.reduce(0, +) / c, said.reduce(0, +) / c, said.min()!, said.max()!, hits.reduce(0, +) / c * 100, time)) }
        }
    }
    evaluate("utility photos out", { $0.metrics?.utility == true })
    evaluate("utility photos out, 15 % mistakes", { $0.metrics?.utility == true }, noise: 0.15)
    evaluate("not a favorite (real choice)", { !$0.favorite })
    var z = Seeded(s: 3); evaluate("chance", { _ in Bool.random(using: &z) })
    // Scenes: simulated preferences
    let g = Grouping.series(items, try s.vectors(.vision)).filter { $0.ids.count > 1 }.shuffled(using: &rng), by = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    func play(_ like: (Item) -> Float, _ n: Int) -> [Preference] { g.prefix(n).flatMap { x -> [Preference] in let i = x.ids.compactMap { by[$0] }, w = i.max { like($0) < like($1) }!; return i.filter { $0.id != w.id }.map { Preference(win: w, lose: $0, weight: 1, group: x.id) } } }
    for (name, like) in [("brightness and contrast", { (i: Item) in i.metrics!.mean * 3 + i.metrics!.std * 4 }), ("fixed rating", { Float(Judge.quality($0)) }), ("chance", { Float($0.id.hashValue % 1000) })] as [(String, (Item) -> Float)] {
        for n in [15, 40, 150] { if let r = PickRule.train(play(like, n)) { print(String(format: "Scenes by %@, %d: learned %.2f, fixed %.2f, adopted %@", name, n, r.quality, r.before, r.isBetter ? "yes" : "no"), r.changes) } }
    }
}
struct Seeded: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
