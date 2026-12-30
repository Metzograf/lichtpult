// Workbench: builds a test folder from pictures that come with macOS, and measures the hit rate.
// Never touches the photo library.
import AppKit
import CoreImage
import ImageIO
import LichtpultKit
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 3, ["stress", "create", "measure", "model", "find", "inventory", "reminder-stats", "reminder-images", "learning-stats", "blur-table", "blur-totals"].contains(args[1]) else { print("Usage: lichtpult-bench create|measure|model|find <folder>, or inventory|reminder-stats|learning-stats|blur-totals <copy of the database>"); exit(2) }
let folder = URL(fileURLWithPath: args[2])
let ctx = CIContext()

func write(_ im: CIImage, _ name: String, _ date: Date) {
    guard let cg = ctx.createCGImage(im, from: im.extent.integral) else { return }
    let u = folder.appending(path: name + ".jpg")
    let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    let exif = [kCGImagePropertyExifDateTimeOriginal: FolderLibrary.exif.string(from: date)]
    CGImageDestinationAddImage(d, cg, [kCGImagePropertyExifDictionary: exif, kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    CGImageDestinationFinalize(d)
}

let modelFolder = URL.applicationSupportDirectory.appending(path: "Lichtpult/Modelle/siglip2")
if args[1] == "stress" {
    // Load test with artificial vectors in the size of a real library
    var v = VectorIndex(); var items: [Item] = []; let n = Int(args[2]) ?? 24_500
    var rng = SystemRandomNumberGenerator(); let t0 = Date(timeIntervalSince1970: 1_500_000_000)
    for i in 0..<n {
        var it = Item(id: "\(i)", name: "", created: t0.addingTimeInterval(Double(i) * 60), modified: nil, width: 4000, height: 3000)
        var m = Metrics(); m.p99 = 1; m.std = 0.2; m.analyzedPixels = 512; it.metrics = m; it.state = .analyzed
        items.append(it); v.set(it.id, VectorMath.normalized((0..<768).map { _ in Float.random(in: -1...1, using: &rng) }))
    }
    var t = Date(); let s = Grouping.series(items, v); print("scenes", Date().timeIntervalSince(t), "s")
    t = Date(); _ = Grouping.duplicates(items, v, series: s, judge: Judge()); print("duplicates", Date().timeIntervalSince(t), "s")
    t = Date(); _ = v.nearest(to: v.vector("5")!, limit: 200); print("search", Date().timeIntervalSince(t), "s")
} else if args[1] == "model" {
    try SigLIP.activate(await SigLIP.prepare(.base, beside: modelFolder) { _ in }, at: modelFolder)
    print("Installed and tested:", modelFolder.path)
} else if args[1] == "find" {
    let model = try SigLIP(.base, folder: modelFolder); try model.selfTest(); let lib = FolderLibrary(root: folder)
    var index = VectorIndex()
    for i in try await lib.list() where i.name.hasPrefix("ok_") {
        if let c = await lib.image(i.id, edge: 512, network: false).image { index.set(i.name, try model.embed(image: c)) }
    }
    for q in args.dropFirst(3) {
        print(q, "=>", index.nearest(to: try model.embed(text: q), limit: 3).map { "\($0.id) \(String(format: "%.3f", $0.score))" })
    }
} else if args[1] == "inventory" {
    // Opens a COPY of the database with the current code and counts. Never pass the real file.
    guard !folder.path.hasPrefix(URL.applicationSupportDirectory.path) else { print("Pass a copy of the database."); exit(2) }
    let s = try Store(url: folder), items = try s.items(), v = try s.vectors(.vision), t = Date()
    print("items", items.count, "analyzed", items.count { $0.state == .analyzed }, "vectors", try s.vectorCounts().map { "\($0.rawValue) \($1)" }.sorted(), "marks", try s.marks().count, "deleted", try s.deleted().count)
    let g = Grouping.series(items, v), t1 = Date(), d = Grouping.duplicates(items, v, series: g, judge: Judge())
    print("scenes", g.count, "in", t1.timeIntervalSince(t), "s, duplicates", d.count, "in", Date().timeIntervalSince(t1), "s")
    for (gap, sim) in [(30.0, Float(0.80)), (1800, 0.80), (180, 0.60), (180, 0.95)] {
        var o = Grouping.Options(); o.gap = gap; o.seriesSimilarity = sim
        let g = Grouping.series(items, v, o); print("Pause \(Int(gap)) s, similarity \(sim):", g.count, "scenes,", g.reduce(0) { $0 + $1.ids.count }, "photos")
    }
} else if args[1] == "reminder-stats" {
    try purposeStatistics(folder, modelFolder)
} else if args[1] == "reminder-images" {
    drawPurposeImages()
} else if args[1] == "learning-stats" {
    try tasteStatistics(folder)
} else if args[1] == "blur-table" {
    try await blurTable(folder, modelFolder)
} else if args[1] == "blur-totals" {
    try blurTotals(folder, modelFolder)
} else if args[1] == "create" {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data().write(to: folder.appending(path: ".lichtpult-test-folder"))
    var sources: [URL] = []
    for root in ["/Library/User Pictures/Animals", "/Library/User Pictures/Flowers", "/Library/User Pictures/Nature", "/Library/User Pictures/Sports", "/Library/User Pictures/Instruments"] {
        sources += (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil)) ?? []
    }
    sources = sources.filter { $0.pathExtension == "heic" }.sorted { $0.path < $1.path }
    let start = FolderLibrary.exif.date(from: "2023:03:04 10:00:00")!
    for (n, u) in sources.enumerated() {
        guard var im = CIImage(contentsOf: u) else { continue }
        let s = 1400 / max(im.extent.width, im.extent.height)
        im = im.transformed(by: .init(scaleX: min(1, s), y: min(1, s)))
        let e = im.extent, base = u.deletingPathExtension().lastPathComponent
        let day = start.addingTimeInterval(Double(n) * 86400 * 23)
        write(im, "ok_\(base)", day)
        let radius = e.width * 0.022
        switch n % 5 {
        case 0: write(im.clampedToExtent().applyingFilter("CIMotionBlur", parameters: ["inputRadius": radius, "inputAngle": Double(n) * 0.7]).cropped(to: e), "shaken_\(base)", day.addingTimeInterval(7200))
        case 1: write(im.clampedToExtent().applyingGaussianBlur(sigma: e.width * 0.012).cropped(to: e), "blurred_\(base)", day.addingTimeInterval(7200))
        case 2: write(im.applyingFilter("CIExposureAdjust", parameters: ["inputEV": -9]), "black_\(base)", day.addingTimeInterval(7200))
        case 3: write(im.applyingFilter("CIExposureAdjust", parameters: ["inputEV": -1]).composited(over: im), "double_\(base)", day.addingTimeInterval(86400 * 90)); write(im, "double2_\(base)", day.addingTimeInterval(86400 * 91))
        default:
            for k in 1...5 {   // scene: slightly shifted crops, seconds apart
                let f = CGFloat(k) * 0.012
                var c = im.transformed(by: CGAffineTransform(rotationAngle: f / 2)).cropped(to: e.insetBy(dx: e.width * (0.05 + f), dy: e.height * (0.05 + f / 2)))
                if k == 3 { let x = c.extent; c = c.clampedToExtent().applyingFilter("CIMotionBlur", parameters: ["inputRadius": radius, "inputAngle": 0.4]).cropped(to: x) }
                write(c, "scene_\(base)_\(k)", day.addingTimeInterval(Double(k) * 4))
            }
        }
    }
    let white = CIImage(color: .init(red: 0.98, green: 0.98, blue: 0.97)).cropped(to: CGRect(x: 0, y: 0, width: 1200, height: 900))
    write(white, "white_1", start.addingTimeInterval(5_000_000))
    write(CIImage(color: .init(red: 0.45, green: 0.2, blue: 0.16)).cropped(to: white.extent), "covered_finger", start.addingTimeInterval(9_000_000))
    print("Test folder:", folder.path)
} else {
    let lib = FolderLibrary(root: folder)
    let db = FileManager.default.temporaryDirectory.appending(path: "bench-\(UUID().uuidString).sqlite")
    let store = try Store(url: db)
    let t = Date()
    try await PhotoScanner(source: lib, store: store, siglip: nil, network: false).run(known: [:], withSiglip: [], gone: { _ in }, update: { _, _ in })
    let items = try store.items().sorted { $0.name < $1.name }, vec = try store.vectors(.vision)
    print("\(items.count) photos in \(String(format: "%.1f", Date().timeIntervalSince(t))) s, \(vec.count) vectors")
    let judge = Judge()
    for i in items {
        let m = i.metrics ?? Metrics()
        print(i.name.padding(toLength: 30, withPad: " ", startingAt: 0), String(format: "blur %.2f motion %.2f mean %.2f std %.3f p01 %.2f p99 %.2f aes %+.2f smudge %.2f", m.blur, m.motion, m.mean, m.std, m.p01, m.p99, m.aesthetic, m.smudge), m.utility ? "utility" : "", judge.finding(for: i)?.rawValue ?? "-")
    }
    let byBase = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })
    func sims(_ label: String, _ pairs: [(Item, Item)]) {
        let s = pairs.compactMap { vec.similarity($0.id, $1.id) }.sorted()
        if !s.isEmpty { print(label, "n", s.count, "min", s[0], "median", s[s.count / 2], "max", s.last!) }
    }
    var serie: [(Item, Item)] = [], dup: [(Item, Item)] = [], other: [(Item, Item)] = []
    for i in items {
        let base = i.name.split(separator: "_", maxSplits: 1).last.map(String.init) ?? ""
        if i.name.hasPrefix("scene_"), let o = byBase["ok_" + base.replacingOccurrences(of: #"_\d"#, with: "", options: .regularExpression)] { serie.append((i, o)) }
        if i.name.hasPrefix("double2_"), let o = byBase["ok_" + base] { dup.append((i, o)) }
    }
    let ok = items.filter { $0.name.hasPrefix("ok_") }
    for a in ok.indices { for b in ok.indices where b > a { other.append((ok[a], ok[b])) } }
    sims("scene    ", serie); sims("duplicate", dup); sims("unrelated", other)
    let g = Grouping.series(items, vec)
    print("Scenes:", g.count, g.map { $0.ids.count }, "best:", g.map { URL(fileURLWithPath: $0.best).lastPathComponent })
    let d = Grouping.duplicates(items, vec, series: g, judge: judge)
    print("Duplicates:", d.map { $0.ids.map { URL(fileURLWithPath: $0).lastPathComponent } })
}
