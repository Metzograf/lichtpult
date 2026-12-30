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
            if missing.count <= max(50, known.count / 10) { try store.forget(source.confirmedMissing(missing)) }
            await gone(missing)
        }

        let todo = listed.filter { i in
            guard let k = known[i.id], isUnchanged(k, i) else { return true }
            if k.favorite != i.favorite { return true }
            if k.needsBetterPreview || k.state == .failed { return network || (!source.isPhotosLibrary && k.state == .cloudOnly) }
            return siglip != nil && !withSiglip.contains(i.id)
        }
        var p = ScanProgress(); p.total = listed.count; p.done = listed.count - todo.count
        await update([], p)
        let haveVector = withSiglip, pathIDs = !source.isPhotosLibrary
        func save(_ b: Batch) throws { try store.save(b, clearingStaleMarks: pathIDs) }
        @Sendable func work(_ i: Item) async -> (Item, [Store.VectorKind: [Float]]) { await analyze(i, known: known[i.id], embedded: haveVector.contains(i.id)) }
        let start = Date(); var processed = 0
        var batch: Batch = []

        try await withThrowingTaskGroup(of: (Item, [Store.VectorKind: [Float]]).self) { group in
            var it = todo.makeIterator()
            for _ in 0..<6 { if let n = it.next() { group.addTask { await work(n) } } }
            while let r = try await group.next() {
                // Beim Anhalten geht nichts verloren, was schon ausgewertet ist.
                if Task.isCancelled { if !batch.isEmpty { try save(batch); await update(batch, p) }; throw CancellationError() }
                batch.append(r); processed += 1; p.done += 1
                if let n = it.next() { group.addTask { await work(n) } }
                if batch.count >= 40 {
                    try save(batch)
                    p.perSecond = Double(processed) / max(0.1, Date().timeIntervalSince(start))
                    await update(batch, p); batch = []
                }
            }
        }
        if !batch.isEmpty { try save(batch) }
        await update(batch, p)
    }

    private func isUnchanged(_ a: Item, _ b: Item) -> Bool { source.isPhotosLibrary ? a.modified == b.modified : a.isSameFile(as: b) }

    /// Vorhandene Ergebnisse werden nur durch bessere ersetzt: Lässt sich ein Bild gerade nicht laden, bleibt der alte Stand.
    func analyze(_ input: Item, known: Item?, embedded: Bool) async -> (Item, [Store.VectorKind: [Float]]) {
        var item = input
        // Im Ordner kann unter demselben Pfad ein anderes Bild liegen, dann gilt der alte Stand nicht mehr.
        var old = known?.state == .analyzed && (source.isPhotosLibrary || known.map { isUnchanged($0, input) } == true) ? known : nil
        old?.favorite = input.favorite
        if let old, isUnchanged(old, input), !(old.needsBetterPreview && network) {
            // Das Bild ist unverändert ausgewertet, es fehlt höchstens der Vektor des gewählten Modells.
            guard let siglip, !embedded, let cg = await source.image(item.id, edge: Quality.workingEdge, network: network).image,
                  let e = try? siglip.embed(image: cg) else { return (old, [:]) }
            return (old, [siglip.model.kind: e])
        }
        if item.bytes == 0 { item.bytes = source.bytes(of: item.id) }
        let loaded = await source.image(item.id, edge: Quality.workingEdge, network: network)
        guard let cg = loaded.image else { if let old { return (old, [:]) }; item.state = loaded.inCloud ? .cloudOnly : .failed; return (item, [:]) }
        source.complete(&item)
        guard let out = await VisionAnalyzer.analyze(cg, isVideo: item.kind == .video) else { if let old { return (old, [:]) }; item.state = .failed; return (item, [:]) }
        item.metrics = out.metrics; item.state = .analyzed
        var v: [Store.VectorKind: [Float]] = [:]
        if let f = out.featurePrint { v[.vision] = f }
        if let s = siglip, let e = try? s.embed(image: cg) { v[s.model.kind] = e }
        return (item, v)
    }
}
