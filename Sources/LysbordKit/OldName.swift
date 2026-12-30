import Foundation

/// Up to version 1.14, the app was called Lichtpult. Takes over its data and settings one time.
public enum OldName {
    public static func folder(for support: URL) -> URL { support.deletingLastPathComponent().appending(path: "Lichtpult") }
    public static func bundleID(for id: String) -> String { id.replacingOccurrences(of: "lysbord", with: "lichtpult") }

    /// Is there old data and no new data yet?
    public static func isWaiting(_ support: URL) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: folder(for: support).path, isDirectory: &dir) && dir.boolValue && !FileManager.default.fileExists(atPath: support.path)
    }

    /// Settings first, the folder last. If something stops this in between, the next start does it again.
    /// The folder is only renamed. Nothing is copied or deleted.
    public static func adopt(into support: URL, settings: [String: Any], defaults: UserDefaults) throws {
        guard isWaiting(support) else { return }
        for (key, value) in settings where defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
        try FileManager.default.moveItem(at: folder(for: support), to: support)
    }
}
