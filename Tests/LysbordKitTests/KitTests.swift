import CoreGraphics
import SQLite3
import AVFoundation
import XCTest
@testable import LysbordKit

final class KitTests: XCTestCase {
    private func image(_ w: Int = 640, _ h: Int = 480, _ f: (Int, Int) -> UInt8) -> CGImage {
        var px = [UInt8](); px.reserveCapacity(w * h)
        for y in 0..<h { for x in 0..<w { px.append(f(x, y)) } }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: .init(rawValue: 0),
                       provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
    private func item(_ id: String, _ t: Double = 0, fav: Bool = false, _ edit: (inout Metrics) -> Void = { _ in }) -> Item {
        var i = Item(id: id, name: id, created: Date(timeIntervalSince1970: t), modified: nil, width: 4000, height: 3000, bytes: 10, favorite: fav)
        var m = Metrics(); m.blur = 0.2; m.mean = 0.5; m.std = 0.2; m.p01 = 0.05; m.p99 = 0.9; m.analyzedPixels = 512
        edit(&m); i.metrics = m; i.state = .analyzed
        return i
    }
    private func vec(_ a: Float, _ b: Float) -> [Float] { var v = [Float](repeating: 0, count: 768); v[0] = a; v[1] = b; return VectorMath.normalized(v) }

    func testBlackWhiteAndBlank() {
        let j = Judge()
        for (value, expected) in [(UInt8(3), Finding.black), (252, .white), (110, .blank)] {
            var i = item("a"); i.metrics = Quality.measure(image { _, _ in value })
            XCTAssertEqual(j.finding(for: i), expected)
        }
    }
    func testNightShotWithLightsIsNotBlack() {
        var i = item("n"); i.metrics = Quality.measure(image { x, y in (x / 20 + y / 20) % 12 == 0 ? 230 : 4 })
        XCTAssertNotEqual(Judge().finding(for: i), .black)
    }
    func testBlurRisesWithSmoothing() {
        let sharp = Quality.measure(image { x, y in (x / 16 + y / 16) % 2 == 0 ? 40 : 210 })!
        let soft = Quality.measure(image { x, y in UInt8(125 + 85 * sin(Double(x) / 22) * sin(Double(y) / 22)) })!
        XCTAssertLessThan(sharp.blur, 0.4); XCTAssertGreaterThan(soft.blur, 0.7)
    }
    func testTinyPreviewIsNeverCalledBlurred() {
        XCTAssertEqual(Judge().finding(for: item("a") { $0.blur = 0.95 }), .blurred)
        XCTAssertNil(Judge().finding(for: item("a") { $0.blur = 0.95; $0.analyzedPixels = 200 }))
    }

    /// Grain looks sharp to the measurement: then the image model helps to decide, but only for a clear signal.
    func testModelFindsGrainyBlur() throws {
        func e(_ t: String) -> [Float] { var v = [Float](repeating: 0, count: 768); v[BlurHint.blurred.firstIndex(of: t) ?? 3] = 1; return v }
        let h = try XCTUnwrap(BlurHint(model: .base, embed: e)); XCTAssertNil(BlurHint(model: .large, embed: e))
        var x = VectorIndex()
        for (id, m) in [("scharf", Float(-0.01)), ("knapp", 0.02), ("wackel", 0.06)] { var v = [Float](repeating: 0, count: 768); v[1] = 0.07 + m; v[3] = 0.07; x.set(id, v) }
        var j = Judge(); j.hints = h.extra(x)
        XCTAssertEqual(Set(j.hints.keys), ["wackel"])
        XCTAssertEqual(j.finding(for: item("wackel") { $0.blur = 0.22 }), .blurred)
        XCTAssertNil(j.finding(for: item("scharf") { $0.blur = 0.22 })); XCTAssertNil(Judge().finding(for: item("wackel") { $0.blur = 0.22 }))
    }
    func testSeriesNeedsTimeAndSimilarity() {
        var v = VectorIndex()
        let items = [item("a", 0), item("b", 5) { $0.blur = 0.9 }, item("c", 10), item("fremd", 12), item("spaeter", 5000)]
        for i in items { v.set(i.id, i.id == "fremd" ? vec(0, 1) : vec(1, 0.05)) }
        let g = Grouping.series(items, v)
        XCTAssertEqual(g.map(\.ids), [["a", "b", "c"]]); XCTAssertNotEqual(g[0].best, "b")
        XCTAssertEqual(Grouping.duplicates(items, v, series: g, judge: Judge()).first?.ids.contains("spaeter"), true)
    }
    func testFavoriteWinsAndBlackImagesAreNoDuplicates() {
        var v = VectorIndex()
        let items = [item("a", 0), item("b", 5, fav: true) { $0.blur = 0.5 }, item("s1", 9000) { $0.p99 = 0.01 }, item("s2", 90000) { $0.p99 = 0.01 }]
        for i in items { v.set(i.id, i.id.hasPrefix("s") ? vec(0, 1) : vec(1, 0)) }
        let g = Grouping.series(items, v)
        XCTAssertEqual(g.first?.best, "b"); XCTAssertTrue(Grouping.duplicates(items, v, series: g, judge: Judge()).isEmpty)
    }
    func testPairsAcrossBlocks() {
        var v = VectorIndex()
        for n in 0..<1100 { var x = [Float](repeating: 0, count: 768); x[n % 768] = 1; x[(n * 7 + 3) % 768] += 0.5; v.set("\(n)", VectorMath.normalized(x)) }
        v.set("kopie", v.vector("3")!)
        XCTAssertTrue(v.pairs(among: Array(0..<v.count), above: 0.999).contains { $0 == (3, 1100) })
    }
    func testStoreRoundTripAndForget() throws {
        let u = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
        do {
            let s = try Store(url: u)
            try s.save([(item("a"), [.vision: vec(1, 0)]), (item("b"), [:])]); try s.setMarks(["a": "out", "b": "keep"]); try s.setMarks(["b": nil])
        }
        let s = try Store(url: u)
        XCTAssertEqual(try s.items().count, 2); XCTAssertEqual(try s.marks(), ["a": "out"]); XCTAssertEqual(try s.vectors(.vision).vector("a"), vec(1, 0))
        try s.forget(["a"]); XCTAssertEqual(try s.items().map(\.id), ["b"]); XCTAssertTrue(try s.marks().isEmpty)
    }
    func testTokenizerMergesAndFallsBackToBytes() {
        let t = GemmaTokenizer(vocab: ["a": 5, "b": 6, "ab": 7, "▁": 8, "▁ab": 9, "<0xC3>": 10, "<0xA4>": 11], merges: [["a", "b"], ["▁", "ab"]])
        XCTAssertEqual(t.encode("ab abä"), [7, 9, 10, 11])
        let i = t.siglipInput("AB"); XCTAssertEqual(i.count, 64); XCTAssertEqual(Array(i.prefix(3)), [7, 1, 0])
    }

    private struct Fake: PhotoSource {
        var isPhotosLibrary = true; var items: [Item]
        func list() async throws -> [Item] { items }
        func bytes(of id: String) -> Int64 { 1 }
        func video(_ id: String, network: Bool) async -> LoadedVideo { LoadedVideo(item: nil, inCloud: false) }
        func image(_ id: String, edge: Int, network: Bool) async -> LoadedImage { .init(image: nil, inCloud: true) }
        func moveToTrash(_ ids: [String]) async throws -> TrashResult { XCTFail("Ein Scan darf nie löschen"); return TrashResult(gone: []) }
        func bursts(_ keys: Set<String>) -> [String: BurstState] { [:] }
        func favorites(among ids: [String]) -> Set<String> { [] }
        func replaced(among items: [Item]) -> [String] { [] }
    }
    func testScanForgetsFewButKeepsDataWhenMostIsMissing() async throws {
        let store = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite"))
        let all = (0..<200).map { item("\($0)", Double($0)) }
        try store.save(all.map { ($0, [:]) }); try store.setMarks(["199": "out"])
        let known = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        func scan(_ i: [Item]) async throws { try await PhotoScanner(source: Fake(items: i), store: store, siglip: nil, network: false).run(known: known, withSiglip: [], gone: { _ in }, update: { _, _ in }) }
        try await scan([]); XCTAssertEqual(try store.items().count, 200)
        try await scan(Array(all.prefix(20))); XCTAssertEqual(try store.items().count, 200); XCTAssertEqual(try store.marks()["199"], "out")
        try await scan(Array(all.prefix(195))); XCTAssertEqual(try store.items().count, 195)
    }
    func testFailedReloadKeepsExistingResults() async throws {
        let store = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite"))
        let old = item("a"); try store.save([(old, [.vision: vec(1, 0), .siglip: vec(0, 1)])]); try store.setMarks(["a": "keep"])
        var changed = item("a", fav: true); changed.modified = Date(); changed.metrics = nil; changed.state = .pending
        try await PhotoScanner(source: Fake(items: [changed]), store: store, siglip: nil, network: true).run(known: ["a": old], withSiglip: [], gone: { _ in XCTFail() }, update: { _, _ in })
        let now = try store.items()[0]
        XCTAssertEqual(now.state, .analyzed); XCTAssertEqual(now.metrics, old.metrics); XCTAssertTrue(now.favorite)
        XCTAssertEqual(try store.vectorCounts(), [.vision: 1, .siglip: 1]); XCTAssertEqual(try store.marks(), ["a": "keep"])
    }
    func testDeletionLogAndSeparateVectorsPerModel() throws {
        let u = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
        do {
            let s = try Store(url: u); XCTAssertEqual(try s.deleted(), .init())
            try s.logDeletion(count: 3, bytes: 5_000_000_000, at: Date(timeIntervalSince1970: 100)); try s.logDeletion(count: 1, bytes: 7)
            try s.save([(item("a"), [.siglip: vec(1, 0), .so400m: [Float](repeating: 0.5, count: 1152)])])
        }
        let s = try Store(url: u), d = try s.deleted()
        XCTAssertEqual(d.count, 4); XCTAssertEqual(d.bytes, 5_000_000_007); XCTAssertEqual(d.since, Date(timeIntervalSince1970: 100))
        XCTAssertEqual(try s.vectors(.so400m, dim: 1152).count, 1); XCTAssertEqual(try s.vectors(.siglip).vector("a"), vec(1, 0))
    }
    func testChangedFileLosesDeletionMark() async throws {
        let store = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite"))
        var a = item("a"), b = item("b"); a.modified = Date(timeIntervalSince1970: 1); b.modified = a.modified
        try store.save([(a, [.vision: vec(1, 0)]), (b, [.vision: vec(1, 0)])]); try store.setMarks(["a": "out", "b": "out"])
        var other = a; other.modified = Date(timeIntervalSince1970: 2); other.state = .pending; other.metrics = nil
        var same = b; same.favorite = true
        try await PhotoScanner(source: Fake(isPhotosLibrary: false, items: [other, same]), store: store, siglip: nil, network: false).run(known: ["a": a, "b": b], withSiglip: [], gone: { _ in }, update: { _, _ in })
        XCTAssertEqual(try store.marks(), ["b": "out"]); XCTAssertEqual(try store.vectors(.vision).ids, ["b"])
        let now = try store.items().first { $0.id == "a" }
        XCTAssertNotEqual(now?.state, .analyzed); XCTAssertEqual(now?.modified, other.modified)
    }
    // MARK: Safety

    private func temporaryFolder() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appending(path: "lysbord-\(UUID())"); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    /// A video file must not send the player to other files or servers.
    func testVideoPlaysOnlyItsOwnFile() async throws {
        let dir = try temporaryFolder(), f = dir.appending(path: "a.mp4"), lib = FolderLibrary(root: dir); try Data("x".utf8).write(to: f)
        let v = await lib.video(f.path, network: false), a = try XCTUnwrap(v.item?.asset as? AVURLAsset)
        XCTAssertEqual(a.url, f); XCTAssertEqual(a.referenceRestrictions, .forbidAll)
        let none = await lib.video(dir.path + "/b.mp4", network: true); XCTAssertNil(none.item); XCTAssertFalse(none.inCloud)
    }
    /// Renaming keeps the date. Then only the size shows that a different photo is at the path.
    func testSwappedFileWithSameDateLosesDeletionMark() async throws {
        let store = try Store(url: try temporaryFolder().appending(path: "a.sqlite"))
        var a = item("a"); a.modified = Date(timeIntervalSince1970: 1)
        try store.save([(a, [.vision: vec(1, 0)])]); try store.setMarks(["a": "out"])
        var other = a; other.bytes = 11; other.state = .pending; other.metrics = nil
        try await PhotoScanner(source: Fake(isPhotosLibrary: false, items: [other]), store: store, siglip: nil, network: false).run(known: ["a": a], withSiglip: [], gone: { _ in }, update: { _, _ in })
        XCTAssertTrue(try store.marks().isEmpty); XCTAssertEqual(try store.vectors(.vision).count, 0); XCTAssertEqual(try store.items()[0].bytes, 11)
    }
    func testReplacedSeesSizeDateAndLinks() throws {
        let dir = try temporaryFolder(), f = dir.appending(path: "a.jpg"), day = Date(timeIntervalSince1970: 1_700_000_000), lib = FolderLibrary(root: dir)
        func write(_ n: Int) throws { try Data(repeating: 1, count: n).write(to: f); try FileManager.default.setAttributes([.modificationDate: day], ofItemAtPath: f.path) }
        try write(10); var i = item(f.path); i.modified = day; i.bytes = 10
        XCTAssertEqual(lib.replaced(among: [i]), [])
        try write(11); XCTAssertEqual(lib.replaced(among: [i]), [f.path])
        try FileManager.default.removeItem(at: f); XCTAssertEqual(lib.replaced(among: [i]), [f.path])
    }
    /// If a subfolder becomes a link after the scan, the deletion must not follow it to the outside.
    func testTrashRefusesAnythingOutsideTheFolder() async throws {
        let dir = try temporaryFolder(), outside = try temporaryFolder(), fm = FileManager.default
        let real = outside.appending(path: "a.jpg"); try Data([1]).write(to: real)
        try fm.createSymbolicLink(at: dir.appending(path: "unter"), withDestinationURL: outside)
        try fm.createSymbolicLink(at: dir.appending(path: "link.jpg"), withDestinationURL: real)
        try fm.createDirectory(at: dir.appending(path: "ordner.jpg"), withIntermediateDirectories: true)
        for bad in ["unter/a.jpg", "link.jpg", "ordner.jpg", "fehlt.jpg"].map({ dir.appending(path: $0).path }) + [real.path] {
            do { _ = try await FolderLibrary(root: dir).moveToTrash([bad]); XCTFail(bad) } catch {}
        }
        XCTAssertTrue(fm.fileExists(atPath: real.path)); XCTAssertTrue(fm.fileExists(atPath: dir.appending(path: "ordner.jpg").path))
        XCTAssertTrue(FileFacts.isInside(dir.appending(path: "x/a.jpg").path, dir)); XCTAssertFalse(FileFacts.isInside(dir.path + "2/a.jpg", dir))
    }
    func testFolderDatabasesDoNotCollide() throws {
        let a = URL(fileURLWithPath: "/Users/anna/Pictures/av"), b = URL(fileURLWithPath: "/Users/anna/Pictures/o8")
        XCTAssertEqual(FolderDatabase.oldName(a), FolderDatabase.oldName(b)); XCTAssertNotEqual(FolderDatabase.name(a), FolderDatabase.name(b)); XCTAssertEqual(FolderDatabase.name(a), FolderDatabase.name(a))
    }
    func testOldFolderDatabaseIsAdoptedOnlyByItsOwner() throws {
        let support = try temporaryFolder(), a = URL(fileURLWithPath: "/Users/anna/Pictures/av"), b = URL(fileURLWithPath: "/Users/anna/Pictures/o8")
        do { let s = try Store(url: support.appending(path: FolderDatabase.oldName(a) + ".sqlite")); try s.save([(item(a.path + "/x.jpg"), [:])]); try s.setMarks([a.path + "/x.jpg": "keep"]) }
        func new(_ u: URL) -> URL { support.appending(path: FolderDatabase.name(u) + ".sqlite") }
        FolderDatabase.adoptOld(b, in: support); XCTAssertFalse(FileManager.default.fileExists(atPath: new(b).path))
        FolderDatabase.adoptOld(a, in: support); XCTAssertEqual(try Store(url: new(a)).marks(), [a.path + "/x.jpg": "keep"])
    }
    /// "Reset" and "forget" also apply to the files next to the database.
    func testForgottenDataLeavesNoTraceOnDisk() throws {
        let u = try temporaryFolder().appending(path: "a.sqlite"), s = try Store(url: u)
        try s.save((0..<50).map { (item("GEHEIM-\($0)"), [.siglip: vec(1, 0)]) })
        try s.learn((0..<50).map { Lesson(id: "LEKTION-\($0)", keep: true, vector: vec(1, 0)) }, kind: .siglip)
        func traces(_ t: String) throws -> Bool { try ["", "-wal"].contains { try Data(contentsOf: URL(fileURLWithPath: u.path + $0)).range(of: Data(t.utf8)) != nil } }
        XCTAssertTrue(try traces("GEHEIM-")); XCTAssertTrue(try traces("LEKTION-"))
        try s.forget((0..<50).map { "GEHEIM-\($0)" }); XCTAssertFalse(try traces("GEHEIM-"))
        try s.forgetLessons(); XCTAssertFalse(try traces("LEKTION-"))
    }
    func testDamagedRowsDoNotCrash() throws {
        let u = try temporaryFolder().appending(path: "a.sqlite"); do { _ = try Store(url: u) }
        var db: OpaquePointer?; sqlite3_open(u.path, &db)
        XCTAssertEqual(sqlite3_exec(db, "INSERT INTO items VALUES('a', x''); INSERT INTO vectors VALUES(NULL, 'vision', x''); INSERT INTO marks VALUES(NULL, 'out')", nil, nil, nil), SQLITE_OK); sqlite3_close(db)
        let s = try Store(url: u); XCTAssertTrue(try s.items().isEmpty); XCTAssertEqual(try s.vectors(.vision).count, 0); XCTAssertEqual(try s.marks().count, 1)
    }
    func testOnlyTrulyMissingFilesAreForgotten() throws {
        let dir = try temporaryFolder(), f = dir.appending(path: "da.jpg"); try Data([1]).write(to: f)
        XCTAssertEqual(FolderLibrary(root: dir).confirmedMissing([f.path, dir.path + "/weg.jpg", dir.path + "/weg/a.jpg"]), [dir.path + "/weg.jpg", dir.path + "/weg/a.jpg"])
        XCTAssertEqual(FileFacts.size(.max), 1 << 50); XCTAssertEqual(FileFacts.size(nil), 0); XCTAssertEqual(FileFacts.size(5_000_000_000), 5_000_000_000)
    }

    func testVectorRemoveKeepsOthersIntact() {
        var v = VectorIndex(); v.set("a", vec(1, 0)); v.set("b", vec(0, 1)); v.set("c", vec(1, 1))
        v.remove("a"); v.remove("fehlt"); XCTAssertNil(v.vector("a")); XCTAssertEqual(v.vector("b"), vec(0, 1)); XCTAssertEqual(v.vector("c"), vec(1, 1))
        v.remove("b"); v.remove("c"); XCTAssertEqual(v.count, 0); XCTAssertTrue(v.data.isEmpty)
    }

    // Artificial texts: each subject gets its own axis, memories share axis 700.
    private func axis(_ parts: [Int: Float]) -> [Float] { var v = [Float](repeating: 0, count: 768); for (i, x) in parts { v[i] = x }; return VectorMath.normalized(v) }
    private var texts: PurposeTexts {
        PurposeTexts(dim: 768) { p in self.axis([Motif.all.firstIndex { $0.prompts.contains(p) } ?? 700: 1]) }
    }
    private func at(_ id: String) -> Int { Motif.all.firstIndex { $0.id == id }! }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testPurposeStacksOccasionsAndProtects() {
        let car = at("mietwagen"), plate = at("kennzeichen"), old = now.timeIntervalSince1970 - 86400 * 800
        var v = VectorIndex()
        var items = [item("a", old), item("b", old + 60), item("k", old + 120), item("schwach", old + 180), item("fav", old + 200, fav: true), item("gesicht", old + 210) { $0.faces = 1 },
                     item("einzeln", old + 90000), item("neu", now.timeIntervalSince1970 - 86400 * 100), item("strand", old + 100), item("aus", old + 5)]
        for i in items { v.set(i.id, axis([car: 0.5, 700: 0.1, 701: 0.8])) }
        v.set("k", axis([plate: 0.5, 701: 0.8])); v.set("schwach", axis([car: 0.515, 700: 0.5, 701: 0.7])); v.set("strand", axis([car: 0.3, 700: 0.6])); v.set("aus", axis([at("essen"): 1]))
        items.append(item("ohneVektor", old + 30))
        let r = Purpose.find(items.shuffled(), v, texts, now: now)
        XCTAssertEqual(r.occasions.map(\.ids), [["a", "b", "k", "schwach"], ["einzeln"]])
        XCTAssertEqual(r.occasions[0].motif, "mietwagen"); XCTAssertNotNil(r.occasions[1].year); XCTAssertEqual(r.held, ["neu"])
        XCTAssertNil(Purpose.find(items, v, texts, keep: ["einzeln"], now: now).motif["einzeln"])
        XCTAssertNotNil(Purpose.find(items, v, texts, keep: ["einzeln"], pinned: ["einzeln"], now: now).motif["einzeln"])
        var o = Purpose.Options(); o.enabled = ["essen"]; XCTAssertEqual(Purpose.find(items, v, texts, o, now: now).motif, ["aus": "essen"])
    }
    func testLessonsMoveBorderlineOnly() {
        let car = at("mietwagen"), old = now.timeIntervalSince1970 - 86400 * 800; var v = VectorIndex()
        let border = axis([car: 0.51, 700: 0.50, 702: 0.7]), clear = axis([car: 0.6, 700: 0.55, 702: 0.55]), memory = axis([car: 0.50, 700: 0.51, 702: 0.7])
        let items = [item("grenze", old), item("klar", old + 90000), item("erinnerung", old + 190000)]
        v.set("grenze", border); v.set("klar", clear); v.set("erinnerung", memory)
        func ids(_ l: [Lesson]) -> Set<String> { Set(Purpose.find(items, v, texts, lessons: l, now: now).motif.keys) }
        XCTAssertEqual(ids([]), ["klar"])
        XCTAssertEqual(ids([Lesson(id: "x", keep: false, vector: border)]), ["klar", "grenze"])   // a memory is never added
        XCTAssertEqual(ids([Lesson(id: "y", keep: true, vector: clear)]), [])
        XCTAssertEqual(ids([Lesson(id: "klar", keep: true, vector: clear)]), ["klar"])            // do not learn from itself
    }
    func testLessonsSurviveDeletionAndMatrixMatchesDotProduct() throws {
        let u = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
        do { let s = try Store(url: u); try s.save([(item("a"), [.siglip: vec(1, 0)]), (item("b"), [:])]); try s.learn([Lesson(id: "alt", keep: false, vector: vec(1, 1))], kind: .so400m); try s.learn([Lesson(id: "a", keep: false, vector: vec(1, 0)), Lesson(id: "b", keep: true, vector: vec(0, 1))], kind: .siglip); try s.forget(["a"]) }
        let s = try Store(url: u)
        XCTAssertEqual(Set(try s.lessons(.siglip).map { $0.id.hasPrefix("entfernt-") ? "entfernt" : $0.id }), ["b", "entfernt"]); XCTAssertTrue(try s.lessons(.so400m)[0].id.hasPrefix("entfernt-"))   // old entry without a photo
        try s.learn([], forget: ["b"], kind: .siglip); XCTAssertEqual(try s.lessons(.siglip).map(\.keep), [false]); try s.forgetLessons(); XCTAssertTrue(try s.lessons(.siglip).isEmpty)
        var v = VectorIndex(); for n in 0..<3000 { v.set("\(n)", vec(Float(n % 7) + 1, Float(n % 5))) }
        let q = [vec(1, 2), vec(3, 1)], p = v.products(rows: Array(0..<3000), transposed: VectorMath.transposed(q, dim: 768), count: 2)
        v.set("q", q[1]); XCTAssertEqual(p[2999 * 2 + 1], v.similarity("2999", "q")!, accuracy: 1e-5)
    }
    func testBurstNeverTakesUnchosenPhotos() {
        let s = BurstState(members: ["a", "b", "c", "d"], leads: ["a"], picked: false)
        XCTAssertEqual(s.deletable(["b", "c"]), ["b", "c"]); XCTAssertEqual(s.deletable(["a", "b"]), ["b"]); XCTAssertEqual(s.deletable(["a"]), [])
        XCTAssertEqual(s.deletable(["a", "b", "c", "d", "x"]), s.members); XCTAssertEqual(s.deletable(["b"], partly: false), [])
        var p = s; p.picked = true; XCTAssertEqual(p.deletable(["b"]), []); XCTAssertEqual(p.deletable(p.members), p.members)
        p = s; p.leads = []; XCTAssertEqual(p.deletable(["b"]), []); p.leads = ["a", "b"]; XCTAssertEqual(p.deletable(["c"]), [])
        let t = BurstState(members: ["t1", "t2", "t3"], leads: ["t1"], picked: false), w = BurstState(members: ["w1", "w2"], leads: ["w1"], picked: false)
        let key = { (i: String) -> String? in i == "frei" ? nil : i == "fremd" ? "?" : i.hasPrefix("t") ? "t" : i.hasPrefix("w") ? "w" : "s" }
        let plan = BurstPlan(["frei", "fremd", "a", "b", "c", "t2", "w1", "w2"], burst: key, states: ["s": s, "t": t, "w": w])
        XCTAssertEqual(plan.blocked, ["fremd", "a"]); XCTAssertEqual(plan.partial, ["b", "c", "t2"]); XCTAssertEqual(plan.probe, ["t2"]); XCTAssertEqual(plan.siblings, ["a", "d", "t1", "t3"])
    }
    func testMotifListIsConsistent() {
        XCTAssertEqual(Set(Motif.all.map(\.id)).count, Motif.all.count)
        let p = Motif.all.flatMap(\.prompts) + Motif.memories; XCTAssertEqual(Set(p).count, p.count)
        XCTAssertTrue(Motif.all.allSatisfy { $0.holdMonths >= 1 && !$0.prompts.isEmpty })
    }

    private func noisy(_ a: Int, _ rng: inout SystemRandomNumberGenerator) -> [Float] { var v = (0..<768).map { _ in Float.random(in: -0.03...0.03, using: &rng) }; v[a] += 0.6; v[9] += 0.7; return VectorMath.normalized(v) }
    func testTasteLearnsPatternButNotNoise() {
        var rng = SystemRandomNumberGenerator()
        func make(_ n: Int, _ axis: Int, _ keep: Bool, _ tag: String) -> [Decision] { (0..<n).map { Decision(item: item("\(tag)\($0)", Double($0) * 86400), vector: noisy(axis, &rng), keep: keep) } }
        let d = make(40, 1, false, "w") + make(40, 2, true, "b")
        let t = Taste.train(d, background: [])!
        XCTAssertTrue(t.isUseful); XCTAssertGreaterThan(t.value(item("x"), noisy(1, &rng)), 0.7); XCTAssertLessThan(t.value(item("x"), noisy(2, &rng)), 0.3)
        var v = VectorIndex(); let probe = noisy(1, &rng); v.set("fuell", noisy(3, &rng)); v.set("p", probe)
        XCTAssertEqual(t.values([item("p")], v)["p"]!, t.value(item("p"), probe), accuracy: 1e-4)
        let r = t.reasons(item("p"), probe); XCTAssertEqual(1 / (1 + exp(-r.reduce(Float(0)) { $0 + $1.push })), t.value(item("p"), probe), accuracy: 1e-4)      // the reasons add up to exactly the value
        XCTAssertEqual(r.map(\.name).first, "Subject"); XCTAssertGreaterThan(r[0].push, 0); XCTAssertTrue(t.reasons(item("p"), [1]).isEmpty)
        XCTAssertEqual(t.tested.count, 80); XCTAssertEqual(t.tested.filter(\.keep).count, 40)
        XCTAssertNil(Taste.train(Array(d.prefix(60)), background: []))                                   // too few kept photos
        XCTAssertNil(Taste.train(Array(d.prefix(60)) + make(200, 2, true, "f").map { var x = $0; x.implied = true; return x }, background: []))   // favorites do not count
        let same = make(60, 1, false, "w") + make(60, 1, true, "b"); XCTAssertLessThan(Taste.train(same, background: [])!.quality, 0.7)
        XCTAssertEqual(Taste.auc([1, 2, 2, 3], [false, true, false, true]), 0.875, accuracy: 1e-9)
    }
    func testPickRuleLearnsOnlyWhenBetter() {
        func pairs(_ n: Int, _ winBright: Bool) -> [Preference] { (0..<n).map { g in
            let a = item("a\(g)") { $0.mean = 0.7; $0.blur = 0.35 }, b = item("b\(g)") { $0.mean = 0.3; $0.blur = 0.2 }
            return Preference(win: winBright ? a : b, lose: winBright ? b : a, weight: 1, group: "g\(g)") } }
        XCTAssertNil(PickRule.train(pairs(14, true)))
        let r = PickRule.train(pairs(40, true))!; XCTAssertTrue(r.isBetter); XCTAssertTrue(r.changes.more.contains("brighter"))
        XCTAssertFalse(PickRule.train(pairs(40, false))!.isBetter)                                         // the fixed rating is already right
        let i = item("q", fav: false) { $0.blur = 0.3; $0.aesthetic = 0.4; $0.faces = 1; $0.faceQuality = 0.6 }; XCTAssertEqual(PickRule().quality(i), Judge.quality(i), accuracy: 1e-4)
        let two = [item("hell", 0) { $0.mean = 0.7; $0.blur = 0.35 }, item("scharf", 5) { $0.mean = 0.3; $0.blur = 0.2 }]; var v = VectorIndex(); for x in two { v.set(x.id, vec(1, 0)) }
        XCTAssertEqual(Grouping.series(two, v)[0].best, "scharf"); XCTAssertEqual(Grouping.series(two, v, pick: r)[0].best, "hell")
    }
    func testDecisionsSurviveDeletionAndReset() throws {
        let u = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
        do {
            let s = try Store(url: u); XCTAssertFalse(s.adopted); s.adopted = true
            try s.save([(item("a"), [.siglip: vec(1, 0)]), (item("b"), [.siglip: vec(0, 1), .so400m: [Float](repeating: 1, count: 1152)])]); try s.setMarks(["b": "keep"])
            try s.decide(["a": Decision(item: item("a"), vector: vec(1, 0), keep: false, weight: 0.3), "b": Decision(item: item("b"), vector: vec(0, 1), keep: true), "c": Decision(item: item("c"), vector: vec(1, 1), keep: true)], kind: .siglip)
            try s.decide(["c": nil], kind: .siglip); try s.prefer([Preference(win: item("b"), lose: item("a"), weight: 1, group: "a"), Preference(win: item("b"), lose: item("x"), weight: 1, group: "g")], groups: ["a", "g"])
            try s.learn([Lesson(id: "a", keep: false, vector: vec(1, 0))], kind: .siglip); try s.forget(["a"])
        }
        let s = try Store(url: u), d = try s.decisions(.siglip), gone = d.first { !$0.keep }!
        XCTAssertTrue(s.adopted); XCTAssertEqual(d.count, 2); XCTAssertEqual(d.first { $0.keep }?.item.id, "b")
        XCTAssertEqual(gone.vector, vec(1, 0)); XCTAssertEqual(gone.weight, 0.3); XCTAssertEqual(gone.item.name, ""); XCTAssertTrue(gone.item.id.hasPrefix("entfernt-")); XCTAssertNil(gone.item.modified); XCTAssertNotNil(gone.item.metrics)
        XCTAssertTrue(try s.lessons(.siglip)[0].id.hasPrefix("entfernt-"))
        let p = try s.preferences().first { $0.group != "g" }!; XCTAssertTrue(p.group.hasPrefix("entfernt-")); XCTAssertEqual(p.group, p.lose.id); XCTAssertEqual(p.win.id, "b")
        XCTAssertEqual(try s.decisions(.so400m).first { $0.item.id == "b" }?.vector.count, 1152); XCTAssertEqual(try s.preferences().count, 2)
        try s.prefer([], groups: ["g"]); XCTAssertEqual(try s.preferences().count, 1)
        try s.forgetLessons(); XCTAssertTrue(try s.decisions(.siglip).isEmpty); XCTAssertEqual(try s.items().count, 1); XCTAssertEqual(try s.marks(), ["b": "keep"])
    }

    func testSingleOutsFindsOnlyLoneMarksBeforeDate() throws {
        let s = try Store(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")), t = Date(timeIntervalSince1970: 1000)
        func d(_ i: String, _ keep: Bool) -> Decision { Decision(item: item(i), vector: vec(1, 0), keep: keep) }
        try s.decide(["allein": d("allein", false)], kind: .siglip, at: t)
        try s.decide(["x": d("x", false), "y": d("y", false)], kind: .siglip, at: t + 1)
        try s.decide(["bleibt": d("bleibt", true)], kind: .siglip, at: t + 2); try s.decide(["zurück": d("zurück", false)], kind: .siglip, at: t + 3); try s.decide(["neu": d("neu", false)], kind: .siglip, at: t + 9)
        try s.setMarks(["allein": "out", "x": "out", "y": "out", "bleibt": "keep", "neu": "out"])
        XCTAssertEqual(try s.singleOuts(before: t + 5), ["allein"])
    }
    func testOnlySmallPreviewsNeedTheCloud() {
        func im(_ w: Int) -> LoadedImage { LoadedImage(image: CGContext(data: nil, width: w, height: w, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage(), inCloud: true) }
        var big = item("a"); big.width = 4000; big.height = 3000; var small = big; small.width = 300; small.height = 200
        XCTAssertTrue(im(360).isTooSmall(for: big)); XCTAssertFalse(im(1500).isTooSmall(for: big)); XCTAssertFalse(im(300).isTooSmall(for: small)); XCTAssertTrue(LoadedImage(image: nil, inCloud: true).isTooSmall(for: big))
    }
    func testMailKeepsEveryCharacter() throws {
        let m = Mail(subject: "Lysbord 1.0: a & b", body: "1 + 1 = 2?\nГарно #写真\n")
        let u = try XCTUnwrap(m.url), c = try XCTUnwrap(URLComponents(url: u, resolvingAgainstBaseURL: false))
        XCTAssertEqual(c.scheme, "mailto"); XCTAssertEqual(c.path, Mail.address)
        XCTAssertEqual(c.queryItems?.map(\.value), [m.subject, m.body.replacing("\n", with: "\r\n")])
        XCTAssertFalse(u.absoluteString.contains("+"))
    }

    /// Reports of other apps and old ones do not count, and nothing private from the full report gets into the text.
    func testCrashReportTakesOnlyKnownFields() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "\(UUID())"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func write(_ name: String, id: String = "app", type: String = "309", at t: Double) throws {
            let head: [String: Any] = ["bundleID": id, "bug_type": type, "app_version": "1.2", "build_version": "7", "os_version": "macOS 27.2.1 (26B131)"]
            let deep = (0..<40).map { ["imageIndex": $0 % 2, "imageOffset": $0, "symbol": "step\($0)", "sourceFile": "/Users/secret/a.swift"] as [String: Any] }
            let body: [String: Any] = [
                "modelCode": "Mac16,7", "procPath": "/Users/secret/Lysbord.app", "faultingThread": 1, "asi": ["lib": ["Fatal error: secret.jpg"]], "crashReporterKey": "secret",
                "exception": ["type": "EXC_CRASH", "signal": "SIGABRT", "message": "secret"],
                "usedImages": [["name": "Lysbord", "uuid": "AB-1", "path": "/Users/secret/x"], ["name": "SwiftUI"]],
                "threads": [["frames": []], ["name": "secret", "frames": [["imageIndex": 9, "imageOffset": 1, "symbol": "open(/Users/secret)\n"]] + deep]],
            ]
            let u = dir.appending(path: name)
            try (JSONSerialization.data(withJSONObject: head) + Data("\n".utf8) + JSONSerialization.data(withJSONObject: body)).write(to: u)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: t)], ofItemAtPath: u.path)
        }
        func latest(_ t: Double) -> CrashReport? { CrashReport.latest(in: dir, bundleID: "app", after: Date(timeIntervalSince1970: t)) }
        XCTAssertNil(latest(0))
        try write("old.ips", at: 100); try write("new.ips", at: 200); try write("other.ips", id: "other", at: 300); try write("hang.ips", type: "298", at: 400); try write("text.txt", at: 500)
        try Data("broken\n{".utf8).write(to: dir.appending(path: "broken.ips"))
        let r = try XCTUnwrap(latest(0)); XCTAssertEqual(r.date.timeIntervalSince1970, 200); XCTAssertEqual(r.version, "1.2"); XCTAssertNil(latest(200))
        XCTAssertFalse(r.text.contains("secret"), r.text); XCTAssertFalse(r.text.contains("/Users"))
        XCTAssertTrue(r.text.hasPrefix("Lysbord 1.2 (7), macOS 27.2.1 (26B131), Mac16,7\nEXC_CRASH SIGABRT")); XCTAssertTrue(r.text.contains("Build AB-1"))
        XCTAssertTrue(r.text.contains("1 Lysbord 0 step0")); XCTAssertEqual(r.text.split(separator: "\n").count, 3 + 16)
        XCTAssertLessThan(try XCTUnwrap(Mail(subject: "", body: r.text).url).absoluteString.count, 4000)
    }

    /// Each text is translated into each language and has the same placeholders everywhere.
    func testEveryTextIsTranslated() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: "Languages/Localizable.xcstrings"))) as! [String: Any]
        func slots(_ s: String) -> [String] {
            s.matches(of: #/%(?:(\d)\$)?(@|lld)/#).enumerated().map { "\($1.1.map(String.init) ?? String($0 + 1))\($1.2)" }.sorted()
        }
        for (key, entry) in json["strings"] as! [String: [String: Any]] where entry["shouldTranslate"] as? Bool != false {
            let all = entry["localizations"] as! [String: [String: Any]]
            for language in ["de", "es", "fr", "uk", "ru", "zh-Hans", "hi", "ja"] {
                guard let l = all[language] else { XCTFail("\(language): \(key)"); continue }
                let forms = ((l["variations"] as? [String: Any])?["plural"] as? [String: [String: Any]]).map { Array($0.values) } ?? [l]
                for f in forms { XCTAssertEqual(slots((f["stringUnit"] as! [String: String])["value"]!), slots(key), "\(language): \(key)") }
            }
        }
    }

    func testVersionsCompareByNumber() throws {
        XCTAssertLessThan(try XCTUnwrap(Version("1.9.3")), try XCTUnwrap(Version("v1.10")))
        XCTAssertEqual(Version("1.16"), Version("v1.16.0"))
        for bad in ["", "1", "1.x", "1..2", "1.2.3.4", "1.2-beta", "-1.2", "1.²"] { XCTAssertNil(Version(bad), bad) }
    }

    func testReleasesTakeOnlyFinishedVersionsWithADiskImage() throws {
        func entry(_ tag: String, asset: String, _ more: String = "") -> String {
            #"{"tag_name":"\#(tag)","draft":false,"prerelease":false,"body":"New:\r\n### Added\r\n\r\n- One\r\n  more\r\n* Two\r\n\r\nEnd","assets":[{"name":"\#(asset)","size":7,"browser_download_url":"https://github.com/x.dmg","digest":"sha256:ab"}]\#(more)}"#
        }
        let draft = entry("v3.0.0", asset: "Lysbord-3.0.0.dmg").replacingOccurrences(of: "draft\":false", with: "draft\":true")
        let test = entry("v2.9.0", asset: "Lysbord-2.9.0.dmg").replacingOccurrences(of: "prerelease\":false", with: "prerelease\":true")
        let json = "[\([entry("v1.9.0", asset: "Lysbord-1.9.0.dmg"), draft, test, entry("nightly", asset: "Lysbord.dmg"), entry("v1.11.0", asset: "Other-1.11.0.dmg"), entry("v1.10.0", asset: "Lysbord-1.10.0.dmg")].joined(separator: ","))]"
        let all = try Release.list(Data(json.utf8))
        XCTAssertEqual(all.map(\.version.description), ["1.10.0", "1.9.0"])
        XCTAssertEqual(all[0].changes.points, ["One more", "Two"]); XCTAssertEqual(all[0].sha256, "ab")
        XCTAssertThrowsError(try Release.list(Data("{}".utf8)))
    }

    /// The app shows this file, so each version needs points.
    func testChangelogIsReadable() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let all = Changes.all(try String(contentsOf: root.appending(path: "CHANGELOG.md"), encoding: .utf8))
        XCTAssertEqual(all.map(\.version), all.map(\.version).sorted(by: >)); XCTAssertGreaterThan(all.count, 3)
        for c in all where c.version > Version("1.13.0")! { XCTAssertFalse(c.points.isEmpty, "\(c.version)") }
    }

    func testOnlyTheDeveloperCanReplaceTheApp() {
        // An app from Apple has a valid signature, but no team and a different name.
        let foreign = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        XCTAssertTrue(Update.isSigned(foreign, "anchor apple"))
        XCTAssertFalse(Update.isSigned(foreign, "anchor apple generic and certificate leaf[subject.OU] = \"RPG2T23B9Y\""))
        XCTAssertFalse(Update.isSigned(URL(fileURLWithPath: "/nothing.app"), "anchor apple")); XCTAssertFalse(Update.isSigned(foreign, "not a rule"))
        XCTAssertFalse(Update.canReplace(foreign))
        XCTAssertThrowsError(try Update.check(foreign, is: Version("1.0.0")!, signed: "identifier \"de.metzograf.lysbord\""))
    }

    func testOldNameTakesOverDataAndSettingsOnce() throws {
        let fm = FileManager.default, base = fm.temporaryDirectory.appending(path: "lysbord-\(UUID())"), old = base.appending(path: "Lichtpult"), new = base.appending(path: "Lysbord")
        let suite = "lysbord-test-\(UUID())", d = UserDefaults(suiteName: suite)!
        defer { try? fm.removeItem(at: base); d.removePersistentDomain(forName: suite) }
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        XCTAssertFalse(OldName.isWaiting(new)); try OldName.adopt(into: new, settings: ["quelle": "fotos"], defaults: d); XCTAssertNil(d.object(forKey: "quelle"))   // new user
        try fm.createDirectory(at: old.appending(path: "Modelle"), withIntermediateDirectories: true); try Data("db".utf8).write(to: old.appending(path: "fotos.sqlite"))
        XCTAssertTrue(OldName.isWaiting(new)); d.set(0.7, forKey: "strenge")
        try OldName.adopt(into: new, settings: ["quelle": "fotos", "strenge": 0.2, "icloud": true], defaults: d)
        XCTAssertEqual(d.string(forKey: "quelle"), "fotos"); XCTAssertEqual(d.double(forKey: "strenge"), 0.7); XCTAssertTrue(d.bool(forKey: "icloud"))
        XCTAssertEqual(try Data(contentsOf: new.appending(path: "fotos.sqlite")), Data("db".utf8)); XCTAssertTrue(fm.fileExists(atPath: new.appending(path: "Modelle").path)); XCTAssertFalse(fm.fileExists(atPath: old.path))
        // Someone opens the old app again: its new, empty folder never replaces the data.
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        XCTAssertFalse(OldName.isWaiting(new)); try OldName.adopt(into: new, settings: ["quelle": "/x"], defaults: d)
        XCTAssertEqual(d.string(forKey: "quelle"), "fotos"); XCTAssertEqual(try Data(contentsOf: new.appending(path: "fotos.sqlite")), Data("db".utf8))
        XCTAssertEqual(OldName.bundleID(for: "de.metzograf.lysbord.testbed"), "de.metzograf.lichtpult.testbed")
    }
}
