import CryptoKit
import Foundation

/// What can be said about files without opening them. Never follows a link at the end of a path.
enum FileFacts {
    enum Presence { case file, other, missing, unknown }

    static func presence(_ path: String) -> Presence {
        var s = stat()
        guard lstat(path, &s) == 0 else { return errno == ENOENT || errno == ENOTDIR ? .missing : .unknown }
        return s.st_mode & S_IFMT == S_IFREG ? .file : .other
    }

    /// Is the content only in the cloud? Then merely opening it would download it.
    static func isDataless(_ path: String) -> Bool {
        #if canImport(Darwin)
        var s = stat()
        return lstat(path, &s) == 0 && s.st_flags & 0x4000_0000 != 0   // SF_DATALESS
        #else
        return false
        #endif
    }

    /// A file can claim any size. One petabyte is enough, otherwise every sum would overflow.
    static func size(_ bytes: Int?) -> Int64 { min(1 << 50, max(0, Int64(bytes ?? 0))) }

    /// Is the file really in this folder, even if a folder on the way became a link?
    static func isInside(_ path: String, _ root: URL) -> Bool {
        let r = root.resolvingSymlinksInPath().path, p = URL(fileURLWithPath: path).deletingLastPathComponent().resolvingSymlinksInPath().path
        return r == "/" || p == r || p.hasPrefix(r + "/")
    }
}

/// Each folder has its own database. The name comes from the path.
public enum FolderDatabase {
    public static func name(_ folder: URL) -> String {
        "ordner-" + SHA256.hash(data: Data(folder.path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
    /// Up to version 1.13. Even short folder names could get the same name here.
    static func oldName(_ folder: URL) -> String {
        "ordner-" + String(folder.path.utf8.reduce(UInt64(5381)) { $0 &* 33 ^ UInt64($1) }, radix: 36)
    }

    /// Takes over the database from earlier versions, but only if it contains nothing but photos of this folder.
    public static func adoptOld(_ folder: URL, in support: URL) {
        let fm = FileManager.default
        let old = support.appending(path: oldName(folder) + ".sqlite"), new = support.appending(path: name(folder) + ".sqlite")
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        func isOwn() -> Bool {   // The database is closed again on return.
            guard let items = try? Store(url: old).items() else { return false }
            return items.allSatisfy { $0.id.hasPrefix(folder.path + "/") || FileFacts.isInside($0.id, folder) }
        }
        guard isOwn(), (try? fm.moveItem(at: old, to: new)) != nil else { return }
        for end in ["-wal", "-shm"] { try? fm.moveItem(atPath: old.path + end, toPath: new.path + end) }
    }
}
