import CoreGraphics
import CoreML
import CryptoKit
import Foundation

/// Optionales Modell für die Textsuche. Wird erst geladen, wenn man es in der App ausdrücklich bestätigt.
public final class SigLIP: @unchecked Sendable {
    public struct File: Sendable { public let name: String; public let bytes: Int64; let sha256: String }
    public static let repo = "palmier-io/siglip2-base-coreml"
    static let revision = "753b68cedb8061dde4ca3d5fb90dff1e382642a0"
    public static let files = [
        File(name: "ImageEncoder.mlpackage.zip", bytes: 91_700_398, sha256: "426115f240ead5faf69b073e08dd1b959d850ca5c592537cd81886992283b2fb"),
        File(name: "TextEncoder.mlpackage.zip", bytes: 258_593_083, sha256: "48f80e35ce40a9dcdc55bef986a104d3153e1cfa78229bb45c4724f3f3427368"),
        File(name: "tokenizer.zip", bytes: 5_460_173, sha256: "c37f2a8e8555d8561109564c4f60ee962b0072abddcfcfd599d321469d6d1ef5"),
    ]
    public static var totalBytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    struct Failure: LocalizedError { let errorDescription: String? }

    private let imageModel: MLModel
    private let folder: URL
    private let lock = NSLock()
    private var text: (MLModel, GemmaTokenizer)?

    public static func isInstalled(in folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: "fertig").path)
    }

    public init(folder: URL) throws {
        self.folder = folder
        imageModel = try MLModel(contentsOf: folder.appending(path: "ImageEncoder.mlmodelc"))
    }

    public func embed(image: CGImage) throws -> [Float] {
        let d = imageModel.modelDescription
        guard let (name, desc) = d.inputDescriptionsByName.first, let c = desc.imageConstraint else { throw Failure(errorDescription: "Bildmodell hat ein unerwartetes Format.") }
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
        guard let name = model.modelDescription.inputDescriptionsByName.keys.first else { throw Failure(errorDescription: "Textmodell hat ein unerwartetes Format.") }
        let a = try MLMultiArray(shape: [1, 64], dataType: .int32)
        for (i, t) in ids.enumerated() { a[i] = NSNumber(value: t) }
        return try Self.vector(model.prediction(from: MLDictionaryFeatureProvider(dictionary: [name: a])))
    }

    private static func vector(_ p: MLFeatureProvider) throws -> [Float] {
        guard let n = p.featureNames.first(where: { $0 == "embedding" }) ?? p.featureNames.first, let a = p.featureValue(for: n)?.multiArrayValue
        else { throw Failure(errorDescription: "Modell lieferte keinen Vektor.") }
        return VectorMath.normalized((0..<a.count).map { a[$0].floatValue })
    }

    static func find(_ name: String, in folder: URL) throws -> URL {
        let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        while let u = e?.nextObject() as? URL { if u.lastPathComponent == name { return u } }
        throw Failure(errorDescription: "\(name) fehlt im Modellordner.")
    }

    // MARK: Einrichten

    public static func install(into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default
        let tmp = folder.deletingLastPathComponent().appending(path: "download-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        var before: Int64 = 0
        for f in files {
            let base = before
            let zip = tmp.appending(path: f.name)
            let url = URL(string: "https://huggingface.co/\(repo)/resolve/\(revision)/\(f.name)")!
            try await Downloader(target: zip) { got in progress(Double(base + got) / Double(totalBytes)) }.run(url)
            guard try checksum(zip) == f.sha256 else { throw Failure(errorDescription: "\(f.name) hat eine falsche Prüfsumme. Es wurde nichts eingerichtet.") }
            try unzip(zip, to: tmp.appending(path: f.name + ".d"))
            before += f.bytes
        }
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for n in ["ImageEncoder", "TextEncoder"] {
            let compiled = try await MLModel.compileModel(at: find("\(n).mlpackage", in: tmp))
            try fm.moveItem(at: compiled, to: folder.appending(path: "\(n).mlmodelc"))
        }
        try fm.moveItem(at: find("tokenizer.json", in: tmp), to: folder.appending(path: "tokenizer.json"))
        try Data().write(to: folder.appending(path: "fertig"))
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
        guard p.terminationStatus == 0 else { throw Failure(errorDescription: "\(zip.lastPathComponent) ließ sich nicht entpacken.") }
    }

    private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        let target: URL; let tick: @Sendable (Int64) -> Void
        var c: CheckedContinuation<Void, Error>?; var moveError: Error?
        init(target: URL, tick: @escaping @Sendable (Int64) -> Void) { self.target = target; self.tick = tick }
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
                guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(errorDescription: "Hugging Face hat den Download abgelehnt.") }
                try FileManager.default.moveItem(at: l, to: target)
            } catch { moveError = error }
        }
        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten t: Int64, totalBytesExpectedToWrite: Int64) { tick(t) }
        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
            if let e = e ?? moveError { c?.resume(throwing: e) } else { c?.resume() }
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
        else { throw SigLIP.Failure(errorDescription: "tokenizer.json hat ein unerwartetes Format.") }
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
