import CryptoKit
import Foundation

/// Was sich über Dateien sagen lässt, ohne sie zu öffnen. Folgt am Ende eines Pfads nie einer Verknüpfung.
enum FileFacts {
    enum Presence { case file, other, missing, unknown }

    static func presence(_ path: String) -> Presence {
        var s = stat()
        guard lstat(path, &s) == 0 else { return errno == ENOENT || errno == ENOTDIR ? .missing : .unknown }
        return s.st_mode & S_IFMT == S_IFREG ? .file : .other
    }

    /// Liegt der Inhalt nur in der Cloud? Dann würde schon das Öffnen ihn herunterladen.
    static func isDataless(_ path: String) -> Bool {
        #if canImport(Darwin)
        var s = stat()
        return lstat(path, &s) == 0 && s.st_flags & 0x4000_0000 != 0   // SF_DATALESS
        #else
        return false
        #endif
    }

    /// Eine Datei kann eine beliebige Größe behaupten. Ein Petabyte genügt, sonst liefe jede Summe über.
    static func size(_ bytes: Int?) -> Int64 { min(1 << 50, max(0, Int64(bytes ?? 0))) }

    /// Liegt die Datei wirklich in diesem Ordner, auch wenn unterwegs ein Ordner zur Verknüpfung wurde?
    static func isInside(_ path: String, _ root: URL) -> Bool {
        let r = root.resolvingSymlinksInPath().path, p = URL(fileURLWithPath: path).deletingLastPathComponent().resolvingSymlinksInPath().path
        return r == "/" || p == r || p.hasPrefix(r + "/")
    }
}

/// Jeder Ordner hat eine eigene Datenbank. Ihr Name ergibt sich aus dem Pfad.
public enum FolderDatabase {
    public static func name(_ folder: URL) -> String {
        "ordner-" + SHA256.hash(data: Data(folder.path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
    /// Bis Version 1.13. Schon kurze Ordnernamen konnten hier denselben Namen ergeben.
    static func oldName(_ folder: URL) -> String {
        "ordner-" + String(folder.path.utf8.reduce(UInt64(5381)) { $0 &* 33 ^ UInt64($1) }, radix: 36)
    }

    /// Übernimmt die Datenbank aus früheren Versionen, aber nur, wenn darin ausschließlich Bilder dieses Ordners stehen.
    public static func adoptOld(_ folder: URL, in support: URL) {
        let fm = FileManager.default
        let old = support.appending(path: oldName(folder) + ".sqlite"), new = support.appending(path: name(folder) + ".sqlite")
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        func isOwn() -> Bool {   // Beim Verlassen ist die Datenbank wieder geschlossen.
            guard let items = try? Store(url: old).items() else { return false }
            return items.allSatisfy { $0.id.hasPrefix(folder.path + "/") || FileFacts.isInside($0.id, folder) }
        }
        guard isOwn(), (try? fm.moveItem(at: old, to: new)) != nil else { return }
        for end in ["-wal", "-shm"] { try? fm.moveItem(atPath: old.path + end, toPath: new.path + end) }
    }
}
