import Foundation
import LichtpultKit

/// Counts on a COPY of the database what is a reminder photo. Prints only totals, no photos or places.
func purposeStatistics(_ db: URL, _ modelFolder: URL) throws {
    guard !db.path.hasPrefix(URL.applicationSupportDirectory.path) else { print("Pass a copy of the database."); exit(2) }
    let s = try Store(url: db), items = try s.items(), v = try s.vectors(.siglip), m = try SigLIP(.base, folder: modelFolder)
    let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    let texts = try PurposeTexts(dim: 768) { try m.embed(text: $0) }
    for x in [0.0, 0.5, 1.0] {
        var o = Purpose.Options(); o.strictness = x
        let t = Date(), r = Purpose.find(items, v, texts, o), d = Date().timeIntervalSince(t), all = r.motif.keys.map { byID[$0]! }, stacks = r.occasions.filter { $0.year == nil }
        print("Strictness \(x): \(all.count) photos, \(all.reduce(0) { $0 + $1.bytes } / 1_000_000) MB, Apple signal \(all.count { $0.metrics?.utility == true }), occasions \(stacks.count) with \(stacks.reduce(0) { $0 + $1.ids.count }) photos, largest \(stacks.first?.ids.count ?? 0), rows \(r.occasions.count), held back \(r.held.count), \(String(format: "%.2f", d)) s")
        if x == 0.5 { for a in Motif.all { let i = all.filter { r.motif[$0.id] == a.id }; if !i.isEmpty { print("   \(a.title): \(i.count), Apple signal \(i.count { $0.metrics?.utility == true })") } } }
        // Cross-check: favorites are memories by the user's own choice. How many would be found without the protection?
        let fav = items.filter(\.favorite), open = fav.map { i -> Item in var j = i; j.favorite = false; return j }
        print("   Favorites hit (without protection): \(Purpose.find(open, v, texts, o).motif.count) of \(fav.count { $0.kind == .photo && !$0.screenshot && $0.metrics?.faces == 0 })")
    }
    // Learning: a kept photo must protect its close relatives.
    let r = Purpose.find(items, v, texts); if let g = r.occasions.first, let q = v.vector(g.ids[0]) {
        let near = v.nearest(to: q, limit: 400).filter { $0.score > 0.9 && r.motif[$0.id] != nil }.map(\.id)
        let k = Purpose.find(items, v, texts, lessons: [Lesson(id: g.ids[0], keep: true, vector: q)], keep: [g.ids[0]]), w = Purpose.find(items, v, texts, lessons: [Lesson(id: g.ids[0], keep: false, vector: q)])
        print("Learning: close relatives \(near.count), left after keep \(near.count { k.motif[$0] != nil }); suggestions in total \(r.motif.count), after keep \(k.motif.count), after remove \(w.motif.count)")
    }
    for l in [Float(0.75), 0.8, 0.85, 0.9] { let c = r.occasions.prefix(60).map { g in v.nearest(to: VectorMath.center(g.ids.compactMap(v.vector)), limit: 2000).count { $0.score > l } }.sorted(); print("More like this from \(l): Median \(c[c.count / 2]), largest \(c.last!)") }
}
