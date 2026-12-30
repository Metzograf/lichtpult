import Foundation

/// An email that the user sees, changes and sends in their own mail app. Lichtpult itself sends nothing.
public struct Mail: Equatable, Sendable {
    public static let address = "lichtpult@metzograf.de"
    public var subject: String, body: String
    public init(subject: String, body: String) { self.subject = subject; self.body = body }

    public var url: URL? {
        // Stricter than URLComponents, because some mail apps read "+" as a space. Lines end with CRLF (RFC 6068).
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        func safe(_ s: String) -> String { s.replacing("\r\n", with: "\n").replacing("\n", with: "\r\n").addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
        return URL(string: "mailto:\(Self.address)?subject=\(safe(subject))&body=\(safe(body))")
    }
}

/// A short extract from the crash report that macOS writes. It takes only known fields,
/// so that no path, folder or file name from the full report gets into the email.
public struct CrashReport: Equatable, Sendable {
    public static let folder = URL.libraryDirectory.appending(path: "Logs/DiagnosticReports")
    public let date: Date, version: String, text: String

    /// The newest crash of this app after `date`.
    public static func latest(in folder: URL = folder, bundleID: String, after date: Date) -> CrashReport? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
        return files.filter { $0.pathExtension == "ips" }
            .compactMap { u -> (URL, Date)? in
                guard let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]), let d = v.contentModificationDate, d > date, v.fileSize ?? 0 < 20_000_000 else { return nil }
                return (u, d)
            }
            .sorted { $0.1 > $1.1 }.lazy
            .compactMap { u, d in (try? Data(contentsOf: u)).flatMap { CrashReport($0, bundleID: bundleID, date: d) } }.first
    }

    /// The first line of the file is a short header, the rest is the report. Both are JSON.
    init?(_ data: Data, bundleID: String, date: Date) {
        guard let cut = data.firstIndex(of: UInt8(ascii: "\n")),
              let head = try? JSONSerialization.jsonObject(with: data[..<cut]) as? [String: Any],
              head["bundleID"] as? String == bundleID, head["bug_type"] as? String == "309",
              let body = try? JSONSerialization.jsonObject(with: data[data.index(after: cut)...]) as? [String: Any] else { return nil }
        self.date = date
        version = Self.word(head["app_version"])
        var lines = ["Lichtpult \(version) (\(Self.word(head["build_version"]))), \(Self.word(head["os_version"])), \(Self.word(body["modelCode"]))"]
        let e = body["exception"] as? [String: Any]
        lines.append("\(Self.word(e?["type"])) \(Self.word(e?["signal"])), \(date.formatted(.iso8601))")

        let images = body["usedImages"] as? [[String: Any]] ?? [], threads = body["threads"] as? [[String: Any]] ?? []
        var frames = body["lastExceptionBacktrace"] as? [[String: Any]] ?? []
        if frames.isEmpty, let i = body["faultingThread"] as? Int, threads.indices.contains(i) { frames = threads[i]["frames"] as? [[String: Any]] ?? [] }
        func image(_ f: [String: Any]) -> [String: Any]? { (f["imageIndex"] as? Int).flatMap { images.indices.contains($0) ? images[$0] : nil } }
        if let own = images.first(where: { $0["name"] as? String == "Lichtpult" }) { lines.append("Build \(Self.word(own["uuid"]))") }
        lines.append("")
        // The top of the stack, and below it only the app's own steps.
        var shown = 0
        for (n, f) in frames.enumerated() where shown < 16 {
            let name = image(f)?["name"] as? String ?? "?"
            guard n < 8 || name == "Lichtpult" else { continue }
            shown += 1
            lines.append("\(n) \(Self.word(name)) \(f["imageOffset"] as? Int ?? 0) \(Self.word(f["symbol"], 110))")
        }
        text = lines.joined(separator: "\n")
    }

    /// One short piece of text without line breaks. Anything that looks like a path is left out.
    private static func word(_ v: Any?, _ limit: Int = 60) -> String {
        guard let s = v as? String, !s.isEmpty else { return "?" }
        let t = s.replacing(#/[\r\n\t]+/#, with: " ")
        return t.contains("/Users/") || t.contains("/Volumes/") ? "?" : String(t.prefix(limit))
    }
}

public enum ThisMac {
    /// Such as "Mac16,7"
    public static var model: String {
        var n = 0; sysctlbyname("hw.model", nil, &n, nil, 0)
        guard n > 1 else { return "?" }
        var b = [UInt8](repeating: 0, count: n); sysctlbyname("hw.model", &b, &n, nil, 0)
        return String(decoding: b.prefix { $0 != 0 }, as: UTF8.self)
    }
}
