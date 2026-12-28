import AppKit
import LichtpultKit
import Photos
import SwiftUI

enum Section: Hashable {
    case overview, finding(Finding), series, duplicates, search, month(Date), tray, settings, purpose, alike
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
        case .bigVideo: "Die größten zuerst. Ab welcher Größe Videos hier stehen, legst du in den Einstellungen fest."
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
    /// Was mit Lichtpult schon gelöscht wurde
    private(set) var deleted = Store.Deleted()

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
    var tuning = Tuning.saved { didSet { if tuning != oldValue { tuning.save(); derive(after: 0.25) } } }
    var judge: Judge { Judge(strictness: strictness, bigVideoBytes: tuning.bigVideo) }
    var network = UserDefaults.standard.bool(forKey: "icloud") { didSet { UserDefaults.standard.set(network, forKey: "icloud") } }

    var siglip: SigLIP?
    private(set) var activeModel = EmbeddingModel.all.first { $0.id == UserDefaults.standard.string(forKey: "modell") } ?? .base
    /// Belegter Platz je eingerichtetem Modell
    private(set) var installed: [String: Int64] = [:]
    private(set) var vectorCounts: [Store.VectorKind: Int] = [:]
    private(set) var installing: String?
    private(set) var switching = false
    @ObservationIgnored private var installTask: Task<Void, Never>?
    var modelProgress: Double?
    var modelError: String?
    private(set) var searchable = 0

    // Zweckfotos
    private(set) var purpose = PurposeResult()
    private(set) var purposeReady = false
    private(set) var lessons: [Lesson] = []
    var purposeOptions = UserDefaults.standard.data(forKey: "zweckfotos").flatMap { try? JSONDecoder().decode(Purpose.Options.self, from: $0) } ?? .init() {
        didSet { if purposeOptions != oldValue { UserDefaults.standard.set(try? JSONEncoder().encode(purposeOptions), forKey: "zweckfotos"); refreshPurpose(after: 0.2) } }
    }
    struct Alike { var title = "", seed: [String] = [], center: [Float] = [], ids: [String] = [], faces = false; var from: Section = .purpose }
    private(set) var alike = Alike()
    var alikeReach = 0.4 { didSet { if alikeReach != oldValue { fillAlike() } } }
    @ObservationIgnored private var purposeTexts: PurposeTexts?
    @ObservationIgnored private var purposeTask: Task<Void, Never>?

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

    #if PRUEFSTAND
    static let support = ProcessInfo.processInfo.environment["LICHTPULT_ABLAGE"].map { URL(fileURLWithPath: $0) } ?? URL.applicationSupportDirectory.appending(path: "Lichtpult")
    #else
    static let support = URL.applicationSupportDirectory.appending(path: "Lichtpult")
    #endif
    static func folder(_ m: EmbeddingModel) -> URL { support.appending(path: "Modelle/\(m.folder)") }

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
        databaseURL = Self.support.appending(path: "\(db).sqlite")
        guard !confirming, !deleting else { return }
        scanTask?.cancel(); deriveTask?.cancel(); deriveTask = nil; scanning = false; generation += 1
        findings = [:]; series = []; duplicates = []; months = []; scanError = nil
        source = s; phase = .ready; section = .overview
        items = []; byID = [:]; marks = [:]; vision = VectorIndex(); clip = VectorIndex(); undoStack = []; deleted = .init(); before = [:]; store = nil
        purposeTask?.cancel(); purpose = .init(); purposeReady = false; lessons = []; alike = .init()
        thumbs.removeAllObjects()
        do {
            let st = try Store(url: Self.support.appending(path: "\(db).sqlite"))
            store = st
            items = try st.items(); marks = try st.marks().compactMapValues(Mark.init)
            vision = try st.vectors(.vision); clip = try st.vectors(activeModel.kind, dim: activeModel.dimensions); deleted = try st.deleted(); lessons = try st.lessons(activeModel.kind)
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
    /// Hält einen laufenden Scan an und wartet, bis alles gespeichert ist. Gibt zurück, ob einer lief.
    private func stopScan() async -> Bool {
        guard scanning, let t = scanTask else { return false }
        t.cancel(); await t.value; return true
    }

    private func absorb(_ batch: PhotoScanner.Batch, _ p: ScanProgress, _ run: Int) {
        guard run == generation else { return }
        progress = p
        for (i, v) in batch {
            // Im Ordner kann unter demselben Namen jetzt ein anderes Bild liegen. Die alte Markierung gilt dafür nicht.
            if source?.isPhotosLibrary == false, let old = byID[i.id], old.modified != i.modified {
                if isOut(i.id) { set([i.id: nil], undoable: false) }
                vision.remove(i.id); clip.remove(i.id)
            }
            byID[i.id] = i
            if let f = v[.vision] { vision.set(i.id, f) }
            if let c = v[activeModel.kind] { clip.set(i.id, c) }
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
            let items = items, vectors = vision, judge = judge, options = tuning.options, full = !scanning
            let r = await Task.detached(priority: .userInitiated) { Derived(items, vectors, judge, options, duplicates: full) }.value
            if Task.isCancelled { return }
            findings = r.findings; series = r.series; months = r.months
            if full { duplicates = r.duplicates }
            deriveTask = nil
            refreshPurpose()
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
        learn(c)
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

    private func chosen(_ g: PhotoGroup) -> [String] { g.ids.filter { marks[$0] == .keep || (byID[$0]?.favorite == true && !isOut($0)) } }
    /// Was aus einer Gruppe bleibt: alles ausdrücklich Behaltene samt Favoriten. Solange nichts gewählt ist, das beste noch offene Bild.
    func keepers(_ g: PhotoGroup) -> Set<String> {
        let c = chosen(g)
        if !c.isEmpty { return Set(c) }
        if !isOut(g.best) { return [g.best] }
        let open = g.ids.filter { !isOut($0) }.compactMap { byID[$0] }
        return Set(open.max { Judge.quality($0) < Judge.quality($1) }.map { [$0.id] } ?? [])
    }
    func surplus(_ g: PhotoGroup) -> [String] { let k = keepers(g); return g.ids.filter { !k.contains($0) } }
    /// Beliebig viele Bilder einer Gruppe behalten. Der Vorschlag bleibt dabei erhalten, bis man ihn selbst abwählt.
    func toggleKeep(_ id: String, in g: PhotoGroup) {
        let now = keepers(g)
        if now.contains(id) {
            guard now.count > 1, marks[id] == .keep else { return }
            set([id: nil])
        } else {
            var c: [String: Mark?] = [id: .keep]
            if chosen(g).isEmpty { for s in now { c[s] = .keep } }
            set(c)
        }
    }
    func canRelease(_ id: String, in g: PhotoGroup) -> Bool { marks[id] == .keep && keepers(g).count > 1 }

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
        let resume = await stopScan()
        // Während des Anhaltens kann ein Bild ersetzt worden sein. Dann gilt die Bestätigung nicht mehr.
        guard ids.allSatisfy(isOut), source.replaced(among: ids.compactMap { byID[$0] }).isEmpty else {
            notice = "Nichts gelöscht, einige Dateien haben sich geändert. Sieh die Ablage noch einmal durch."
            deleting = false; confirming = false; scan(); return
        }
        let size = bytes(ids)
        do {
            try await source.moveToTrash(ids)
            do { try store.forget(ids) } catch { scanError = error.localizedDescription }
            do { try store.logDeletion(count: ids.count, bytes: size); deleted = try store.deleted() } catch { scanError = error.localizedDescription }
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

    // MARK: Zweckfotos

    /// Ordnet neu zu, ohne Bilder noch einmal anzufassen. Was du gerade bearbeitest, bleibt dabei an seinem Platz.
    func refreshPurpose(after delay: Double = 0) {
        guard let texts = purposeTexts else { return }
        purposeTask?.cancel()
        purposeTask = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if Task.isCancelled { return }
            let items = items, index = clip, lessons = lessons, options = purposeOptions
            let keep = Set(marks.filter { $0.value == .keep }.keys), shown = purpose.motif, staying = section == .purpose && purposeSeen
            let pinned = Set(shown.keys.filter { isOut($0) || (staying && keep.contains($0)) })
            let r = await Task.detached(priority: .userInitiated) { Purpose.find(items, index, texts, lessons: lessons, keep: keep, pinned: pinned, options) }.value
            if Task.isCancelled { return }
            purpose = r; purposeReady = true; purposeSeen = section == .purpose
        }
    }
    /// Erst beim erneuten Öffnen der Seite verschwinden die behaltenen Bilder.
    @ObservationIgnored private var purposeSeen = false
    func leavePurpose() { purposeSeen = false }

    private func loadPurposeTexts() async {
        guard let s = siglip, purposeTexts == nil else { return }
        let m = activeModel
        do {
            let t = try await Task.detached(priority: .utility) { try PurposeTexts(dim: m.dimensions) { try s.embed(text: $0) } }.value
            if activeModel == m { purposeTexts = t; refreshPurpose() }
        } catch { modelError = error.localizedDescription }
    }

    /// Gelernt wird nur aus Bildern, die als Zweckfoto oder unter „Mehr davon“ zu sehen waren.
    private func learn(_ c: [String: Mark?]) {
        let known = Set(lessons.map(\.id)), similar = section == .alike ? Set(alike.ids) : []
        var new: [Lesson] = [], gone: [String] = []
        for (id, m) in c where purpose.motif[id] != nil || similar.contains(id) || known.contains(id) {
            if let m, let v = clip.vector(id) { new.append(Lesson(id: id, keep: m == .keep, vector: v)) } else if m == nil { gone.append(id) }
        }
        guard !new.isEmpty || !gone.isEmpty else { return }
        let changed = Set(new.map(\.id) + gone)
        lessons = Array((new + lessons.filter { !changed.contains($0.id) }).prefix(800))
        do { try store?.learn(new, forget: gone, kind: activeModel.kind) } catch { scanError = error.localizedDescription }
    }
    func forgetLessons() {
        do { try store?.forgetLessons(); lessons = []; notice = "Gelerntes vergessen"; refreshPurpose() } catch { scanError = error.localizedDescription }
    }

    func showAlike(_ ids: [String], title: String) {
        let v = ids.compactMap(clip.vector)
        guard !v.isEmpty else { notice = "Für dieses Bild gibt es noch keinen Vektor"; return }
        alike = Alike(title: title, seed: ids, center: VectorMath.center(v), faces: ids.contains { (byID[$0]?.metrics?.faces ?? 0) > 0 }, from: section == .alike ? alike.from : section)
        alikeReach = 0.4; fillAlike(); loupeID = nil; section = .alike
    }
    private func fillAlike() {
        let limit = Float(0.90 - 0.20 * alikeReach), faces = alike.faces, seed = Set(alike.seed)
        // Für Motive mit Nachweisfrist fehlt alles Jüngere, auch wenn es nur ungefähr passt.
        let months = alike.seed.compactMap { purpose.motif[$0].flatMap(Motif.named)?.holdMonths }.max() ?? 0
        let newest = Calendar.current.date(byAdding: .month, value: -months, to: Date())!
        alike.ids = clip.nearest(to: alike.center, limit: 600).filter { hit in
            guard let i = byID[hit.id], i.kind == .photo, !purpose.held.contains(i.id) || seed.contains(i.id) else { return false }
            if seed.contains(i.id) { return true }
            return hit.score > limit && (months == 0 || (i.created ?? .distantFuture) < newest) && !i.favorite && marks[i.id] != .keep && (faces || (i.metrics?.faces ?? 1) == 0)
        }.map(\.id)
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

    // MARK: Modell

    @ObservationIgnored private var databaseURL: URL?
    var visionCount: Int { vectorCounts[.vision] ?? 0 }
    var databaseBytes: Int64 {
        guard let u = databaseURL else { return 0 }
        return ["", "-wal"].reduce(0) { $0 + Int64((try? URL(fileURLWithPath: u.path + $1).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    func refreshModelFacts() {
        installed = [:]
        for m in EmbeddingModel.all where SigLIP.isInstalled(in: Self.folder(m)) {
            let e = FileManager.default.enumerator(at: Self.folder(m), includingPropertiesForKeys: [.fileSizeKey]); var n: Int64 = 0
            while let u = e?.nextObject() as? URL { n += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            installed[m.id] = n
        }
        do { vectorCounts = try store?.vectorCounts() ?? [:] } catch { scanError = error.localizedDescription }
    }

    func loadModel() async {
        let m = activeModel, f = Self.folder(m)
        guard siglip == nil, SigLIP.isInstalled(in: f) else { return }
        do {
            let s = try await Task.detached { try SigLIP(m, folder: f) }.value
            if activeModel == m { siglip = s; modelError = nil; Task { await loadPurposeTexts() } }
        } catch { modelError = error.localizedDescription }
    }

    /// Wechselt das Modell. Die Vektoren des bisherigen bleiben in der Datenbank liegen.
    func use(_ m: EmbeddingModel) async {
        guard !switching, !deleting else { return }
        switching = true; defer { switching = false; refreshModelFacts() }
        _ = await stopScan()
        if activeModel != m {
            do { clip = try store?.vectors(m.kind, dim: m.dimensions) ?? VectorIndex(dim: m.dimensions) } catch { modelError = error.localizedDescription; scan(); return }
            activeModel = m; siglip = nil; searchable = clip.count
            purposeTask?.cancel(); purposeTexts = nil; purpose = .init(); purposeReady = false
            do { lessons = try store?.lessons(m.kind) ?? [] } catch { modelError = error.localizedDescription }
            UserDefaults.standard.set(m.id, forKey: "modell")
        }
        await loadModel(); scan()
    }

    func install(_ m: EmbeddingModel) {
        guard installing == nil, !switching else { return }
        installing = m.id; modelProgress = 0; modelError = nil
        installTask = Task {
            defer { installing = nil; modelProgress = nil; installTask = nil; refreshModelFacts() }
            do {
                let ready = try await SigLIP.prepare(m, beside: Self.folder(m)) { p in Task { @MainActor [weak self] in if self?.installing == m.id { self?.modelProgress = p } } }
                if activeModel == m { _ = await stopScan(); siglip = nil }
                do { try SigLIP.activate(ready, at: Self.folder(m)) } catch { try? FileManager.default.removeItem(at: ready); throw error }
                notice = "\(m.title) ist eingerichtet"
                if activeModel == m || siglip == nil { await use(m) }
            } catch {
                if !Task.isCancelled { modelError = error.localizedDescription }
                if siglip == nil { await loadModel(); scan() }
            }
        }
    }
    func cancelInstall() { installTask?.cancel() }

    /// Entfernt nur die Modelldateien. Vektoren und Auswertungen bleiben.
    func removeModel(_ m: EmbeddingModel) async {
        guard installing == nil, !switching else { return }
        switching = true; defer { switching = false; refreshModelFacts() }
        let resume = activeModel == m ? await stopScan() : false
        do {
            if activeModel == m { siglip = nil }
            try FileManager.default.removeItem(at: Self.folder(m))
            notice = "\(m.title) gelöscht"
        } catch { modelError = error.localizedDescription; await loadModel() }
        if resume { scan() }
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

    init(_ items: [Item], _ vectors: VectorIndex, _ judge: Judge, _ options: Grouping.Options, duplicates full: Bool) {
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
        series = Grouping.series(items, vectors, options)
        if full { duplicates = Grouping.duplicates(items, vectors, series: series, judge: judge, options) }
    }
}
