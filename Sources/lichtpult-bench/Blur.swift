import Foundation
import LichtpultKit

/// Measures everything that is stored about blur, plus the similarity to descriptions. One line per photo, with tabs.
func blurTable(_ folder: URL, _ modelFolder: URL) async throws {
    let model = try SigLIP(.base, folder: modelFolder), lib = FolderLibrary(root: folder)
    let texts = ["a blurry photo", "a blurry photo with motion blur", "an out of focus photo", "a sharp photo", "a sharp, detailed photo in focus", "a photo"]
    let t = try texts.map { try model.embed(text: $0) }
    print((["name", "blur", "motion", "aes", "smudge", "utility", "std", "p99"] + texts).joined(separator: "\t"))
    for i in try await lib.list() {
        guard let c = await lib.image(i.id, edge: Quality.workingEdge, network: false).image, let m = await VisionAnalyzer.analyze(c, isVideo: false)?.metrics else { continue }
        let e = try model.embed(image: c)
        let s = t.map { x in zip(x, e).reduce(Float(0)) { $0 + $1.0 * $1.1 } }
        print(([i.name] + [m.blur, m.motion, m.aesthetic, m.smudge, m.utility ? 1 : 0, m.std, m.p99].map { String(format: "%.3f", $0) } + s.map { String(format: "%.4f", $0) }).joined(separator: "\t"))
    }
}

/// Only totals from a COPY of the database: how many photos would the rule find, and how often would it find kept ones?
func blurTotals(_ copy: URL, _ modelFolder: URL) throws {
    guard !copy.path.hasPrefix(URL.applicationSupportDirectory.path) else { print("Pass a copy of the database."); exit(2) }
    let model = try SigLIP(.base, folder: modelFolder), s = try Store(url: copy), v = try s.vectors(model.model.kind), marks = try s.marks()
    let t = try ["a blurry photo", "a blurry photo with motion blur", "an out of focus photo", "a photo"].map { try model.embed(text: $0) }
    func dot(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).reduce(Float(0)) { $0 + $1.0 * $1.1 } }
    let j = Judge()
    print("old\tnew\tmotion\tstate\tkept\tfavorite\tfinding\taes\tsmudge\tstd")
    for i in try s.items() where i.kind == .photo && i.state == .analyzed {
        guard let m = i.metrics, m.analyzedPixels >= 300, let e = v.vector(i.id) else { continue }
        let d = t.map { dot($0, e) }
        print([String(format: "%.3f", Judge.blurScore(m)), String(format: "%.4f", max(d[0], d[1], d[2]) - d[3]), String(format: "%.3f", m.motion), "x", marks[i.id] == "keep" ? "1" : "0", i.favorite ? "1" : "0", j.finding(for: i)?.rawValue ?? "-", String(format: "%.2f", m.aesthetic), String(format: "%.2f", m.smudge), String(format: "%.3f", m.std)].joined(separator: "\t"))
    }
}
