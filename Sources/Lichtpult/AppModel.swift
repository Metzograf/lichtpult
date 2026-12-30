import AppKit
import LichtpultKit
import Photos
import SwiftUI

enum Section: Hashable {
    case overview, finding(Finding), series, duplicates, search, month(Date), tray, settings, purpose, alike, forYou
}

extension Finding {
    var title: String {
        switch self {
        case .blurred: L("Blurred"); case .black: L("Black"); case .white: L("Too bright")
        case .blank: L("Empty or covered"); case .smudged: L("Smudged lens"); case .screenshot: L("Screenshots")
        case .document: L("Receipts and notes"); case .bigVideo: L("Large videos")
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
        case .blurred: L("Even the sharpest spot in the photo is soft.")
        case .black: L("Even the brightest pixels are almost black.")
        case .white: L("Even the darkest pixels are almost white.")
        case .blank: L("A single area of color, often a finger over the lens.")
        case .smudged: L("There is a haze over the photo, usually from a smudged lens.")
        case .screenshot: L("Saved as a screenshot.")
        case .document: L("Photos of receipts, notes and products.")
        case .bigVideo: L("The largest come first. You can change the minimum size in Settings.")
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
    var notice: String? { didSet { noticeUndoes = false } }
    /// Nur nach dem Ablegen bietet der Hinweis „Rückgängig“ an.
    private(set) var noticeUndoes = false
    var loupe: [String] = []      // Reihenfolge zum Blättern
    var loupeID: String?
    var confirming = false
    var deleting = false

    var strictness = UserDefaults.standard.object(forKey: "strenge") as? Double ?? 0.5 {
        didSet { UserDefaults.standard.set(strictness, forKey: "strenge"); derive(after: 0.15) }
    }
    var tuning = Tuning.saved { didSet { if tuning != oldValue { tuning.save(); derive(after: 0.25) } } }
    var judge: Judge { var j = Judge(strictness: strictness, bigVideoBytes: tuning.bigVideo); j.hints = blurExtra; return j }
    private var blurExtra: [String: Float] = [:]
    @ObservationIgnored private var blurHint: BlurHint?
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

    // Persönliches Modell
    var learning = UserDefaults.standard.object(forKey: "lernen") as? Bool ?? true { didSet { if learning != oldValue { UserDefaults.standard.set(learning, forKey: "lernen"); retrain(after: 0); refreshPurpose() } } }
    private(set) var decisions: [String: Decision] = [:]
    private(set) var preferences: [String: [Preference]] = [:]     // nach Strecke
    private(set) var taste: Taste?
    private(set) var pickRule: PickRule?
    private(set) var tasteValues: [String: Float] = [:]
    /// Vorschläge und Fragen, eingefroren solange die Seite offen ist
    private(set) var forYou: [String] = []
    private(set) var questions: [String] = []
    /// So viele Entscheidungen kamen dazu, seit die Seite sortiert wurde.
    private(set) var newSince = 0
    /// Was eine Sammelaktion wirklich ablegen würde
    func undecided(_ ids: [String]) -> [String] { ids.filter { !isOut($0) && marks[$0] != .keep && byID[$0]?.favorite != true } }
    var forYouLimit = 0.75 { didSet { if forYouLimit != oldValue { fillForYou() } } }
    var forYouFaces = false { didSet { if forYouFaces != oldValue { fillForYou() } } }
    /// Im Einsatz: die gelernte Regel nur, wenn sie nachweislich besser trifft.
    private var pick = PickRule()
    @ObservationIgnored private var stash: [String: Decision] = [:]
    @ObservationIgnored private var undoDecisions: [[String: Decision?]] = []
    @ObservationIgnored private var trainTask: Task<Void, Never>?
    @ObservationIgnored private var seriesOf: [String: Int] = [:]

    // Zweckfotos
    private(set) var purpose = PurposeResult()
    private(set) var purposeReady = false
    private(set) var lessons: [Lesson] = []
    var purposeOptions = UserDefaults.standard.data(forKey: "zweckfotos").flatMap { try? JSONDecoder().decode(Purpose.Options.self, from: $0) } ?? .init() {
        didSet { if purposeOptions != oldValue { UserDefaults.standard.set(try? JSONEncoder().encode(purposeOptions), forKey: "zweckfotos"); refreshPurpose(after: 0.2) } }
    }
    struct Alike { var title = "", seed: [String] = [], center: [Float] = [], ids: [String] = [], faces = false}
    /// Wohin „Zurück“ führt, samt Regler und Großansicht von dort
    private struct Place { var section: Section, alike: Alike, reach: Double, loupeID: String?, loupe: [String] }
    @ObservationIgnored private var trail: [Place] = []
    /// Filter und Stelle auf der Seite Zweckfotos, damit man nach „Mehr davon“ dort weitermacht
    var purposeOnly: String?
    @ObservationIgnored var purposeAnchor: String?
    /// Einzeln markierte Bilder aus der Zeit, als schon das Vergrößern markierte (bis Version 1.3)
    private var oldSingles: Set<String> = []
    var suspects: [String] { oldSingles.isEmpty ? [] : out.filter(oldSingles.contains) }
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
        p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = L("Open Folder")
        guard p.runModal() == .OK, let u = p.url else { return }
        UserDefaults.standard.set(u.path, forKey: "quelle")
        open(folder: u)
    }

    private func open(folder: URL) {
        if !confirming, !deleting { FolderDatabase.adoptOld(folder, in: Self.support) }
        open(FolderLibrary(root: folder), db: FolderDatabase.name(folder))
    }

    private func open(_ s: any PhotoSource, db: String) {
        databaseURL = Self.support.appending(path: "\(db).sqlite")
        guard !confirming, !deleting else { return }
        scanTask?.cancel(); deriveTask?.cancel(); deriveTask = nil; scanning = false; generation += 1
        findings = [:]; series = []; duplicates = []; months = []; scanError = nil
        source = s; phase = .ready; section = .overview
        items = []; byID = [:]; marks = [:]; vision = VectorIndex(); clip = VectorIndex(); undoStack = []; deleted = .init(); before = [:]; store = nil; oldSingles = []; trail = []; purposeOnly = nil; purposeAnchor = nil; burstStates = [:]
        purposeTask?.cancel(); purpose = .init(); purposeReady = false; lessons = []; alike = .init()
        trainTask?.cancel(); decisions = [:]; preferences = [:]; taste = nil; pickRule = nil; tasteValues = [:]; forYou = []; questions = []; newSince = 0; pick = .init(); stash = [:]; undoDecisions = []; seriesOf = [:]
        thumbs.removeAllObjects()
        do {
            // Messwerte und Vektoren gehen andere Benutzer dieses Macs nichts an.
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.support.path)
            let st = try Store(url: Self.support.appending(path: "\(db).sqlite"))
            store = st
            items = try st.items(); marks = try st.marks().compactMapValues(Mark.init)
            vision = try st.vectors(.vision); clip = try st.vectors(activeModel.kind, dim: activeModel.dimensions); deleted = try st.deleted(); lessons = try st.lessons(activeModel.kind)
            decisions = Dictionary(try st.decisions(activeModel.kind).map { ($0.item.id, $0) }, uniquingKeysWith: { a, _ in a }); loadSuspects(st); preferences = Dictionary(grouping: try st.preferences(), by: \.group)
        } catch { store = nil; reindex(); scanError = error.localizedDescription; return }
        reindex(); derive(after: 0)
        let run = generation
        Task { await loadModel(); if run == generation { scan() } }
    }

    func closeSource() { guard !confirming, !deleting else { return }; scanTask?.cancel(); phase = .welcome; UserDefaults.standard.removeObject(forKey: "quelle") }

    // MARK: Scan

    /// `tell`: Wer selbst auf den Knopf drückt, bekommt am Ende gesagt, was dabei herauskam.
    func scan(tell: Bool = false) {
        guard let source, let store, !scanning, !deleting else { return }
        scanning = true; scanError = nil; recent = []
        let scanner = PhotoScanner(source: source, store: store, siglip: siglip, network: network)
        let known = byID, have = Set(clip.ids), run = generation
        scanTask = Task {
            var finished = false
            do {
                try await Task.detached(priority: .userInitiated) { [self] in
                    try await scanner.run(known: known, withSiglip: have, gone: { ids in await self.dropped(ids, run) },
                                          update: { b, p in await self.absorb(b, p, run) })
                }.valueWithCancellation(); finished = true
            } catch is CancellationError {} catch { if run == generation { scanError = error.localizedDescription } }
            guard run == generation else { return }
            scanning = false; derive(after: 0)
            if tell, finished { let n = byID.keys.count { known[$0] == nil }; notice = n == 0 ? L("No new photos") : L("\(n) new photos") }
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
            if source?.isPhotosLibrary == false, let old = byID[i.id], !old.isSameFile(as: i) {
                if isOut(i.id) { set([i.id: nil], undoable: false) }
                vision.remove(i.id); clip.remove(i.id); replacedFile(i.id)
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
    /// Auch Rückgängig und Gelerntes galten dem alten Bild. Wie in der Datenbank bleibt nur ein „Behalten“.
    private func replacedFile(_ id: String) {
        undoStack = undoStack.map { $0.filter { $0.key != id } }; undoDecisions = undoDecisions.map { $0.filter { $0.key != id } }
        before[id] = nil; stash[id] = nil; decisions[id] = nil; lessons.removeAll { $0.id == id }
    }
    private func dropped(_ ids: [String], _ run: Int? = nil) {
        guard run == nil || run == generation else { return }
        for id in ids { byID[id] = nil; marks[id] = nil; stash[id] = nil }
        // Rückgängig darf ein verschwundenes Bild nicht wieder eintragen.
        let gone = Set(ids)
        undoStack = undoStack.map { $0.filter { !gone.contains($0.key) } }; undoDecisions = undoDecisions.map { $0.filter { !gone.contains($0.key) } }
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
            let items = items, vectors = vision, base = judge, hint = blurHint, index = clip, options = tuning.options, pick = pick, full = !scanning
            let (r, extra) = await Task.detached(priority: .userInitiated) {
                var judge = base; judge.hints = hint?.extra(index) ?? [:]
                return (Derived(items, vectors, judge, options, pick, duplicates: full), judge.hints)
            }.value
            if Task.isCancelled { return }
            if blurExtra != extra { blurExtra = extra }
            findings = r.findings; series = r.series; months = r.months
            if full { duplicates = r.duplicates }
            seriesOf = [:]; for (n, g) in series.enumerated() { for id in g.ids { seriesOf[id] = n } }
            deriveTask = nil
            if full { adoptOldMarks() }
            refreshPurpose(); retrain(after: 0.3)
        }
    }

    // MARK: Markieren

    func isOut(_ id: String) -> Bool { marks[id] == .out }
    func verdict(_ id: String) -> Verdict { switch marks[id] { case .out: .out; case .keep: .keep; case nil: .open } }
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
        notice = Fmt.list(L("\(safe.count) photos put in the tray"), skipped > 0 ? L("\(skipped) favorites or kept photos skipped") : ""); noticeUndoes = true
    }
    func keep(_ id: String) { set([id: marks[id] == .keep ? nil : .keep]) }

    private func set(_ c: [String: Mark?], undoable: Bool = true, known: [String: Decision?]? = nil) {
        guard !c.isEmpty else { return }
        learn(c)
        if undoable { undoStack.append(Dictionary(uniqueKeysWithValues: c.keys.map { ($0, marks[$0]) })); undoDecisions.append(Dictionary(uniqueKeysWithValues: c.keys.map { ($0, decisions[$0]) })) }
        for (id, m) in c { marks[id] = m }
        #if PRUEFSTAND
        for m in c.values { Snapshots.watch?(m) }
        #endif
        if let known { apply(known) } else { decide(c) }
        preferFrom(c.keys)
        do { try store?.setMarks(c.mapValues { $0?.rawValue }) } catch { scanError = error.localizedDescription }
        tally()
    }
    var canUndo: Bool { !undoStack.isEmpty }
    func undo() { if let u = undoStack.popLast() { set(u, undoable: false, known: undoDecisions.popLast()); notice = L("Undone") } }
    func clearTray() { release(out) }
    func release(_ ids: [String]) { set(Dictionary(uniqueKeysWithValues: ids.filter(isOut).map { ($0, Mark?.none) })) }
    func confirmSuspects() { oldSingles = []; UserDefaults.standard.set(true, forKey: "vergroessertGeprueft") }
    /// Zeitpunkt, ab dem ein Klick aufs Bild nicht mehr markiert
    private func loadSuspects(_ st: Store) {
        let d = UserDefaults.standard; guard !d.bool(forKey: "vergroessertGeprueft") else { return }
        if d.object(forKey: "klickOeffnetSeit") == nil { d.set(Date(), forKey: "klickOeffnetSeit") }
        oldSingles = (try? st.singleOuts(before: d.object(forKey: "klickOeffnetSeit") as! Date)) ?? []
    }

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
        return Set(open.max { pick.quality($0) < pick.quality($1) }.map { [$0.id] } ?? [])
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
    #if PRUEFSTAND
    func suspectsUntil(_ d: Date) { oldSingles = (try? store?.singleOuts(before: d)) ?? [] }
    func fakeBurst(_ ids: [String]?) { for i in items where ids?.contains(i.id) ?? (i.burst == "prüfstand") { var x = i; x.burst = ids == nil ? nil : "prüfstand"; byID[i.id] = x }; items = Array(byID.values) }
    func swap(source s: any PhotoSource) { source = s }
    var sourceNow: (any PhotoSource)? { source }
    func set(release id: String, in g: PhotoGroup) { if canRelease(id, in: g) { toggleKeep(id, in: g) } }
    #endif
    /// Ausdrücklich behalten, im Unterschied zum bloßen Vorschlag
    func chosenIn(_ g: PhotoGroup, _ id: String) -> Bool { chosen(g).contains(id) }
    func keepIn(_ g: PhotoGroup, _ id: String) {
        // Einen Vorschlag oder die letzte Wahl ändert der Klick direkt, sonst gelten die Regeln der Gruppe.
        if keepers(g).contains(id), !canRelease(id, in: g) { keep(id) } else { toggleKeep(id, in: g) }
    }
    func canRelease(_ id: String, in g: PhotoGroup) -> Bool { marks[id] == .keep && keepers(g).count > 1 }

    // MARK: Löschen (einziger Aufrufer ist der Bestätigungsdialog)

    struct Burst: Identifiable { let id: String; let ids: [String] }
    /// Serienaufnahmen, die nur zum Teil in der Ablage liegen
    var heldBursts: [Burst] {
        let keys = Set(heldBack.compactMap { byID[$0]?.burst }); guard !keys.isEmpty else { return [] }
        return Dictionary(grouping: items.filter { $0.burst.map(keys.contains) ?? false }, by: { $0.burst! })
            .map { k, v in Burst(id: k, ids: v.sorted { ($0.created ?? .distantPast, $0.id) < ($1.created ?? .distantPast, $1.id) }.map(\.id)) }
            .sorted { (byID[$0.ids[0]]?.created ?? .distantPast) > (byID[$1.ids[0]]?.created ?? .distantPast) }
    }
    /// Stand der Serien aus der Mediathek, für die Bilder in der Ablage liegen
    var burstStates: [String: BurstState] = [:]
    var burstPlan: BurstPlan { BurstPlan(out, burst: { byID[$0]?.burst }, states: burstStates, partly: PhotosLibrary.partlyWorks != false) }
    /// Bilder in der Ablage, mit denen auch behaltene Bilder derselben Serie verschwinden könnten
    var heldBack: [String] { let b = burstPlan.blocked; return b.isEmpty ? [] : out.filter(b.contains) }
    /// Ändert sich, sobald andere Serien in der Ablage liegen
    var burstKeys: Set<String> { Set(out.compactMap { byID[$0]?.burst }) }
    func refreshBursts() async {
        guard let source, source.isPhotosLibrary else { return }
        let keys = burstKeys, run = generation, s = await Task.detached { source.bursts(keys) }.value
        if run == generation { burstStates = s }
    }

    func askDelete() async {
        guard let source, !deleting else { return }
        let ids = out
        await refreshBursts()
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
            notice = L("Nothing was deleted because some files changed. Please look through the tray again.")
            deleting = false; confirming = false; scan(); return
        }
        do {
            let done = try await source.moveToTrash(ids), gone = ids.filter(done.gone.contains), size = bytes(gone), stuck = ids.count - gone.count
            do { try store.forget(gone) } catch { scanError = error.localizedDescription }
            do { if !gone.isEmpty { try store.logDeletion(count: gone.count, bytes: size) }; deleted = try store.deleted() } catch { scanError = error.localizedDescription }
            undoStack = []; undoDecisions = []
            dropped(gone)
            notice = Fmt.text(gone.isEmpty ? L("Nothing was deleted.") : L("\(gone.count) photos deleted (\(Fmt.bytes(size)))."),
                              stuck == 0 ? "" : L("macOS did not delete \(stuck) photos. They stay here."))
            if !done.lost.isEmpty { notice = L("Careful: macOS also deleted \(done.lost.count) photos that you wanted to keep. Restore them in the Photos app under “Recently Deleted”.") }
        } catch {
            let e = error as NSError
            // Im Systemdialog „Nicht erlauben“ gewählt: kein Fehler, alles bleibt in der Ablage.
            notice = e.domain == PHPhotosErrorDomain && e.code == PHPhotosError.userCancelled.rawValue ? L("Nothing was deleted.") : L("Could not delete: \(error.localizedDescription)")
        }
        deleting = false; confirming = false
        if resume { scan() }
    }

    // MARK: Persönliches Modell

    private var inGroups: Bool { section == .series || section == .duplicates }

    /// Was zählt als Entscheidung? Überzählige aus Strecken nicht: Sie waren doppelt, nicht unerwünscht.
    private func decide(_ c: [String: Mark?]) {
        var new: [String: Decision?] = [:]
        // Wer viele Bilder auf einmal ablegt, hat nicht jedes einzeln beurteilt.
        let bulk = min(1, max(0.1, 30 / Float(c.count))) * (section == .forYou && c.count > 1 ? 0.3 : 1)
        for (id, m) in c {
            guard let m else { if let d = decisions[id] { stash[id] = d; new[id] = Decision?.none }; continue }
            guard learning, let i = byID[id], i.kind == .photo else { continue }
            if m == .out, inGroups { if decisions[id] != nil { new[id] = Decision?.none }; continue }
            if section == .tray, m == .out { if let d = stash[id] { new[id] = d }; continue }   // nur zurückgeholt
            new[id] = Decision(item: i, vector: clip.vector(id) ?? [], keep: m == .keep, weight: inGroups ? 0.5 : bulk)
        }
        apply(new)
    }
    private func apply(_ new: [String: Decision?]) {
        guard !new.isEmpty else { return }
        for (id, d) in new { decisions[id] = d }
        newSince += new.count
        do { try store?.decide(new, kind: activeModel.kind) } catch { scanError = error.localizedDescription }
        retrain(after: 1)
    }

    /// Eine Strecke lehrt etwas, sobald alles außer den behaltenen Bildern in der Ablage liegt.
    private func preferFrom(_ ids: some Sequence<String>) {
        let touched = Set(ids.compactMap { seriesOf[$0] }).filter(series.indices.contains)
        guard !touched.isEmpty else { return }
        var new: [Preference] = [], keys: [String] = []
        for n in touched {
            let g = series[n], k = keepers(g), out = g.ids.filter(isOut)
            guard section == .series || preferences[g.id] != nil else { continue }
            keys.append(g.id)
            guard learning, !k.isEmpty, !out.isEmpty, k.count + out.count == g.ids.count else { continue }
            let own: Float = k.contains(g.best) ? 0.25 : 1
            new += k.flatMap { w in out.compactMap { l in byID[w].flatMap { a in byID[l].map { Preference(win: a, lose: $0, weight: own, group: g.id) } } } }.prefix(40)
        }
        guard !keys.isEmpty else { return }
        for g in keys { preferences[g] = nil }
        for p in new { preferences[p.group, default: []].append(p) }
        do { try store?.prefer(new, groups: keys) } catch { scanError = error.localizedDescription }
        retrain(after: 1)
    }

    /// Einmalig: Markierungen aus früheren Versionen übernehmen.
    private func adoptOldMarks() {
        guard learning, let store, !store.adopted else { return }
        let grouped = Set((series + duplicates).flatMap(\.ids)); var new: [String: Decision?] = [:]
        for (id, m) in marks where decisions[id] == nil {
            guard let i = byID[id], i.kind == .photo, m == .keep || !grouped.contains(id) else { continue }
            new[id] = Decision(item: i, vector: clip.vector(id) ?? [], keep: m == .keep, weight: 0.5)
        }
        for l in lessons where byID[l.id] == nil && decisions[l.id] == nil {   // schon gelöscht, nur der Vektor ist noch da
            new[l.id] = Decision(item: Item(id: l.id, name: "", created: nil, modified: nil, width: 0, height: 0), vector: l.vector, keep: l.keep, weight: 0.5)
        }
        store.adopted = true; apply(new)
    }

    private func retrain(after delay: Double) {
        trainTask?.cancel()
        trainTask = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if Task.isCancelled { return }
            let on = learning, index = clip, items = items, marks = marks, pairs = preferences.values.flatMap { $0 }
            let known = decisions.values.map { d in var d = d; if let v = index.vector(d.item.id) { d.vector = v }; return d }
            let taken = Set(decisions.keys)
            let r = await Task.detached(priority: .userInitiated) { () -> (Taste?, PickRule?, [String: Float]) in
                guard on else { return (nil, nil, [:]) }
                let photos = items.filter { $0.kind == .photo && $0.state == .analyzed && !taken.contains($0.id) && index.row[$0.id] != nil }.sorted { $0.id < $1.id }
                let liked = photos.filter(\.favorite).prefix(300).map { Decision(item: $0, vector: index.vector($0.id)!, keep: true, weight: 0.3, implied: true) }
                let free = photos.filter { !$0.favorite && marks[$0.id] == nil }, step = max(1, free.count / 800)
                let t = Taste.train(known + liked, background: stride(from: 0, to: free.count, by: step).map { (free[$0], index.vector(free[$0].id)!) })
                return (t, PickRule.train(pairs), t?.isUseful == true ? t!.values(items, index) : [:])
            }.value
            if Task.isCancelled { return }
            taste = r.0; pickRule = r.1; tasteValues = r.2
            if section != .forYou { fillForYou() }
            if !inGroups { usePickRule() }
        }
    }
    /// Nicht mitten in der Durchsicht: Der Vorschlag soll nicht unter dem Mauszeiger wechseln.
    func usePickRule() {
        let p = pickRule?.isBetter == true ? pickRule! : PickRule()
        if p != pick { pick = p; derive(after: 0) }
    }

    /// Was hier nie steht: Favoriten, schon Entschiedenes, mögliche Nachweise und alles aus den letzten 30 Tagen.
    private func eligible(_ i: Item, _ newest: Date) -> Bool {
        i.kind == .photo && i.state == .analyzed && !i.favorite && marks[i.id] == nil && decisions[i.id] == nil && !purpose.held.contains(i.id) && (i.created ?? .distantFuture) < newest
    }
    func fillForYou() {
        newSince = 0
        let newest = Date().addingTimeInterval(-30 * 86400), pool = items.filter { eligible($0, newest) }
        let limit = Float(forYouLimit)
        forYou = pool.filter { (tasteValues[$0.id] ?? 0) >= limit && (forYouFaces || ($0.metrics?.faces ?? 1) == 0) }
            .sorted { (tasteValues[$0.id]!, $0.id) > (tasteValues[$1.id]!, $1.id) }.prefix(500).map(\.id)
        // Fragen: Am meisten lehrt, wo das Modell schwankt. Vorher eine Mischung aus Zweckfotos und beliebigen Bildern.
        var ranked: [Item]
        if tasteValues.isEmpty {
            let mixed = pool.shuffled(), a = mixed.filter { purpose.motif[$0.id] != nil }.prefix(150), b = mixed.filter { purpose.motif[$0.id] == nil }.prefix(300)
            ranked = (0..<max(a.count, b.count)).flatMap { n in [a.dropFirst(n).first, b.dropFirst(n).first].compactMap { $0 } }
        } else { ranked = Array(pool.sorted { (abs(tasteValues[$0.id] ?? 0.5) - 0.5).magnitude < (abs(tasteValues[$1.id] ?? 0.5) - 0.5).magnitude }.prefix(400)) }
        var picked: [Item] = []
        for i in ranked where clip.row[i.id] != nil && picked.count < 40 { if !picked.suffix(12).contains(where: { (clip.similarity($0.id, i.id) ?? 0) > 0.8 }) { picked.append(i) } }
        questions = picked.map(\.id)
    }
    func answer(_ id: String, keep: Bool) { questions.removeAll { $0 == id }; set([id: keep ? .keep : .out]); if questions.count < 6 { fillForYou() } }
    func skip(_ id: String) { questions.removeAll { $0 == id }; if questions.count < 6 { fillForYou() } }

    var decidedOut: Int { decisions.values.count { !$0.keep && !$0.vector.isEmpty } }
    var decidedKeep: Int { decisions.values.count { $0.keep && !$0.vector.isEmpty } }
    var decidedWeight: (out: Float, keep: Float) {
        decisions.values.reduce(into: (out: 0, keep: 0)) { s, d in if !d.vector.isEmpty { if d.keep { s.keep += d.weight } else { s.out += d.weight } } }
    }
    func vector(_ id: String) -> [Float]? { clip.vector(id) }
    /// Beispiele für die Erklärung: klar weg, klar behalten und unsicher im Wechsel
    func tasteExamples() -> [String] {
        let newest = Date().addingTimeInterval(-30 * 86400)
        let keep = items.filter { tasteValues[$0.id] != nil && eligible($0, newest) }.sorted { (tasteValues[$0.id]!, $0.id) < (tasteValues[$1.id]!, $1.id) }.prefix(4).map(\.id)
        let all = (0..<4).flatMap { n in [forYou.dropFirst(n).first, keep.dropFirst(n).first, questions.dropFirst(n).first].compactMap { $0 } }
        var seen = Set<String>(); return all.filter { seen.insert($0).inserted }
    }
    /// Entschiedene Bilder, die es noch gibt, nach Ähnlichkeit des Motivs
    func nearestDecided(_ id: String) -> [(id: String, keep: Bool)] {
        decisions.values.compactMap { d in byID[d.item.id] == nil || d.item.id == id ? nil : clip.similarity(id, d.item.id).map { (d.item.id, d.keep, $0) } }
            .sorted { $0.2 > $1.2 }.prefix(5).map { ($0.0, $0.1) }
    }
    var explaining = false
    /// Motive, bei denen deine Vorlieben am deutlichsten sind
    var tasteMotifs: (out: [String], keep: [String]) {
        var sum: [String: (Float, Int)] = [:]
        for (id, m) in purpose.motif { if let v = tasteValues[id] { sum[m, default: (0, 0)].0 += v; sum[m]!.1 += 1 } }
        let r = sum.filter { $0.value.1 >= 5 }.map { ($0.key, $0.value.0 / Float($0.value.1)) }.sorted { $0.1 > $1.1 }
        return (r.prefix(3).filter { $0.1 > 0.6 }.compactMap { Motif.named($0.0)?.title }, r.suffix(3).reversed().filter { $0.1 < 0.4 }.compactMap { Motif.named($0.0)?.title })
    }

    // MARK: Zweckfotos

    /// Ordnet neu zu, ohne Bilder noch einmal anzufassen. Was du gerade bearbeitest, bleibt dabei an seinem Platz.
    func refreshPurpose(after delay: Double = 0) {
        guard let texts = purposeTexts else { return }
        purposeTask?.cancel()
        purposeTask = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if Task.isCancelled { return }
            let items = items, index = clip, lessons = learning ? lessons : [], options = purposeOptions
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
            let (t, b) = try await Task.detached(priority: .utility) { (try PurposeTexts(dim: m.dimensions) { try s.embed(text: $0) }, try BlurHint(model: m) { try s.embed(text: $0) }) }.value
            if activeModel == m { purposeTexts = t; blurHint = b; refreshPurpose(); derive(after: 0) }
        } catch { modelError = error.localizedDescription }
    }

    /// Gelernt wird nur aus Bildern, die als Zweckfoto oder unter „Mehr davon“ zu sehen waren.
    private func learn(_ c: [String: Mark?]) {
        let known = Set(lessons.map(\.id)), similar = section == .alike ? Set(alike.ids) : []
        var new: [Lesson] = [], gone: [String] = []
        for (id, m) in c where purpose.motif[id] != nil || similar.contains(id) || known.contains(id) {
            if let m, learning, let v = clip.vector(id) { new.append(Lesson(id: id, keep: m == .keep, vector: v)) } else if m == nil { gone.append(id) }
        }
        guard !new.isEmpty || !gone.isEmpty else { return }
        let changed = Set(new.map(\.id) + gone)
        lessons = Array((new + lessons.filter { !changed.contains($0.id) }).prefix(800))
        do { try store?.learn(new, forget: gone, kind: activeModel.kind) } catch { scanError = error.localizedDescription }
    }
    func forgetLessons() {
        do { try store?.forgetLessons(); store?.adopted = true; lessons = []; decisions = [:]; preferences = [:]; stash = [:]; undoDecisions = undoDecisions.map { $0.mapValues { _ in nil } }; retrain(after: 0); notice = L("Learning was reset"); refreshPurpose() } catch { scanError = error.localizedDescription }
    }

    func showAlike(_ ids: [String], title: String) {
        let v = ids.compactMap(clip.vector)
        guard !v.isEmpty else { notice = L("This photo has no vector yet"); return }
        if section != .alike { trail = [] }
        trail.append(Place(section: section, alike: alike, reach: alikeReach, loupeID: loupeID, loupe: loupe))
        alike = Alike(title: title, seed: ids, center: VectorMath.center(v), faces: ids.contains { (byID[$0]?.metrics?.faces ?? 0) > 0 })
        alikeReach = 0.4; fillAlike(); loupeID = nil; section = .alike
    }
    func goBack() {
        guard let p = trail.popLast() else { section = .purpose; return }
        alike = p.alike; alikeReach = p.reach; section = p.section
        if let l = p.loupeID, byID[l] != nil { loupe = p.loupe; loupeID = l }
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
            purposeTask?.cancel(); purposeTexts = nil; blurHint = nil; purpose = .init(); purposeReady = false
            do { lessons = try store?.lessons(m.kind) ?? []; decisions = Dictionary(try store?.decisions(m.kind).map { ($0.item.id, $0) } ?? [], uniquingKeysWith: { a, _ in a }) } catch { modelError = error.localizedDescription }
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
                notice = L("\(m.title) is ready")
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
            notice = L("\(m.title) was deleted")
        } catch { modelError = error.localizedDescription; await loadModel() }
        if resume { scan() }
    }

    // MARK: Bilder

    /// Ändert sich, sobald unter derselben Kennung ein anderes Bild liegt. Sonst entschiede man nach der alten Vorschau über die neue Datei.
    func version(_ id: String) -> String { "\(id)#\(byID[id]?.modified?.timeIntervalSinceReferenceDate ?? 0)#\(byID[id]?.bytes ?? 0)" }
    func cached(_ id: String, _ edge: Int) -> NSImage? { thumbs.object(forKey: "\(version(id))#\(edge)" as NSString) }
    func thumbnail(_ id: String, _ edge: Int) async -> NSImage? {
        if let c = cached(id, edge) { return c }
        guard let source else { return nil }
        let key = "\(version(id))#\(edge)" as NSString
        let r = await Task.detached(priority: .userInitiated) { await source.image(id, edge: edge, network: false) }.value
        guard let cg = r.image else { return nil }
        let im = NSImage(cgImage: cg, size: .init(width: cg.width, height: cg.height))
        thumbs.setObject(im, forKey: key, cost: cg.width * cg.height * 4)
        return im
    }
    func large(_ id: String, network: Bool) async -> LoadedImage {
        guard let source else { return LoadedImage(image: nil, inCloud: false) }
        return await Task.detached(priority: .userInitiated) { await PhotosLibrary.$mayCancel.withValue(true) { await source.image(id, edge: 2048, network: network) } }.valueOnCancel()
    }

    func show(_ id: String, in list: [String]) { loupe = list; loupeID = id }
    func ids(in month: Date) -> [String] {
        items.filter { $0.created.map { Calendar.current.isDate($0, equalTo: month, toGranularity: .month) } ?? false }
            .sorted { $0.created! < $1.created! }.map(\.id)
    }
}

private extension Task where Failure == Never {
    /// Reicht einen Abbruch an die losgelöste Aufgabe weiter, damit beim Blättern keine Downloads auflaufen.
    func valueOnCancel() async -> Success { await withTaskCancellationHandler { await value } onCancel: { cancel() } }
}
private extension Task where Success == Void, Failure == Error {
    func valueWithCancellation() async throws { try await withTaskCancellationHandler { try await value } onCancel: { cancel() } }
}

struct Derived: Sendable {
    var findings: [Finding: [String]] = [:]
    var series: [PhotoGroup] = [], duplicates: [PhotoGroup] = []
    var months: [AppModel.MonthBar] = []

    init(_ items: [Item], _ vectors: VectorIndex, _ judge: Judge, _ options: Grouping.Options, _ pick: PickRule, duplicates full: Bool) {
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
                case .blurred: judge.score($0) > judge.score($1)
                default: ($0.created ?? .distantPast) > ($1.created ?? .distantPast)
                }
            }.map(\.id)
        }
        months = m.values.sorted { $0.month < $1.month }
        series = Grouping.series(items, vectors, options, pick: pick)
        if full { duplicates = Grouping.duplicates(items, vectors, series: series, judge: judge, options, pick: pick) }
    }
}
