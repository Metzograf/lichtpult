import AppKit
import AVFoundation
import ImageIO
import Photos

public struct LoadedImage: @unchecked Sendable {
    public var image: CGImage?
    /// Das Original liegt nur in iCloud, gezeigt wird höchstens eine Vorschau.
    public var inCloud: Bool
    public init(image: CGImage?, inCloud: Bool) { self.image = image; self.inCloud = inCloud }
}

public protocol PhotoSource: Sendable {
    /// Zweite Zeile im Lösch-Dialog: Was passiert mit den Bildern?
    var isPhotosLibrary: Bool { get }
    func list() async throws -> [Item]
    func bytes(of id: String) -> Int64
    func image(_ id: String, edge: Int, network: Bool) async -> LoadedImage
    /// Der einzige Weg, auf dem Lichtpult Bilder entfernt. Wird nur vom Bestätigungsdialog aufgerufen.
    func moveToTrash(_ ids: [String]) async throws
    /// Bilder, die unter derselben Kennung inzwischen ein anderer Inhalt sind als beim Scan
    func replaced(among items: [Item]) -> [String]
    /// Aktueller Stand, nicht der vom letzten Scan
    func favorites(among ids: [String]) -> Set<String>
}

public struct TrashError: LocalizedError { public let errorDescription: String? }

// MARK: Fotos-Mediathek

public final class PhotosLibrary: PhotoSource, @unchecked Sendable {
    public let isPhotosLibrary = true
    private let lock = NSLock()
    private var assets: [String: PHAsset] = [:]
    public init() {}

    public static func authorize() async -> PHAuthorizationStatus { await PHPhotoLibrary.requestAuthorization(for: .readWrite) }

    private func asset(_ id: String) -> PHAsset? {
        lock.lock(); defer { lock.unlock() }
        if let a = assets[id] { return a }
        let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
        assets[id] = a
        return a
    }

    public func list() async throws -> [Item] {
        let o = PHFetchOptions()
        o.includeAllBurstAssets = true
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let r = PHAsset.fetchAssets(with: o)
        var out: [Item] = []; out.reserveCapacity(r.count)
        var map: [String: PHAsset] = [:]
        r.enumerateObjects { a, _, _ in
            guard a.mediaType == .image || a.mediaType == .video else { return }
            map[a.localIdentifier] = a
            out.append(Item(id: a.localIdentifier, name: "", created: a.creationDate, modified: a.modificationDate,
                            width: a.pixelWidth, height: a.pixelHeight, kind: a.mediaType == .video ? .video : .photo,
                            duration: a.duration, favorite: a.isFavorite,
                            screenshot: a.mediaSubtypes.contains(.photoScreenshot), burst: a.burstIdentifier))
        }
        lock.withLock { assets = map }
        return out
    }

    public func bytes(of id: String) -> Int64 {
        guard let a = asset(id) else { return 0 }
        // Größe des Originals samt Live-Video; steht in der Mediathek auch dann, wenn es nur in iCloud liegt.
        return PHAssetResource.assetResources(for: a).reduce(0) { sum, r in
            let key = "fileSize"
            guard r.responds(to: NSSelectorFromString(key)) else { return sum }
            return sum + ((r.value(forKey: key) as? NSNumber)?.int64Value ?? 0)
        }
    }

    public func image(_ id: String, edge: Int, network: Bool) async -> LoadedImage {
        guard let a = asset(id) else { return LoadedImage(image: nil, inCloud: false) }
        let first = await request(a, edge, network, .highQualityFormat)
        if first.image != nil || network { return first }
        // Ohne Netz notfalls die kleine Vorschau, die Fotos immer lokal vorhält.
        var small = await request(a, edge, false, .fastFormat)
        small.inCloud = true
        return small
    }

    private func request(_ a: PHAsset, _ edge: Int, _ network: Bool, _ mode: PHImageRequestOptionsDeliveryMode) async -> LoadedImage {
        await withCheckedContinuation { c in
            let o = PHImageRequestOptions()
            o.deliveryMode = mode; o.resizeMode = .fast; o.isNetworkAccessAllowed = network
            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: edge, height: edge), contentMode: .aspectFit, options: o) { img, info in
                c.resume(returning: LoadedImage(image: img?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                                                inCloud: (info?[PHImageResultIsInCloudKey] as? Bool) ?? false))
            }
        }
    }

    private func fetch(_ ids: [String]) -> PHFetchResult<PHAsset> {
        let o = PHFetchOptions(); o.includeAllBurstAssets = true
        return PHAsset.fetchAssets(withLocalIdentifiers: ids, options: o)
    }
    public func favorites(among ids: [String]) -> Set<String> {
        var out = Set<String>()
        fetch(ids).enumerateObjects { a, _, _ in if a.isFavorite { out.insert(a.localIdentifier) } }
        return out
    }

    /// Die Kennung gehört in der Mediathek fest zu einem Bild.
    public func replaced(among items: [Item]) -> [String] { [] }

    public func moveToTrash(_ ids: [String]) async throws {
        let found = fetch(ids)
        guard found.count == ids.count else {
            throw TrashError(errorDescription: "\(ids.count - found.count) Bilder sind nicht mehr in der Mediathek. Es wurde nichts gelöscht. Prüfe die Mediathek neu und versuch es noch einmal.")
        }
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(found) }
        lock.withLock { for id in ids { assets[id] = nil } }
    }
}

// MARK: Ordner

public final class FolderLibrary: PhotoSource, @unchecked Sendable {
    public let isPhotosLibrary = false
    public let root: URL
    public init(root: URL) { self.root = root }

    public func list() async throws -> [Item] { scan() }

    private func scan() -> [Item] {
        let keys: Set<URLResourceKey> = [.contentTypeKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey, .isRegularFileKey]
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var out: [Item] = []
        for case let u as URL in e {
            guard let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true, let t = v.contentType else { continue }
            let isVideo = t.conforms(to: .movie)
            guard isVideo || t.conforms(to: .image) else { continue }
            var w = 0, h = 0, date = v.creationDate
            if !isVideo, let s = CGImageSourceCreateWithURL(u as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] {
                w = p[kCGImagePropertyPixelWidth] as? Int ?? 0; h = p[kCGImagePropertyPixelHeight] as? Int ?? 0
                if let x = p[kCGImagePropertyExifDictionary] as? [CFString: Any], let d = x[kCGImagePropertyExifDateTimeOriginal] as? String { date = Self.exif.date(from: d) ?? date }
            }
            let n = u.lastPathComponent
            out.append(Item(id: u.path, name: n, created: date, modified: v.contentModificationDate, width: w, height: h,
                            bytes: Int64(v.fileSize ?? 0), kind: isVideo ? .video : .photo,
                            screenshot: n.hasPrefix("Bildschirmfoto") || n.hasPrefix("Screenshot")))
        }
        return out.sorted { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }
    }
    public static let exif: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy:MM:dd HH:mm:ss"; return f
    }()

    public func bytes(of id: String) -> Int64 {
        Int64((try? URL(fileURLWithPath: id).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    public func image(_ id: String, edge: Int, network: Bool) async -> LoadedImage {
        let u = URL(fileURLWithPath: id)
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: edge]
        if let s = CGImageSourceCreateWithURL(u as CFURL, nil), CGImageSourceGetCount(s) > 0 {
            return LoadedImage(image: CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary), inCloud: false)
        }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: u))
        g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: edge, height: edge)
        return LoadedImage(image: try? await g.image(at: .zero).image, inCloud: false)
    }

    public func replaced(among items: [Item]) -> [String] {
        items.filter { i in
            var u = URL(fileURLWithPath: i.id); u.removeAllCachedResourceValues()
            return (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { d in abs(d.timeIntervalSince(i.modified ?? .distantPast)) > 0.001 } ?? true
        }.map(\.id)
    }

    public func moveToTrash(_ ids: [String]) async throws {
        _ = try await NSWorkspace.shared.recycle(ids.map { URL(fileURLWithPath: $0) })
    }
    public func favorites(among ids: [String]) -> Set<String> { [] }
}
