import Foundation
import Security

/// A version such as 1.16.0
public struct Version: Comparable, Hashable, Sendable, CustomStringConvertible {
    private let parts: [Int]
    public init?(_ text: some StringProtocol) {
        let p = text.drop { $0 == "v" }.split(separator: ".", omittingEmptySubsequences: false).map { $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        guard (2...3).contains(p.count), !p.contains(nil) else { return nil }
        parts = p.compactMap { $0 } + (p.count == 2 ? [0] : [])
    }
    public var description: String { parts.map(String.init).joined(separator: ".") }
    public static func < (a: Self, b: Self) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

/// What changed in one version, as plain points
public struct Changes: Identifiable, Equatable, Sendable {
    public var version: Version, points: [String]
    public var id: Version { version }

    /// The points of a Markdown text. Headings and other lines are left out.
    static func points(_ text: some StringProtocol) -> [String] {
        var out: [String] = [], open = false
        for line in text.split(whereSeparator: \.isNewline) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("- ") || t.hasPrefix("* ") { out.append(String(t.dropFirst(2))); open = true }
            else if open, line.first?.isWhitespace == true, !t.isEmpty { out[out.count - 1] += " " + t }
            else { open = false }
        }
        return out
    }
    /// All versions in CHANGELOG.md, in the order of the file
    public static func all(_ changelog: String) -> [Changes] {
        ("\n" + changelog).components(separatedBy: "\n## ").dropFirst().compactMap { s in
            let title = s.prefix { !$0.isNewline }
            return Version(title.trimmingCharacters(in: .whitespaces)).map { Changes(version: $0, points: points(s.dropFirst(title.count))) }
        }
    }
}

/// A published version with its disk image
public struct Release: Equatable, Sendable {
    public var changes: Changes, image: URL, bytes: Int64, sha256: String?
    public var version: Version { changes.version }

    /// Reads the answer of GitHub. Drafts, test versions and versions without a disk image do not count.
    public static func list(_ json: Data) throws -> [Release] {
        struct Entry: Decodable {
            struct Asset: Decodable { var name: String, size: Int64, browser_download_url: URL, digest: String? }
            var tag_name: String, draft: Bool, prerelease: Bool, body: String?, assets: [Asset]
        }
        return try JSONDecoder().decode([Entry].self, from: json).compactMap { e in
            guard !e.draft, !e.prerelease, let v = Version(e.tag_name), let a = e.assets.first(where: { $0.name == "Lysbord-\(v).dmg" }) else { return nil }
            return Release(changes: .init(version: v, points: Changes.points(e.body ?? "")), image: a.browser_download_url, bytes: a.size,
                           sha256: a.digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil })
        }.sorted { $0.version > $1.version }
    }
}

/// Looks for new versions on GitHub and replaces the app. Only an app with the same signature can take its place.
public enum Update {
    public static let page = URL(string: "https://github.com/Metzograf/lysbord/releases/latest")!
    static var feed: URL {
        #if TESTBED
        if let u = ProcessInfo.processInfo.environment["LYSBORD_FEED"].flatMap(URL.init) { return u }
        #endif
        return URL(string: "https://api.github.com/repos/Metzograf/lysbord/releases?per_page=20")!
    }
    private static func failure(_ t: String) -> Error { SigLIP.Failure(errorDescription: t) }
    private static var untrusted: Error { failure(L("The update is damaged or does not come from the developer. Nothing was changed.")) }

    /// All versions newer than this one, the newest first
    public static func newer(than current: Version) async throws -> [Release] {
        var r = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("Lysbord", forHTTPHeaderField: "User-Agent")
        let s = URLSession(configuration: .ephemeral); defer { s.finishTasksAndInvalidate() }
        let (data, answer) = try await s.data(for: r)
        guard (answer as? HTTPURLResponse)?.statusCode == 200, let all = try? Release.list(data) else { throw failure(L("GitHub did not answer as expected. Try again later.")) }
        return all.filter { $0.version > current }
    }

    // MARK: Install

    /// Can this app replace itself? Not without a developer signature, from the disk image or in a folder that belongs to somebody else.
    public static func canReplace(_ app: URL) -> Bool {
        let fm = FileManager.default
        return app.pathExtension == "app" && !app.path.contains("/AppTranslocation/") && team(app) != nil
            && fm.isWritableFile(atPath: app.path) && fm.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// Loads the disk image, checks it and puts the new app in the place of the old one. The old app stays until the last step.
    public static func install(_ r: Release, over app: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default
        guard let team = team(app), let id = Bundle(url: app)?.bundleIdentifier else { throw untrusted }
        let tmp = fm.temporaryDirectory.appending(path: "lysbord-update-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? fm.removeItem(at: tmp) }

        let dmg = tmp.appending(path: "Lysbord.dmg")
        try await Downloader(target: dmg, limit: r.bytes, refused: L("GitHub did not answer as expected. Try again later."), tooLarge: untrusted.localizedDescription) { progress(min(1, Double($0) / Double(max(1, r.bytes)))) }.run(r.image)
        if let sum = r.sha256, try SigLIP.checksum(dmg) != sum { throw untrusted }
        let ours = "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        #if !TESTBED
        guard isSigned(dmg, ours + " and notarized") else { throw untrusted }   // before macOS opens the image
        #endif

        let mount = tmp.appending(path: "image")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        guard run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-noautoopen", "-readonly", "-mountpoint", mount.path]) else { throw untrusted }
        defer { if !run("/usr/bin/hdiutil", ["detach", mount.path]) { run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) } }

        // The copy is on the same disk as the app, so the exchange is one step. What gets checked is the copy.
        let near = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: near) }
        let new = near.appending(path: app.lastPathComponent)
        do { try fm.copyItem(at: mount.appending(path: "Lysbord.app"), to: new) } catch CocoaError.fileReadNoSuchFile { throw untrusted }
        try check(new, is: r.version, signed: ours + " and identifier \"\(id)\"")
        try Task.checkCancellation()
        _ = try fm.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly)
    }

    static func check(_ app: URL, is version: Version, signed rule: String) throws {
        guard try app.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]).isSymbolicLink != true, isSigned(app, rule),
              let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")), (info["CFBundleShortVersionString"] as? String).flatMap({ Version($0) }) == version else { throw untrusted }
        if let need = info["LSMinimumSystemVersion"] as? String, let n = Version(need) {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            guard let mine = Version("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"), mine >= n else { throw failure(L("This version needs macOS \(need) or later.")) }
        }
    }

    /// Opens the app again as soon as this process has ended.
    public static func openAfterQuit(_ app: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        var extra: [String] = []
        #if TESTBED
        for (k, v) in ProcessInfo.processInfo.environment where k.hasPrefix("LYSBORD_") { extra += ["--env", "\(k)=\(v)"] }   // The test version must never open the real data.
        #endif
        p.arguments = ["-c", "pid=$1; app=$2; shift 2; n=0; while kill -0 \"$pid\" 2>/dev/null && [ $n -lt 300 ]; do sleep 0.2; n=$((n+1)); done; exec /usr/bin/open \"$app\" \"$@\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", app.path] + extra
        try p.run()
    }

    // MARK: Signature

    private static func code(_ u: URL) -> SecStaticCode? {
        var c: SecStaticCode?
        return SecStaticCodeCreateWithPath(u as CFURL, [], &c) == errSecSuccess ? c : nil
    }
    static func team(_ app: URL) -> String? {
        var info: CFDictionary?
        guard let c = code(app), SecCodeCopySigningInformation(c, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let t = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String, !t.isEmpty, t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return t
    }
    static func isSigned(_ u: URL, _ rule: String) -> Bool {
        var r: SecRequirement?
        guard let c = code(u), SecRequirementCreateWithString(rule as CFString, [], &r) == errSecSuccess, let r else { return false }
        return SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), r) == errSecSuccess
    }
    @discardableResult private static func run(_ tool: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
