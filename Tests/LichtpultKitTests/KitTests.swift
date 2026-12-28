import CoreGraphics
import XCTest
@testable import LichtpultKit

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
        func image(_ id: String, edge: Int, network: Bool) async -> LoadedImage { .init(image: nil, inCloud: true) }
        func moveToTrash(_ ids: [String]) async throws { XCTFail("Ein Scan darf nie löschen") }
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
    func testVectorRemoveKeepsOthersIntact() {
        var v = VectorIndex(); v.set("a", vec(1, 0)); v.set("b", vec(0, 1)); v.set("c", vec(1, 1))
        v.remove("a"); v.remove("fehlt"); XCTAssertNil(v.vector("a")); XCTAssertEqual(v.vector("b"), vec(0, 1)); XCTAssertEqual(v.vector("c"), vec(1, 1))
        v.remove("b"); v.remove("c"); XCTAssertEqual(v.count, 0); XCTAssertTrue(v.data.isEmpty)
    }
}
