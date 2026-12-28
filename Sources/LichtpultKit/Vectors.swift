import Accelerate
import Foundation

public enum VectorMath {
    public static func normalized(_ v: [Float]) -> [Float] {
        var n: Float = 0
        vDSP_svesq(v, 1, &n, vDSP_Length(v.count))
        guard n > 0 else { return v }
        var s = 1 / n.squareRoot()
        var out = v
        vDSP_vsmul(v, 1, &s, &out, 1, vDSP_Length(v.count))
        return out
    }
    /// Zeilen zu Spalten, für Matrixprodukte
    static func transposed(_ rows: [[Float]], dim: Int) -> [Float] {
        var out = [Float](repeating: 0, count: rows.count * dim)
        vDSP_mtrans(rows.flatMap { $0 }, 1, &out, 1, vDSP_Length(dim), vDSP_Length(rows.count))
        return out
    }
    public static func center(_ v: [[Float]]) -> [Float] {
        guard var sum = v.first else { return [] }
        for x in v.dropFirst() { vDSP_vadd(sum, 1, x, 1, &sum, 1, vDSP_Length(sum.count)) }
        return normalized(sum)
    }
}

/// Alle Vektoren am Stück im Speicher. Bei 25.000 Bildern sind das rund 75 MB.
public struct VectorIndex: Sendable {
    public private(set) var ids: [String] = []
    public private(set) var row: [String: Int] = [:]
    public private(set) var data: [Float] = []
    public let dim: Int
    public init(dim: Int = 768) { self.dim = dim }
    public var count: Int { ids.count }

    public mutating func set(_ id: String, _ v: [Float]) {
        guard v.count == dim else { return }
        if let r = row[id] { data.replaceSubrange(r * dim..<(r + 1) * dim, with: v); return }
        row[id] = ids.count; ids.append(id); data.append(contentsOf: v)
    }

    public mutating func remove(_ id: String) {
        guard let r = row.removeValue(forKey: id) else { return }
        let last = ids.count - 1
        if r != last {   // letzte Zeile rückt in die Lücke
            for k in 0..<dim { data[r * dim + k] = data[last * dim + k] }
            ids[r] = ids[last]; row[ids[r]] = r
        }
        ids.removeLast(); data.removeLast(dim)
    }

    public func vector(_ id: String) -> [Float]? {
        row[id].map { Array(data[$0 * dim..<($0 + 1) * dim]) }
    }

    public func similarity(_ a: String, _ b: String) -> Float? {
        guard let i = row[a], let j = row[b] else { return nil }
        var r: Float = 0
        data.withUnsafeBufferPointer { p in
            vDSP_dotpr(p.baseAddress! + i * dim, 1, p.baseAddress! + j * dim, 1, &r, vDSP_Length(dim))
        }
        return r
    }

    public func nearest(to q: [Float], limit: Int, excluding: String? = nil) -> [(id: String, score: Float)] {
        guard q.count == dim, count > 0 else { return [] }
        var out = [Float](repeating: 0, count: count)
        vDSP_mmul(data, 1, q, 1, &out, 1, vDSP_Length(count), 1, vDSP_Length(dim))
        return out.indices.lazy.filter { ids[$0] != excluding }
            .sorted { out[$0] > out[$1] }.prefix(limit).map { (ids[$0], out[$0]) }
    }

    /// Ähnlichkeit der angegebenen Zeilen zu `count` Vektoren, zeilenweise hintereinander.
    func products(rows: [Int], transposed q: [Float], count k: Int) -> [Float] {
        var out = [Float](repeating: 0, count: rows.count * k)
        guard k > 0, !rows.isEmpty else { return out }
        let block = 2048
        for start in stride(from: 0, to: rows.count, by: block) {
            let part = rows[start..<min(rows.count, start + block)]
            var m = [Float](); m.reserveCapacity(part.count * dim)
            for r in part { m.append(contentsOf: data[r * dim..<(r + 1) * dim]) }
            out.withUnsafeMutableBufferPointer { o in vDSP_mmul(m, 1, q, 1, o.baseAddress! + start * k, 1, vDSP_Length(part.count), vDSP_Length(k), vDSP_Length(dim)) }
        }
        return out
    }

    /// Alle Paare über der Schwelle, blockweise als Matrixprodukt.
    public func pairs(among rows: [Int], above limit: Float) -> [(Int, Int)] {
        let n = rows.count
        guard n > 1 else { return [] }
        var m = [Float](); m.reserveCapacity(n * dim)
        for r in rows { m.append(contentsOf: data[r * dim..<(r + 1) * dim]) }
        var mt = [Float](repeating: 0, count: n * dim)
        vDSP_mtrans(m, 1, &mt, 1, vDSP_Length(dim), vDSP_Length(n))
        var found: [(Int, Int)] = []
        let block = 512
        var out = [Float](repeating: 0, count: block * n)
        for start in stride(from: 0, to: n, by: block) {
            if Task.isCancelled { return found }
            let rowsHere = min(block, n - start)
            m.withUnsafeBufferPointer { p in
                vDSP_mmul(p.baseAddress! + start * dim, 1, mt, 1, &out, 1,
                          vDSP_Length(rowsHere), vDSP_Length(n), vDSP_Length(dim))
            }
            out.withUnsafeBufferPointer { p in
                for i in 0..<rowsHere {
                    let base = i * n
                    var j = start + i + 1
                    while j < n { if p[base + j] >= limit { found.append((rows[start + i], rows[j])) }; j += 1 }
                }
            }
        }
        return found
    }
}
