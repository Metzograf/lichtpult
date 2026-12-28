import AppKit
import LichtpultKit
import Photos
import SwiftUI

enum Section: Hashable {
    case overview, finding(Finding), series, duplicates, search, month(Date), tray
}

extension Finding {
    var title: String {
        switch self {
        case .blurred: "Verwackelt oder unscharf"; case .black: "Schwarz"; case .white: "Überbelichtet"
        case .blank: "Leer oder verdeckt"; case .smudged: "Schlieren auf der Linse"; case .screenshot: "Bildschirmfotos"
        case .document: "Belege und Notizen"; case .bigVideo: "Große Videos"
        }
    }
    var icon: String {
        switch self {
        case .blurred: "camera.metering.unknown"; case .black: "moon.fill"; case .white: "sun.max"; case .blank: "hand.raised"
        case .smudged: "drop"; case .screenshot: "macwindow"; case .document: "doc.text"; case .bigVideo: "film"
        }
    }
    var hint: String {
        switch self {
        case .blurred: "Auch die schärfste Stelle im Bild ist weich."
        case .black: "Selbst die hellsten Bildpunkte sind fast schwarz."
        case .white: "Selbst die dunkelsten Bildpunkte sind fast weiß."
        case .blank: "Eine einzige Farbfläche, oft ein Finger vor der Linse."
        case .smudged: "Ein Schleier liegt über dem Bild, meist von einer verschmierten Linse."
        case .screenshot: "Als Bildschirmfoto gespeichert."
        case .document: "Fotografierte Belege, Zettel und Produkte. Vor dem Aussortieren kurz prüfen."
        case .bigVideo: "Videos ab 100 MB, die größten zuerst."
        }
    }
}

@MainActor @Observable
final class AppModel {
    enum Mark: String { case out, keep }
    enum Phase: Equatable { case welcome, denied, ready }

    var phase: Phase = .welcome
    var section: Section = .overview
    var items: [Item] = []
    private(set) var byID: [String: Item] = [:]
    private(set) var findings: [Finding: [String]] = [:]
    private(set) var series: [PhotoGroup] = []
    private(set) var duplicates: [PhotoGroup] = []
    private(set) var months: [MonthBar] = []
    private(set) var marks: [String: Mark] = [:]
    private(set) var out: [String] = []
    private(set) var outBytes: Int64 = 0
    /// Selbst gewähltes bestes Bild je Strecke
    var chosenBest: [String: String] = [:]

    var progress = ScanProgress()
    var scanning = false
    /// Zuletzt angesehene Bilder für den laufenden Streifen, neueste zuerst
    private(set) var recent: [String] = []
    var scanError: String?
    var notice: String?
    var loupe: [String] = []      // Reihenfolge zum Blättern
    var loupeID: String?
    var confirming = false
    var deleting = false

    var strictness = UserDefaults.standard.object(forKey: "strenge") as? Double ?? 0.5 {
        didSet { UserDefaults.standard.set(strictness, forKey: "strenge"); derive(after: 0.15) }
    }
    var network = UserDefaults.standard.bool(forKey: "icloud") { didSet { UserDefaults.standard.set(network, forKey: "icloud") } }

    var siglip: SigLIP?
    var modelProgress: Double?
    var modelError: String?
    private(set) var searchable = 0

    private(set) var source: (any PhotoSource)?
    private var store: Store?
    @ObservationIgnored private var vision = VectorIndex()
    @ObservationIgnored private var clip = VectorIndex()
    /// Zählt Quellenwechsel, damit ein auslaufender Scan nichts in die neue Quelle schreibt.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var deriveTask: Task<Void, Never>?
    private var undoStack: [[String: Mark?]] = []
    private let thumbs = NSCache<NSString, NSImage>()

    struct MonthBar: Identifiable, Hashable { var month: Date; var total = 0; var bad = 0; var bytes: Int64 = 0; var id: Date { month } }

    static let support = URL.applicationSupportDirectory.appending(path: "Lichtpult")
    static let modelFolder = support.appending(path: "Modelle/siglip2")

    init() {
        thumbs.totalCostLimit = 400_000_000
        #if PRUEFSTAND
        // Testordner: läuft mit eigener Datenbank und fragt nie nach der Fotos-Mediathek.
        if let p = ProcessInfo.processInfo.environment["LICHTPULT_ORDNER"] { open(folder: URL(fileURLWithPath: p)); return }
        #endif
        switch UserDefaults.standard.string(forKey: "quelle") {
        case "fotos" where PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized: open(PhotosLibrary(), db: "fotos")
        case let p? where p.hasPrefix("/") && FileManager.default.fileExists(atPath: p): open(folder: URL(fileURLWithPath: p))
        default: break
        }
    }

    // MARK: Quelle

    func openPhotos() async {
        let s = await PhotosLibrary.authorize()
        guard s == .authorized || s == .limited else { phase = .denied; return }
        UserDefaults.standard.set("fotos", forKey: "quelle")
        open(PhotosLibrary(), db: "fotos")
    }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Ordner öffnen"
        guard p.runModal() == .OK, let u = p.url else { return }
        UserDefaults.standard.set(u.path, forKey: "quelle")
        open(folder: u)
    }

    private func open(folder: URL) {
        let key = folder.path.utf8.reduce(UInt64(5381)) { $0 &* 33 ^ UInt64($1) }
        open(FolderLibrary(root: folder), db: "ordner-\(String(key, radix: 36))")
    }

    private func open(_ s: any PhotoSource, db: String) {
        guard !confirming, !deleting else { return }
        scanTask?.cancel(); deriveTask?.cancel(); deriveTask = nil; scanning = false; generation += 1
        findings = [:]; series = []; duplicates = []; months = []; scanError = nil
        source = s; phase = .ready; section = .overview
        items = []; byID = [:]; marks = [:]; vision = VectorIndex(); clip = VectorIndex(); undoStack = []; chosenBest = [:]; before = [:]; store = nil
        thumbs.removeAllObjects()
        do {
            let st = try Store(url: Self.support.appending(path: "\(db).sqlite"))
            store = st
            items = try st.items(); marks = try st.marks().compactMapValues(Mark.init)
            vision = try st.vectors(.vision); clip = try st.vectors(.siglip)
        } catch { store = nil; reindex(); scanError = error.localizedDescription; return }
        reindex(); derive(after: 0)
        let run = generation
        Task { await loadModel(); if run == generation { scan() } }
    }

    func closeSource() { guard !confirming, !deleting else { return }; scanTask?.cancel(); phase = .welcome; UserDefaults.standard.removeObject(forKey: "quelle") }

    // MARK: Scan

    func scan() {
        guard let source, let store, !scanning else { return }
        scanning = true; scanError = nil; recent = []
        let scanner = PhotoScanner(source: source, store: store, siglip: siglip, network: network)
        let known = byID, have = Set(clip.ids), run = generation
        scanTask = Task {
            do {
                try await Task.detached(priority: .userInitiated) { [self] in
                    try await scanner.run(known: known, withSiglip: have, gone: { ids in await self.dropped(ids, run) },
                                          update: { b, p in await self.absorb(b, p, run) })
                }.valueWithCancellation()
            } catch is CancellationError {} catch { if run == generation { scanError = error.localizedDescription } }
            guard run == generation else { return }
            scanning = false; derive(after: 0)
        }
    }
    func pause() { scanTask?.cancel() }

    private func absorb(_ batch: PhotoScanner.Batch, _ p: ScanProgress, _ run: Int) {
        guard run == generation else { return }
        progress = p
        for (i, v) in batch {
            // Im Ordner kann unter demselben Namen jetzt ein anderes Bild liegen. Die alte Markierung gilt dafür nicht.
            if source?.isPhotosLibrary == false, let old = byID[i.id], old.modified != i.modified, isOut(i.id) { set([i.id: nil], undoable: false) }
            byID[i.id] = i
            if let f = v[.vision] { vision.set(i.id, f) }
            if let c = v[.siglip] { clip.set(i.id, c) }
        }
        // Aus jedem Stapel nur drei zeigen, sonst rauscht der Streifen unlesbar durch.
        let fresh = stride(from: 0, to: batch.count, by: 14).map { batch[$0].0 }.filter { $0.state == .analyzed }.map(\.id)
        recent = Array((fresh + recent.filter { !fresh.contains($0) }).prefix(24))
        if !batch.isEmpty { items = Array(byID.values); searchable = clip.count; derive(after: 2, keepPending: true) }
    }
    private func dropped(_ ids: [String], _ run: Int? = nil) {
        guard run == nil || run == generation else { return }
        for id in ids { byID[id] = nil; marks[id] = nil }
        items = Array(byID.values); tally(); derive(after: 0)
    }
    private func reindex() {
        byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { $1 }); searchable = clip.count; tally()
        progress.done = items.count; progress.total = items.count
    }

    /// Kategorien, Strecken und Zeitstrahl neu berechnen, ohne die Bilder noch einmal anzufassen.
    private func derive(after delay: Double, keepPending: Bool = false) {
        if keepPending, deriveTask != nil { return }
        deriveTask?.cancel()
        deriveTask = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if Task.isCancelled { return }
            let items = items, vectors = vision, judge = Judge(strictness: strictness), full = !scanning
            let r = await Task.detached(priority: .userInitiated) { Derived(items, vectors, judge, duplicates: full) }.value
            if Task.isCancelled { return }
            findings = r.findings; series = r.series; months = r.months
            if full { duplicates = r.duplicates }
            deriveTask = nil
        }
    }

    // MARK: Markieren

    func isOut(_ id: String) -> Bool { marks[id] == .out }
    /// Merkt sich, was vor dem Aussortieren galt, damit zweimal Klicken ein „Behalten“ nicht verliert.
    @ObservationIgnored private var before: [String: Mark] = [:]
    func toggle(_ id: String) {
        if isOut(id) { set([id: before.removeValue(forKey: id)]) } else { before[id] = marks[id]; set([id: .out]) }
    }
    func putOut(_ ids: [String]) {
        // Favoriten und ausdrücklich behaltene Bilder landen nie durch eine Sammelaktion in der Ablage.
        let safe = ids.filter { byID[$0]?.favorite != true && marks[$0] != .keep && marks[$0] != .out }
        set(Dictionary(uniqueKeysWithValues: safe.map { ($0, Mark.out) }))
        let skipped = ids.count - safe.count - ids.filter { marks[$0] == .out && !safe.contains($0) }.count
        notice = "\(Fmt.pictures(safe.count)) in die Ablage gelegt" + (skipped > 0 ? ", \(Fmt.n(skipped)) Favoriten oder behaltene übersprungen" : "")
    }
    func keep(_ id: String) { set([id: marks[id] == .keep ? nil : .keep]) }

    private func set(_ c: [String: Mark?], undoable: Bool = true) {
        guard !c.isEmpty else { return }
        if undoable { undoStack.append(Dictionary(uniqueKeysWithValues: c.keys.map { ($0, marks[$0]) })) }
        for (id, m) in c { marks[id] = m }
        do { try store?.setMarks(c.mapValues { $0?.rawValue }) } catch { scanError = error.localizedDescription }
        tally()
    }
    var canUndo: Bool { !undoStack.isEmpty }
    func undo() { if let u = undoStack.popLast() { set(u, undoable: false); notice = "Rückgängig gemacht" } }
    func clearTray() { set(Dictionary(uniqueKeysWithValues: out.map { ($0, Mark?.none) })) }

    private func tally() {
        out = marks.filter { $0.value == .out && byID[$0.key] != nil }.keys.sorted { (byID[$0]!.created ?? .distantPast, $0) < (byID[$1]!.created ?? .distantPast, $1) }
        outBytes = bytes(out)
    }
    func bytes(_ ids: [String]) -> Int64 { ids.reduce(0) { $0 + (byID[$1]?.bytes ?? 0) } }

    // MARK: Strecken

    func best(_ g: PhotoGroup) -> String { chosenBest[g.id].flatMap { g.ids.contains($0) ? $0 : nil } ?? g.best }
    func keepOnlyBest(_ g: PhotoGroup) {
        let b = best(g)
        if isOut(b) { set([b: nil]) }
        putOut(g.ids.filter { $0 != b })
    }

    // MARK: Löschen (einziger Aufrufer ist der Bestätigungsdialog)

    /// Von einer Serienaufnahme (Burst) wird nur gelöscht, wenn alle ihre Bilder in der Ablage liegen: Ob macOS
    /// beim Löschen des Hauptbilds die übrigen mitnimmt, ist nicht dokumentiert.
    var heldBack: [String] {
        let bursts = Set(out.compactMap { byID[$0]?.burst })
        guard !bursts.isEmpty else { return [] }
        let partial = Set(items.compactMap { i in i.burst.flatMap { bursts.contains($0) && !isOut(i.id) ? $0 : nil } })
        return out.filter { byID[$0]?.burst.map(partial.contains) ?? false }
    }

    func askDelete() async {
        guard let source, !deleting else { return }
        let ids = out
        let favs = await Task.detached { source.favorites(among: ids) }.value
        guard self.source?.isPhotosLibrary == source.isPhotosLibrary, ids == out else { return }
        if source.isPhotosLibrary {
            for id in ids { if var i = byID[id] { i.favorite = favs.contains(id); byID[id] = i } }
        }
        items = Array(byID.values)
        confirming = true
    }

    func deleteConfirmed(_ ids: [String]) async {
        guard let source, let store, !ids.isEmpty, !deleting else { return }
        deleting = true
        // Ein laufender Scan könnte gelöschte Bilder wieder eintragen. Erst anhalten, danach fortsetzen.
        let resume = scanning
        if let t = scanTask, resume { t.cancel(); await t.value }
        let size = bytes(ids)
        do {
            try await source.moveToTrash(ids)
            do { try store.forget(ids) } catch { scanError = error.localizedDescription }
            undoStack = []
            dropped(ids)
            notice = "\(Fmt.pictures(ids.count)) gelöscht, \(Fmt.bytes(size))"
        } catch {
            let e = error as NSError
            // Im Systemdialog „Nicht erlauben“ gewählt: kein Fehler, alles bleibt in der Ablage.
            notice = e.domain == PHPhotosErrorDomain && e.code == PHPhotosError.userCancelled.rawValue ? "Nichts gelöscht" : "Löschen fehlgeschlagen: \(error.localizedDescription)"
        }
        deleting = false; confirming = false
        if resume { scan() }
    }

    // MARK: Vektorsuche

    func similar(to id: String, limit: Int = 12) -> [String] {
        // SigLIP vergleicht das Motiv; der Vision-Vektor hält auch zwei verwackelte Bilder für verwandt.
        if let v = clip.vector(id) { return clip.nearest(to: v, limit: limit, excluding: id).filter { $0.score > 0.72 }.map(\.id) }
        guard let v = vision.vector(id) else { return [] }
        return vision.nearest(to: v, limit: limit, excluding: id).filter { $0.score > 0.65 }.map(\.id)
    }
    func search(_ q: String) async -> [String] {
        guard let siglip, !q.isEmpty else { return [] }
        let index = clip
        let empty = Set([Finding.black, .white, .blank].flatMap { findings[$0] ?? [] })
        return await Task.detached(priority: .userInitiated) {
            guard let v = try? siglip.embed(text: q) else { return [] }
            let hits = index.nearest(to: v, limit: 200 + empty.count).filter { !empty.contains($0.id) }.prefix(200)
            guard let top = hits.first?.score else { return [] }
            return hits.filter { $0.score > max(0.045, top * 0.55) }.map(\.id)
        }.value
    }

    func loadModel() async {
        guard siglip == nil, SigLIP.isInstalled(in: Self.modelFolder) else { return }
        let f = Self.modelFolder
        do { siglip = try await Task.detached { try SigLIP(folder: f) }.value } catch { modelError = error.localizedDescription }
    }
    func installModel() async {
        modelProgress = 0; modelError = nil
        do {
            try FileManager.default.createDirectory(at: Self.modelFolder.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await SigLIP.install(into: Self.modelFolder) { p in Task { @MainActor [weak self] in self?.modelProgress = p } }
            await loadModel(); modelProgress = nil; scan()
        } catch { modelError = error.localizedDescription; modelProgress = nil }
    }

    // MARK: Bilder

    func cached(_ id: String, _ edge: Int) -> NSImage? { thumbs.object(forKey: "\(id)#\(edge)" as NSString) }
    func thumbnail(_ id: String, _ edge: Int) async -> NSImage? {
        if let c = cached(id, edge) { return c }
        guard let source else { return nil }
        let r = await Task.detached(priority: .userInitiated) { await source.image(id, edge: edge, network: false) }.value
        guard let cg = r.image else { return nil }
        let im = NSImage(cgImage: cg, size: .init(width: cg.width, height: cg.height))
        thumbs.setObject(im, forKey: "\(id)#\(edge)" as NSString, cost: cg.width * cg.height * 4)
        return im
    }
    func large(_ id: String, network: Bool) async -> LoadedImage {
        guard let source else { return LoadedImage(image: nil, inCloud: false) }
        return await Task.detached(priority: .userInitiated) { await source.image(id, edge: 2600, network: network) }.value
    }

    func show(_ id: String, in list: [String]) { loupe = list; loupeID = id }
    func ids(in month: Date) -> [String] {
        items.filter { $0.created.map { Calendar.current.isDate($0, equalTo: month, toGranularity: .month) } ?? false }
            .sorted { $0.created! < $1.created! }.map(\.id)
    }
}

private extension Task where Success == Void, Failure == Error {
    func valueWithCancellation() async throws { try await withTaskCancellationHandler { try await value } onCancel: { cancel() } }
}

struct Derived: Sendable {
    var findings: [Finding: [String]] = [:]
    var series: [PhotoGroup] = [], duplicates: [PhotoGroup] = []
    var months: [AppModel.MonthBar] = []

    init(_ items: [Item], _ vectors: VectorIndex, _ judge: Judge, duplicates full: Bool) {
        var f: [Finding: [Item]] = [:], m: [Date: AppModel.MonthBar] = [:]
        let cal = Calendar.current
        for i in items {
            let hit = judge.finding(for: i)
            if let hit { f[hit, default: []].append(i) }
            if let d = i.created, let k = cal.dateInterval(of: .month, for: d)?.start {
                var b = m[k] ?? .init(month: k)
                b.total += 1; b.bytes += i.bytes; if hit?.isDefect == true { b.bad += 1 }
                m[k] = b
            }
        }
        for (k, v) in f {
            findings[k] = v.sorted {
                switch k {
                case .bigVideo: $0.bytes > $1.bytes
                case .blurred: Judge.blurScore($0.metrics!) > Judge.blurScore($1.metrics!)
                default: ($0.created ?? .distantPast) > ($1.created ?? .distantPast)
                }
            }.map(\.id)
        }
        months = m.values.sorted { $0.month < $1.month }
        series = Grouping.series(items, vectors)
        if full { duplicates = Grouping.duplicates(items, vectors, series: series, judge: judge) }
    }
}
