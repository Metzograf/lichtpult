import Foundation

public struct ScanProgress: Sendable {
    public var done = 0, total = 0
    public var perSecond: Double = 0
    public var remaining: TimeInterval? { perSecond > 0 && total > done ? Double(total - done) / perSecond : nil }
    public init() {}
}

/// Liest nur. Unveränderte Bilder werden übersprungen, ein abgebrochener Scan macht beim nächsten Mal weiter.
public struct PhotoScanner: Sendable {
    public typealias Batch = [(Item, [Store.VectorKind: [Float]])]
    public var source: any PhotoSource
    public var store: Store
    public var siglip: SigLIP?
    public var network: Bool
    public init(source: any PhotoSource, store: Store, siglip: SigLIP?, network: Bool) {
        self.source = source; self.store = store; self.siglip = siglip; self.network = network
    }

    public func run(known: [String: Item], withSiglip: Set<String>, gone: @Sendable ([String]) async -> Void,
                    update: @Sendable (Batch, ScanProgress) async -> Void) async throws {
        let listed = try await source.list()
        let present = Set(listed.map(\.id))
        let missing = known.keys.filter { !present.contains($0) }
        // Eine plötzlich leere Quelle heißt eher „Zugriff weg“ als „alles gelöscht“. Dann nichts vergessen.
        if !missing.isEmpty, !listed.isEmpty { 
            // Fehlt auf einmal viel, wurde eher die Mediathek gewechselt: nur ausblenden, Auswertung behalten.
            if missing.count <= max(50, known.count / 10) { try store.forget(missing) }
            await gone(missing)
        }

        let todo = listed.filter { i in
            guard let k = known[i.id], k.modified == i.modified else { return true }
            if k.favorite != i.favorite { return true }
            if k.needsBetterPreview || k.state == .failed { return network }
            return siglip != nil && !withSiglip.contains(i.id)
        }
        var p = ScanProgress(); p.total = listed.count; p.done = listed.count - todo.count
        await update([], p)
        let start = Date(); var processed = 0
        var batch: Batch = []

        try await withThrowingTaskGroup(of: (Item, [Store.VectorKind: [Float]]).self) { group in
            var it = todo.makeIterator()
            for _ in 0..<6 { if let n = it.next() { group.addTask { await analyze(n) } } }
            while let r = try await group.next() {
                try Task.checkCancellation()
                batch.append(r); processed += 1; p.done += 1
                if let n = it.next() { group.addTask { await analyze(n) } }
                if batch.count >= 40 {
                    try store.save(batch)
                    p.perSecond = Double(processed) / max(0.1, Date().timeIntervalSince(start))
                    await update(batch, p); batch = []
                }
            }
        }
        if !batch.isEmpty { try store.save(batch) }
        await update(batch, p)
    }

    func analyze(_ input: Item) async -> (Item, [Store.VectorKind: [Float]]) {
        var item = input
        if item.bytes == 0 { item.bytes = source.bytes(of: item.id) }
        let loaded = await source.image(item.id, edge: Quality.workingEdge, network: network)
        guard let cg = loaded.image else { item.state = loaded.inCloud ? .cloudOnly : .failed; return (item, [:]) }
        guard let out = await VisionAnalyzer.analyze(cg, isVideo: item.kind == .video) else { item.state = .failed; return (item, [:]) }
        item.metrics = out.metrics; item.state = .analyzed
        var v: [Store.VectorKind: [Float]] = [:]
        if let f = out.featurePrint { v[.vision] = f }
        if let s = siglip, let e = try? s.embed(image: cg) { v[.siglip] = e }
        return (item, v)
    }
}
