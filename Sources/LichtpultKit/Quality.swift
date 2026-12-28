import CoreGraphics
import Foundation

/// Belichtung und Schärfe direkt aus den Bildpunkten.
public enum Quality {
    public static let workingEdge = 512

    struct Gray { var w: Int; var h: Int; var px: [Float] }

    static func gray(_ image: CGImage) -> Gray? {
        let scale = min(1, Double(workingEdge) / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
        var bytes = [UInt8](repeating: 0, count: w * h)
        let ok = bytes.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? Gray(w: w, h: h, px: bytes.map { Float($0) / 255 }) : nil
    }

    public static func measure(_ image: CGImage) -> Metrics? {
        guard let g = gray(image) else { return nil }
        var m = Metrics()
        m.analyzedPixels = max(image.width, image.height)
        var hist = [Int](repeating: 0, count: 256)
        var sum = 0.0, sq = 0.0
        for v in g.px { sum += Double(v); sq += Double(v * v); hist[min(255, Int(v * 255 + 0.5))] += 1 }
        let n = Double(g.px.count)
        m.mean = Float(sum / n)
        m.std = Float(max(0, sq / n - (sum / n) * (sum / n)).squareRoot())
        func percentile(_ p: Double) -> Float {
            var acc = 0
            for (i, c) in hist.enumerated() { acc += c; if Double(acc) >= p * n { return Float(i) / 255 } }
            return 1
        }
        m.p01 = percentile(0.01); m.p99 = percentile(0.99)
        let (blur, motion) = sharpness(g)
        m.blur = blur; m.motion = motion
        return m
    }

    /// Re-Blur-Verfahren nach Crété u. a. (2007), je Kachel und in vier Richtungen.
    ///
    /// Das Bild wird zusätzlich weichgezeichnet. Ein scharfes Bild verliert dabei viel Kantenenergie, ein
    /// unscharfes kaum. Gewertet werden die schärfsten Kacheln, damit ein Porträt mit weichem Hintergrund
    /// nicht als unscharf gilt. Die unschärfste Richtung zählt, weil Verwackeln nur in einer Richtung verwischt.
    static func sharpness(_ g: Gray) -> (Float, Float) {
        let grid = 8, r = 4
        let tw = max(1, g.w / grid), th = max(1, g.h / grid)
        guard g.w > 48, g.h > 48 else { return (0, 0) }
        let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
        var tileBlur = [[Float]](repeating: [Float](repeating: 1, count: 4), count: grid * grid)
        var tileEnergy = [Float](repeating: 0, count: grid * grid)
        g.px.withUnsafeBufferPointer { p in
            for (d, dir) in dirs.enumerated() {
                let step = dir.0 + dir.1 * g.w
                for ty in 0..<grid { for tx in 0..<grid {
                    var orig: Float = 0, kept: Float = 0
                    let x0 = max(tx * tw, r + 1), x1 = min((tx + 1) * tw, g.w - r - 1)
                    let y0 = max(ty * th, r + 1), y1 = min((ty + 1) * th, g.h - r - 1)
                    if x0 >= x1 || y0 >= y1 { continue }
                    for y in y0..<y1 { for x in x0..<x1 {
                        let i = y * g.w + x
                        let df = abs(p[i] - p[i - step])
                        // Differenz zweier benachbarter 9er-Mittel = Randwerte / 9
                        let db = abs(p[i + r * step] - p[i - (r + 1) * step]) / 9
                        orig += df; kept += max(0, df - db)
                    } }
                    let t = ty * grid + tx
                    let area = Float((x1 - x0) * (y1 - y0))
                    tileEnergy[t] += orig / area / 4
                    tileBlur[t][d] = orig > 0 ? 1 - kept / orig : 1
                } }
            }
        }
        // Flächen ohne Struktur (Himmel, Wand) sagen nichts über Schärfe aus.
        let usable = tileEnergy.indices.filter { tileEnergy[$0] > 0.004 }
        guard usable.count >= 2 else { return (1, 0) }
        let worst = usable.map { t in tileBlur[t].max()! }.sorted()
        let take = max(2, worst.count / 5)
        let blur = worst.prefix(take).reduce(0, +) / Float(take)
        let spread = usable.map { t in tileBlur[t].max()! - tileBlur[t].min()! }.sorted()
        return (blur, spread[spread.count / 2])
    }
}
