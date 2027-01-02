import AppKit
import AVFoundation
import ImageIO
import Photos

public struct LoadedImage: @unchecked Sendable {
    public var image: CGImage?
    /// The original is only in iCloud, the app shows a preview at most.
    public var inCloud: Bool
    public init(image: CGImage?, inCloud: Bool) { self.image = image; self.inCloud = inCloud }
    /// Is the local version too small to see details? 1400 pixels are enough, the original is not necessary.
    public func isTooSmall(for i: Item) -> Bool {
        let have = image.map { max($0.width, $0.height) } ?? 0, full = max(i.width, i.height)
        return have < 1400 && (full == 0 || Double(have) < Double(full) * 0.9)
    }
}

public struct LoadedVideo: @unchecked Sendable {
    public var item: AVPlayerItem?
    /// Nothing to play on this Mac, but the cloud has it.
    public var inCloud: Bool
    public init(item: AVPlayerItem?, inCloud: Bool) { self.item = item; self.inCloud = inCloud }
}

public protocol PhotoSource: Sendable {
    /// Second line in the delete dialog: what happens to the photos?
    var isPhotosLibrary: Bool { get }
    func list() async throws -> [Item]
    func bytes(of id: String) -> Int64
    func image(_ id: String, edge: Int, network: Bool) async -> LoadedImage
    /// A video to play. Without the network, only what is already on this Mac.
    func video(_ id: String, network: Bool) async -> LoadedVideo
    /// The only way in which Lysbord removes photos. Only the confirmation dialog calls it.
    /// Reports which photos are really gone afterwards. The app may forget only those.
    func moveToTrash(_ ids: [String]) async throws -> TrashResult
    /// Current state of these bursts
    func bursts(_ keys: Set<String>) -> [String: BurstState]
    /// Photos whose content changed under the same identifier since the scan
    func replaced(among items: [Item]) -> [String]
    /// Current state, not the one from the last scan
    func favorites(among ids: [String]) -> Set<String>
    /// Which photos that are no longer listed are really gone, and not just unreadable right now?
    func confirmedMissing(_ ids: [String]) -> [String]
    /// Adds what was missing in the list because the content was still in the cloud.
    func complete(_ item: inout Item)
    /// Does a cloud service synchronize this place, so that a deletion also affects other devices?
    var isSynced: Bool { get }
}
public extension PhotoSource {
    func confirmedMissing(_ ids: [String]) -> [String] { ids }
    func complete(_ item: inout Item) {}
    var isSynced: Bool { isPhotosLibrary }
}

public struct TrashError: LocalizedError { public let errorDescription: String? }

// MARK: Photo library

public final class PhotosLibrary: PhotoSource, @unchecked Sendable {
    public let isPhotosLibrary = true
    private let lock = NSLock()
    private var assets: [String: PHAsset] = [:]
    public init() {}
    /// Only the large view cancels requests. The scan always waits for them, otherwise it would take a photo for unreadable.
    @TaskLocal public static var mayCancel = false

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
        // Size of the original with its Live Photo video; the library knows it even if the original is only in iCloud.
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
        // Without the network, if necessary the small preview that Photos always keeps on the Mac.
        var small = await request(a, edge, false, .fastFormat)
        small.inCloud = true
        return small
    }

    private func request(_ a: PHAsset, _ edge: Int, _ network: Bool, _ mode: PHImageRequestOptionsDeliveryMode) async -> LoadedImage {
        let r = Request(LoadedImage(image: nil, inCloud: false)), stop = Self.mayCancel
        return await withTaskCancellationHandler { await withCheckedContinuation { c in
            guard r.start(c) else { return }
            let o = PHImageRequestOptions()
            o.deliveryMode = mode; o.resizeMode = .fast; o.isNetworkAccessAllowed = network
            let n = PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: edge, height: edge), contentMode: .aspectFit, options: o) { img, info in
                r.finish(LoadedImage(image: img?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                                     inCloud: (info?[PHImageResultIsInCloudKey] as? Bool) ?? false))
            }
            r.running(n)
        } } onCancel: { if stop { r.cancel() } }
    }

    public func video(_ id: String, network: Bool) async -> LoadedVideo {
        guard let a = asset(id) else { return LoadedVideo(item: nil, inCloud: false) }
        let r = Request(LoadedVideo(item: nil, inCloud: false))
        return await withTaskCancellationHandler { await withCheckedContinuation { c in
            guard r.start(c) else { return }
            let o = PHVideoRequestOptions()
            o.deliveryMode = .automatic; o.isNetworkAccessAllowed = network   // From iCloud, it plays while it loads.
            r.running(PHImageManager.default().requestPlayerItem(forVideo: a, options: o) { item, info in
                r.finish(LoadedVideo(item: item, inCloud: item == nil && (info?[PHImageResultIsInCloudKey] as? Bool) ?? false))
            })
        } } onCancel: { r.cancel() }
    }

    /// Answers exactly once, even if the request is canceled. Photos does not reliably call back then.
    private final class Request<Answer: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private let nothing: Answer
        private var waiting: CheckedContinuation<Answer, Never>?, number: PHImageRequestID?, cancelled = false
        init(_ nothing: Answer) { self.nothing = nothing }
        func start(_ c: CheckedContinuation<Answer, Never>) -> Bool {
            let stop = lock.withLock { if !cancelled { waiting = c }; return cancelled }
            if stop { c.resume(returning: nothing) }
            return !stop
        }
        func running(_ n: PHImageRequestID) { if lock.withLock({ number = n; return cancelled }) { PHImageManager.default().cancelImageRequest(n) } }
        func finish(_ i: Answer) { lock.withLock { let c = waiting; waiting = nil; return c }?.resume(returning: i) }
        func cancel() {
            let n = lock.withLock { cancelled = true; return number }
            if let n { PHImageManager.default().cancelImageRequest(n) }
            finish(nothing)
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

    /// In the library, an identifier always belongs to one photo.
    public func replaced(among items: [Item]) -> [String] { [] }

    public func bursts(_ keys: Set<String>) -> [String: BurstState] {
        var out: [String: BurstState] = [:]
        for k in keys {
            let o = PHFetchOptions(); o.includeAllBurstAssets = true; o.includeHiddenAssets = true
            var s = BurstState(members: [], leads: [], picked: false)
            PHAsset.fetchAssets(withBurstIdentifier: k, options: o).enumerateObjects { a, _, _ in
                s.members.insert(a.localIdentifier)
                if a.representsBurst { s.leads.insert(a.localIdentifier) }
                if a.burstSelectionTypes.contains(.userPick) { s.picked = true }
            }
            if !s.members.isEmpty { out[k] = s }
        }
        return out
    }

    /// Has this Mac already shown that it deletes only the chosen photos of a burst? nil: not tried yet
    public static var partlyWorks: Bool? {
        get { UserDefaults.standard.object(forKey: "serienTeilweise") as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: "serienTeilweise") }
    }

    private func present(_ ids: Set<String>) -> Set<String> {
        var s = Set<String>(); fetch(Array(ids)).enumerateObjects { a, _, _ in s.insert(a.localIdentifier) }; return s
    }

    public func moveToTrash(_ ids: [String]) async throws -> TrashResult {
        let found = fetch(ids)
        guard found.count == ids.count else {
            throw TrashError(errorDescription: L("Some photos are no longer in the library. Nothing was deleted. Find new photos, then try again."))
        }
        // Look at the bursts again directly before the deletion, the key photo can have changed.
        var key: [String: String] = [:]
        found.enumerateObjects { a, _, _ in key[a.localIdentifier] = a.burstIdentifier }
        let plan = BurstPlan(ids, burst: { key[$0] }, states: bursts(Set(key.values)), partly: Self.partlyWorks != false)
        guard plan.blocked.isEmpty else {
            throw TrashError(errorDescription: L("A burst has changed in the meantime. Nothing was deleted. Open the tray again."))
        }
        var out = TrashResult(gone: [])
        func round(_ part: [String]) async throws {
            let assets = fetch(part)
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
            // For bursts, "success" does not mean that each photo is gone. So check.
            var left = Set<String>()
            for wait in [0, 1, 2] { try? await Task.sleep(for: .seconds(wait)); left = present(Set(part)); if left.isEmpty { break } }
            out.gone.formUnion(Set(part).subtracting(left))
            // If a kept photo disappears, never delete only a part of a burst again.
            if !plan.siblings.isEmpty {
                out.lost = plan.siblings.subtracting(present(plan.siblings))
                if !out.lost.isEmpty { Self.partlyWorks = false }
            }
        }
        var rest = ids
        if !plan.probe.isEmpty, Self.partlyWorks == nil {
            try await round(plan.probe)
            if out.lost.isEmpty, out.gone.isSuperset(of: plan.probe) { Self.partlyWorks = true }
            let skip = Self.partlyWorks == true ? Set(plan.probe) : plan.partial
            rest = ids.filter { !skip.contains($0) }
        }
        if !rest.isEmpty, out.lost.isEmpty {
            // Whoever declines the second question has still confirmed the first deletion.
            do { try await round(rest) } catch { if out.gone.isEmpty { throw error } }
        }
        let gone = out.gone
        lock.withLock { for id in gone { assets[id] = nil } }
        return out
    }
}

// MARK: Folder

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
            let n = u.lastPathComponent
            var item = Item(id: u.path, name: n, created: v.creationDate, modified: v.contentModificationDate, width: 0, height: 0,
                            bytes: FileFacts.size(v.fileSize), kind: isVideo ? .video : .photo,
                            screenshot: Self.screenshots.contains(where: n.hasPrefix))
            // What is only in the cloud stays closed: even reading the dimensions would download it.
            if !FileFacts.isDataless(u.path) { complete(&item) }
            out.append(item)
        }
        return out.sorted { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }
    }
    public func complete(_ item: inout Item) {
        guard item.kind == .photo, item.width == 0, let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: item.id) as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return }
        item.width = p[kCGImagePropertyPixelWidth] as? Int ?? 0; item.height = p[kCGImagePropertyPixelHeight] as? Int ?? 0
        if let x = p[kCGImagePropertyExifDictionary] as? [CFString: Any], let d = x[kCGImagePropertyExifDateTimeOriginal] as? String { item.created = Self.exif.date(from: d) ?? item.created }
    }
    /// macOS itself reports iCloud Drive, other services are in Library/CloudStorage since macOS 12.
    public var isSynced: Bool { FileManager.default.isUbiquitousItem(at: root) || root.resolvingSymlinksInPath().path.contains("/Library/CloudStorage/") }
    /// How macOS names screenshots in the languages that Lysbord speaks.
    static let screenshots = ["Screenshot", "Screen Shot", "Bildschirmfoto", "Captura de pantalla", "Capture d", "Знімок екрана", "Знімок", "Снимок экрана", "截屏", "截圖", "スクリーンショット", "स्क्रीनशॉट"]
    public static let exif: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy:MM:dd HH:mm:ss"; return f
    }()

    public func bytes(of id: String) -> Int64 {
        FileFacts.size(try? URL(fileURLWithPath: id).resourceValues(forKeys: [.fileSizeKey]).fileSize)
    }

    public func image(_ id: String, edge: Int, network: Bool) async -> LoadedImage {
        if !network, FileFacts.isDataless(id) { return LoadedImage(image: nil, inCloud: true) }
        let u = URL(fileURLWithPath: id)
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: edge]
        if let s = CGImageSourceCreateWithURL(u as CFURL, nil), CGImageSourceGetCount(s) > 0 {
            return LoadedImage(image: CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary), inCloud: false)
        }
        let g = AVAssetImageGenerator(asset: Self.movie(u))
        g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: edge, height: edge)
        return LoadedImage(image: try? await g.image(at: .zero).image, inCloud: false)
    }

    /// A movie file may refer to other files or servers. Lysbord does not follow such references.
    static func movie(_ u: URL) -> AVURLAsset { AVURLAsset(url: u, options: [AVURLAssetReferenceRestrictionsKey: NSNumber(value: AVAssetReferenceRestrictions.forbidAll.rawValue)]) }

    public func video(_ id: String, network: Bool) async -> LoadedVideo {
        let u = URL(fileURLWithPath: id)
        if FileFacts.isDataless(id) {
            guard network else { return LoadedVideo(item: nil, inCloud: true) }
            // The cloud service loads the whole file. Only closing the large view stops the wait.
            let c = NSFileCoordinator()
            let ready = await withTaskCancellationHandler {
                await withCheckedContinuation { (k: CheckedContinuation<Bool, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        var e: NSError?, ok = false
                        c.coordinate(readingItemAt: u, options: [], error: &e) { _ in ok = !FileFacts.isDataless(id) }
                        k.resume(returning: ok)
                    }
                }
            } onCancel: { c.cancel() }
            guard ready else { return LoadedVideo(item: nil, inCloud: true) }
        }
        guard FileFacts.presence(id) == .file else { return LoadedVideo(item: nil, inCloud: false) }
        return LoadedVideo(item: AVPlayerItem(asset: Self.movie(u)), inCloud: false)
    }

    public func replaced(among items: [Item]) -> [String] {
        items.filter { i in
            var u = URL(fileURLWithPath: i.id); u.removeAllCachedResourceValues()
            guard let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]), v.isRegularFile == true, let d = v.contentModificationDate else { return true }
            return abs(d.timeIntervalSince(i.modified ?? .distantPast)) > 0.001 || FileFacts.size(v.fileSize) != i.bytes
        }.map(\.id)
    }

    public func bursts(_ keys: Set<String>) -> [String: BurstState] { [:] }
    public func moveToTrash(_ ids: [String]) async throws -> TrashResult {
        // Directly before: at each path there is a real file, in this folder and not behind a link.
        guard ids.allSatisfy({ FileFacts.presence($0) == .file && FileFacts.isInside($0, root) }) else {
            throw TrashError(errorDescription: L("Nothing was deleted because some files changed. Please look through the tray again."))
        }
        let urls = ids.map { URL(fileURLWithPath: $0) }
        // If only a part fails, macOS reports an error and still says what is already in the Trash.
        let (moved, error): (Set<URL>, (any Error)?) = await withCheckedContinuation { c in
            NSWorkspace.shared.recycle(urls) { new, e in c.resume(returning: (Set(new.keys), e)) }
        }
        let gone = zip(ids, urls).filter { id, u in FileFacts.presence(id) == .missing && (error == nil || moved.contains(u)) }.map(\.0)
        if let error, gone.isEmpty { throw error }
        return TrashResult(gone: Set(gone))
    }
    public func confirmedMissing(_ ids: [String]) -> [String] { ids.filter { FileFacts.presence($0) == .missing } }
    public func favorites(among ids: [String]) -> Set<String> { [] }
}
