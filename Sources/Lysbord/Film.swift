import AVKit
import LysbordKit
import SwiftUI

/// Plays the video in the large view. Nothing loads before the user presses play, because videos in iCloud can be very large.
@MainActor @Observable
final class Film {
    enum Step: Equatable { case still, loading(cloud: Bool), playing, offline, unplayable }
    private(set) var step = Step.still
    private(set) var player: AVPlayer?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var failure: NSKeyValueObservation?

    func play(_ id: String, _ model: AppModel) {
        stop(); step = .loading(cloud: false)
        task = Task {
            var v = await model.video(id, network: false)
            if Task.isCancelled { return }
            let cloud = v.item == nil && v.inCloud
            if cloud {
                step = .loading(cloud: true)
                v = await model.video(id, network: true)
                if Task.isCancelled { return }
            }
            guard let item = v.item else { step = cloud ? .offline : .unplayable; return }
            guard await Self.hasPicture(item) else { if !Task.isCancelled { step = cloud ? .offline : .unplayable }; return }
            if Task.isCancelled { return }
            let p = AVPlayer(playerItem: item)
            player = p; step = .playing; p.play()
            // While a video streams from iCloud, the connection can still fail.
            failure = item.observe(\.status) { [weak self, weak p] i, _ in
                guard i.status == .failed else { return }
                Task { @MainActor in
                    guard let self, let p, self.player === p else { return }
                    self.stop(); self.step = cloud ? .offline : .unplayable
                }
            }
        }
    }
    func toggle(_ id: String, _ model: AppModel) {
        switch step {
        case .playing:
            guard let p = player else { return }
            if p.timeControlStatus != .paused { p.pause() }
            else { if let d = p.currentItem?.duration, d.isNumeric, p.currentTime() >= d { p.seek(to: .zero) }; p.play() }
        case .loading: stop()
        default: play(id, model)
        }
    }
    func stop() { task?.cancel(); task = nil; failure = nil; player?.pause(); player?.replaceCurrentItem(with: nil); player = nil; step = .still }

    /// Some files open, but macOS has no decoder for the picture.
    private static func hasPicture(_ item: AVPlayerItem) async -> Bool {
        guard let tracks = try? await item.asset.loadTracks(withMediaType: .video) else { return false }
        for t in tracks where (try? await t.load(.isDecodable)) == true { return true }
        return false
    }
}

/// The player of macOS with its own controls. It leaves the keyboard to the large view, so that X, K and the arrow keys still work.
struct FilmView: NSViewRepresentable {
    let player: AVPlayer
    private final class Player: AVPlayerView { override var acceptsFirstResponder: Bool { false } }
    func makeNSView(context: Context) -> AVPlayerView {
        let v = Player()
        v.controlsStyle = .inline; v.showsFullScreenToggleButton = true; v.updatesNowPlayingInfoCenter = false; v.player = player
        return v
    }
    func updateNSView(_ v: AVPlayerView, context: Context) { if v.player !== player { v.player = player } }
    static func dismantleNSView(_ v: AVPlayerView, coordinator: ()) { v.player = nil }
}
