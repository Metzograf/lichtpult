import Foundation

/// Loads one file with progress and stops as soon as it is larger than announced.
final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let target: URL, limit: Int64, refused: String, tooLarge: String; let tick: @Sendable (Int64) -> Void
    private var c: CheckedContinuation<Void, Error>?, moveError: Error?
    init(target: URL, limit: Int64, refused: String, tooLarge: String, tick: @escaping @Sendable (Int64) -> Void) {
        self.target = target; self.limit = limit; self.refused = refused; self.tooLarge = tooLarge; self.tick = tick
    }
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
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw SigLIP.Failure(errorDescription: refused) }
            try FileManager.default.moveItem(at: l, to: target)
        } catch { moveError = error }
    }
    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten t: Int64, totalBytesExpectedToWrite: Int64) {
        // More than announced cannot be the right file. Do not fill the disk first.
        guard t <= limit else { moveError = SigLIP.Failure(errorDescription: tooLarge); downloadTask.cancel(); return }
        tick(t)
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
        if let e = moveError ?? e { c?.resume(throwing: e) } else { c?.resume() }
        c = nil
    }
}
