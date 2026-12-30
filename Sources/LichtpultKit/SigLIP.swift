import CoreGraphics
import CoreML
import CryptoKit
import Foundation

/// Optionales Modell für die Textsuche. Wird erst geladen, wenn man es in der App ausdrücklich bestätigt.
public final class SigLIP: @unchecked Sendable {
    struct Failure: LocalizedError { let errorDescription: String? }

    public let model: EmbeddingModel
    private let imageModel: MLModel
    private let folder: URL
    private let lock = NSLock()
    private var text: (MLModel, GemmaTokenizer)?

    public static func isInstalled(in folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: "fertig").path)
    }

    public init(_ model: EmbeddingModel, folder: URL) throws {
        self.model = model
        self.folder = folder
        imageModel = try MLModel(contentsOf: folder.appending(path: "ImageEncoder.mlmodelc"))
    }

    public func embed(image: CGImage) throws -> [Float] {
        let d = imageModel.modelDescription
        guard let (name, desc) = d.inputDescriptionsByName.first, let c = desc.imageConstraint else { throw Failure(errorDescription: L("The image model has an unexpected format.")) }
        // Modellkarte: auf 256×256 stauchen, nicht beschneiden.
        let v = try MLFeatureValue(cgImage: image, constraint: c, options: [.cropAndScale: NSNumber(value: 2)]) // scaleFill
        return try Self.vector(imageModel.prediction(from: MLDictionaryFeatureProvider(dictionary: [name: v])))
    }

    public func embed(text query: String) throws -> [Float] {
        lock.lock(); defer { lock.unlock() }
        if text == nil {
            text = (try MLModel(contentsOf: folder.appending(path: "TextEncoder.mlmodelc")),
                    try GemmaTokenizer(json: Self.find("tokenizer.json", in: folder)))
        }
        let (model, tok) = text!
        let ids = tok.siglipInput(query)
        guard let name = model.modelDescription.inputDescriptionsByName.keys.first else { throw Failure(errorDescription: L("The text model has an unexpected format.")) }
        let a = try MLMultiArray(shape: [1, 64], dataType: .int32)
        for (i, t) in ids.enumerated() { a[i] = NSNumber(value: t) }
        return try Self.vector(model.prediction(from: MLDictionaryFeatureProvider(dictionary: [name: a])))
    }

    private static func vector(_ p: MLFeatureProvider) throws -> [Float] {
        guard let n = p.featureNames.first(where: { $0 == "embedding" }) ?? p.featureNames.first, let a = p.featureValue(for: n)?.multiArrayValue
        else { throw Failure(errorDescription: L("The model returned no vector.")) }
        return VectorMath.normalized((0..<a.count).map { a[$0].floatValue })
    }

    static func find(_ name: String, in folder: URL) throws -> URL {
        let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        while let u = e?.nextObject() as? URL { if u.lastPathComponent == name { return u } }
        throw Failure(errorDescription: L("\(name) is missing from the model folder."))
    }

    // MARK: Einrichten

    /// Lädt, prüft und übersetzt das Modell in einen Ordner neben dem Ziel und gibt ihn zurück.
    /// Ein schon eingerichtetes Modell bleibt dabei unberührt, bis `activate` tauscht.
    public static func prepare(_ model: EmbeddingModel, beside folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let fm = FileManager.default, parent = folder.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        // Download, entpackte Dateien und übersetztes Modell liegen kurz nebeneinander.
        if let free = try parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free < model.bytes * 3 {
            throw Failure(errorDescription: L("There is not enough space on this Mac. Setup needs \((model.bytes * 3).formatted(.byteCount(style: .file))) free."))
        }
        let tmp = parent.appending(path: "download-\(UUID().uuidString)"), ready = parent.appending(path: "bereit-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        var before: Int64 = 0
        for f in model.files {
            let base = before, target = tmp.appending(path: f.path)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await Downloader(target: target, limit: f.bytes) { got in progress(Double(base + got) / Double(model.bytes)) }.run(f.url)
            guard try checksum(target) == f.sha256 else { throw Failure(errorDescription: L("\(f.path) has a wrong checksum. Nothing was installed.")) }
            if f.path.hasSuffix(".zip") { try unzip(target, to: tmp.appending(path: f.path + ".d")) }
            before += f.bytes
        }
        do {
            try fm.createDirectory(at: ready, withIntermediateDirectories: true)
            for (package, name) in [(model.imagePackage, "ImageEncoder"), (model.textPackage, "TextEncoder")] {
                try Task.checkCancellation()
                let compiled = try await MLModel.compileModel(at: find(package, in: tmp))
                try fm.moveItem(at: compiled, to: ready.appending(path: "\(name).mlmodelc"))
            }
            try fm.moveItem(at: find("tokenizer.json", in: tmp), to: ready.appending(path: "tokenizer.json"))
            try SigLIP(model, folder: ready).selfTest()
            try Task.checkCancellation()
            try Data().write(to: ready.appending(path: "fertig"))
        } catch { try? fm.removeItem(at: ready); throw error }
        return ready
    }

    /// Setzt ein vorbereitetes Modell an seinen Platz.
    public static func activate(_ ready: URL, at folder: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: folder.path) { _ = try fm.replaceItemAt(folder, withItemAt: ready) } else { try fm.moveItem(at: ready, to: folder) }
    }

    /// Erst wenn das Modell Farbflächen den richtigen Wörtern zuordnet, gilt es als brauchbar.
    public func selfTest() throws {
        let colors: [(String, CGColor)] = [("rot", .init(srgbRed: 0.9, green: 0.05, blue: 0.05, alpha: 1)), ("grün", .init(srgbRed: 0.05, green: 0.7, blue: 0.1, alpha: 1)), ("blau", .init(srgbRed: 0.05, green: 0.15, blue: 0.9, alpha: 1))]
        let words = try colors.map { try embed(text: "die Farbe \($0.0)") }
        for (n, c) in colors.enumerated() {
            let g = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            g.setFillColor(c.1); g.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
            let v = try embed(image: g.makeImage()!)
            guard v.count == model.dimensions, words[n].count == v.count else { throw Failure(errorDescription: L("The model returns vectors of an unexpected length.")) }
            let scores = words.map { w in zip(w, v).reduce(Float(0)) { $0 + $1.0 * $1.1 } }
            guard scores[n] == scores.max() else { throw Failure(errorDescription: L("The model did not pass its self-test and was not installed.")) }
        }
    }

    static func checksum(_ u: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: u); defer { try? h.close() }
        var s = SHA256()
        while let d = try h.read(upToCount: 4 << 20), !d.isEmpty { s.update(data: d) }
        return s.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func unzip(_ zip: URL, to dir: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, dir.path]
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Failure(errorDescription: L("Could not unpack \(zip.lastPathComponent).")) }
    }

    private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        let target: URL, limit: Int64; let tick: @Sendable (Int64) -> Void
        var c: CheckedContinuation<Void, Error>?; var moveError: Error?
        init(target: URL, limit: Int64, tick: @escaping @Sendable (Int64) -> Void) { self.target = target; self.limit = limit; self.tick = tick }
        func run(_ u: URL) async throws {
            let s = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
            defer { s.finishTasksAndInvalidate() }
            let task = s.downloadTask(with: u)
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { c = $0; task.resume() }
            } onCancel: { task.cancel() }
        }
        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo l: URL) {
            do {
                guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(errorDescription: L("Hugging Face refused the download.")) }
                try FileManager.default.moveItem(at: l, to: target)
            } catch { moveError = error }
        }
        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten t: Int64, totalBytesExpectedToWrite: Int64) {
            // Mehr als angekündigt kann nicht die richtige Datei sein. Nicht erst die Platte füllen.
            guard t <= limit else { moveError = Failure(errorDescription: L("\(target.lastPathComponent) has a wrong checksum. Nothing was installed.")); downloadTask.cancel(); return }
            tick(t)
        }
        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
            if let e = moveError ?? e { c?.resume(throwing: e) } else { c?.resume() }
            c = nil
        }
    }
}

/// Gemma-Tokenizer (BPE mit Byte-Rückfall), nur so viel davon, wie SigLIP 2 braucht.
struct GemmaTokenizer {
    private var vocab: [String: Int32] = [:]
    private var ranks: [String: Int] = [:]

    init(json: URL) throws {
        guard let root = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any],
              let model = root["model"] as? [String: Any], let v = model["vocab"] as? [String: Int], let m = model["merges"] as? [Any]
        else { throw SigLIP.Failure(errorDescription: L("tokenizer.json has an unexpected format.")) }
        self.init(vocab: v, merges: m.compactMap { ($0 as? [String]) ?? ($0 as? String).map { $0.split(separator: " ", maxSplits: 1).map(String.init) } })
    }

    init(vocab v: [String: Int], merges: [[String]]) {
        vocab = v.mapValues(Int32.init)
        for (i, p) in merges.enumerated() where p.count == 2 { ranks[p[0] + "\u{0}" + p[1]] = i }
    }

    func encode(_ s: String) -> [Int32] {
        var parts = s.replacingOccurrences(of: " ", with: "▁").map(String.init)
        while parts.count > 1 {
            var best = Int.max, at = -1
            for i in 0..<parts.count - 1 { if let r = ranks[parts[i] + "\u{0}" + parts[i + 1]], r < best { best = r; at = i } }
            if at < 0 { break }
            parts[at] += parts[at + 1]; parts.remove(at: at + 1)
        }
        return parts.flatMap { p -> [Int32] in
            if let id = vocab[p] { return [id] }
            return p.utf8.map { vocab[String(format: "<0x%02X>", $0)] ?? 3 }
        }
    }

    /// Kleinschreibung, Endmarke 1, mit 0 auf 64 aufgefüllt: so wurde SigLIP 2 trainiert.
    func siglipInput(_ s: String) -> [Int32] {
        let ids = Array(encode(s.lowercased()).prefix(63)) + [1]
        return ids + [Int32](repeating: 0, count: 64 - ids.count)
    }
}
