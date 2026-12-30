import Accelerate
import Foundation

/// A decision by the user. `weight` is smaller if it only confirms a suggestion of the app.
public struct Decision: Sendable {
    public var item: Item, vector: [Float], keep: Bool, weight: Float
    /// Favorites: help with learning but count neither for the minimum nor for the test.
    public var implied: Bool
    public init(item: Item, vector: [Float], keep: Bool, weight: Float = 1, implied: Bool = false) { self.item = item; self.vector = vector; self.keep = keep; self.weight = weight; self.implied = implied }
}

/// A small personal model on top of the image vectors: how likely does the user remove this photo?
/// The image model itself stays unchanged, only the weights of a logistic regression are learned.
public struct Taste: Sendable {
    /// Below these numbers, every statement would be chance.
    public static let minimumOut = 25, minimumKeep = 25
    /// The hit rate for guessing is 0.5. Below this value the app shows no suggestions.
    public static let minimumQuality = 0.70

    let weights: [Float], bias: Float, mean: [Float]
    public let out: Int, keep: Int
    /// Tested on held-out days: how often is the right one of two photos on top?
    public let quality: Double
    public var isUseful: Bool { quality >= Self.minimumQuality }
    /// The user's decisions, rated by a model that did not know the day in question
    public struct Tested: Sendable, Equatable { public let value: Float, keep: Bool }
    public let tested: [Tested]
    /// What determines the value of a photo: positive speaks for "remove". The sum is exactly the value before the conversion to percent.
    public struct Reason: Sendable { public let name: String, push: Float }
    public func reasons(_ i: Item, _ v: [Float]) -> [Reason] {
        guard v.count == mean.count else { return [] }
        let r = Self.row(v[...], i, mean), n = v.count, p = (0..<6).map { weights[n + $0] * r[n + $0] }
        return [Reason(name: L("Subject"), push: Self.dot(Array(weights[..<n]), Array(r[..<n]))), Reason(name: L("Sharpness"), push: p[0]), Reason(name: L("Appeal"), push: p[1]),
                Reason(name: L("Faces"), push: p[2] + p[3]), Reason(name: L("Brightness"), push: p[4]), Reason(name: L("Contrast"), push: p[5]), Reason(name: L("Base value"), push: bias)]
    }

    /// Deliberately without Apple's utility flag and without the date: both would let the model memorize the decisions of one session.
    static func traits(_ i: Item) -> [Float] {
        guard let m = i.metrics else { return [0, 0, 0, 0, 0, 0] }
        return [(Judge.blurScore(m) - 0.4) * 2, m.aesthetic, m.faces > 0 ? 0.5 : -0.5, m.faceQuality - 0.3, (m.mean - 0.45) * 2, (m.std - 0.2) * 3]
    }
    private static func row(_ v: ArraySlice<Float>, _ i: Item, _ mean: [Float]) -> [Float] {
        // Centered and scaled, so that the 768 values are about as large as the measurements.
        zip(v, mean).map { ($0 - $1) * 5 } + traits(i).map { $0 * 0.5 }
    }

    /// `background`: unmarked photos as weak counterexamples, so that not everything looks like "remove" if almost nothing was kept.
    public static func train(_ all: [Decision], background: [(Item, [Float])]) -> Taste? {
        let d = all.filter { !$0.vector.isEmpty }
        guard let dim = d.first?.vector.count, d.allSatisfy({ $0.vector.count == dim }) else { return nil }
        let out = d.count { !$0.keep && !$0.implied }, keep = d.count { $0.keep && !$0.implied }
        guard out >= minimumOut, keep >= minimumKeep else { return nil }
        var mean = [Float](repeating: 0, count: dim)
        for v in d.map(\.vector) + background.map(\.1) { vDSP_vadd(mean, 1, v, 1, &mean, 1, vDSP_Length(dim)) }
        var n = Float(d.count + background.count); vDSP_vsdiv(mean, 1, &n, &mean, 1, vDSP_Length(dim))

        let rows = d.map { row($0.vector[...], $0.item, mean) }, rest = background.map { row($0.1[...], $0.0, mean) }
        func fit(_ use: [Int]) -> (w: [Float], b: Float) {
            let o = use.filter { !d[$0].keep }, k = use.filter { d[$0].keep }
            let so = o.reduce(Float(0)) { $0 + d[$1].weight }, sk = k.reduce(Float(0)) { $0 + d[$1].weight }, sb = min(sk, so) * 0.3
            var x: [Float] = [], y: [Float] = [], w: [Float] = []
            for i in o { x += rows[i]; y.append(1); w.append(d[i].weight / max(so, 1e-3)) }
            for i in k { x += rows[i]; y.append(0); w.append(d[i].weight / (sk + sb)) }
            if !rest.isEmpty { for r in rest { x += r; y.append(0); w.append(sb / Float(rest.count) / (sk + sb)) } }
            return logistic(x, y, w, columns: dim + 6, ridge: 1.5 / Float(use.count).squareRoot())
        }
        // Hold out complete days: photos of one scene on both sides would flatter the test.
        let day = d.map { Int(($0.item.created ?? .distantPast).timeIntervalSince1970 / 86400) }
        let days = Array(Set(day)).sorted(), folds = min(5, days.count)
        var score = [Float?](repeating: nil, count: d.count)
        if folds >= 2 {
            let fold = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1, $0 % folds) })
            for f in 0..<folds {
                let inside = d.indices.filter { fold[day[$0]] != f }
                guard inside.contains(where: { d[$0].keep }), inside.contains(where: { !d[$0].keep }) else { continue }
                let m = fit(inside); for i in d.indices where fold[day[i]] == f { score[i] = dot(m.w, rows[i]) + m.b }
            }
        }
        let checked = d.indices.filter { score[$0] != nil && !d[$0].implied }
        let q = auc(checked.map { score[$0]! }, checked.map { !d[$0].keep })
        let m = fit(Array(d.indices))
        return Taste(weights: m.w, bias: m.b, mean: mean, out: out, keep: keep, quality: checked.count >= 30 ? q : 0,
                     tested: checked.map { Tested(value: 1 / (1 + exp(-score[$0]!)), keep: d[$0].keep) })
    }

    /// 0 = certainly stays, 1 = certainly goes
    public func value(_ i: Item, _ v: [Float]) -> Float {
        guard v.count == mean.count else { return 0.5 }
        return 1 / (1 + exp(-(Self.dot(weights, Self.row(v[...], i, mean)) + bias)))
    }
    public func values(_ items: [Item], _ index: VectorIndex) -> [String: Float] {
        var out: [String: Float] = [:]; guard index.dim == mean.count else { return out }
        out.reserveCapacity(items.count)
        // Calculates the vector part directly in the memory of the index, without copying each row.
        let shift = Self.dot(Array(weights.prefix(index.dim)), mean) * 5
        index.data.withUnsafeBufferPointer { p in
            for i in items { if let r = index.row[i.id] {
                var s: Float = 0; vDSP_dotpr(p.baseAddress! + r * index.dim, 1, weights, 1, &s, vDSP_Length(index.dim))
                let t = zip(Self.traits(i), weights[index.dim...]).reduce(Float(0)) { $0 + $1.0 * $1.1 * 0.5 }
                out[i.id] = 1 / (1 + exp(-(s * 5 - shift + t + bias)))
            } }
        }
        return out
    }

    static func dot(_ a: [Float], _ b: [Float]) -> Float { var r: Float = 0; vDSP_dotpr(a, 1, b, 1, &r, vDSP_Length(min(a.count, b.count))); return r }

    /// Weighted logistic regression with Nesterov steps.
    static func logistic(_ x: [Float], _ y: [Float], _ w: [Float], columns c: Int, ridge: Float, prior: [Float]? = nil, intercept: Bool = true) -> (w: [Float], b: Float) {
        let n = y.count, total = w.reduce(0, +); guard n > 0, total > 0 else { return (prior ?? .init(repeating: 0, count: c), 0) }
        var xt = [Float](repeating: 0, count: n * c); vDSP_mtrans(x, 1, &xt, 1, vDSP_Length(c), vDSP_Length(n))
        // Upper limit of the curvature: mean squared row length / 4
        var energy: Float = 0
        for r in 0..<n { var s: Float = 0; x.withUnsafeBufferPointer { vDSP_svesq($0.baseAddress! + r * c, 1, &s, vDSP_Length(c)) }; energy += s * w[r] / total }
        let step = 1 / (energy / 4 + 0.25 + ridge), p0 = prior ?? [Float](repeating: 0, count: c)
        var a = p0, last = p0, b: Float = 0, lastB: Float = 0, z = [Float](repeating: 0, count: n), g = [Float](repeating: 0, count: c)
        for t in 0..<400 {
            let k = Float(t) / Float(t + 3), v = zip(a, last).map { $0 + k * ($0 - $1) }, vb = b + k * (b - lastB)
            vDSP_mmul(x, 1, v, 1, &z, 1, vDSP_Length(n), 1, vDSP_Length(c))
            var gb: Float = 0
            for r in 0..<n { z[r] = (1 / (1 + exp(-(z[r] + vb))) - y[r]) * w[r] / total; gb += z[r] }
            vDSP_mmul(xt, 1, z, 1, &g, 1, vDSP_Length(c), 1, vDSP_Length(n))
            last = a; lastB = b
            for j in 0..<c { a[j] = v[j] - step * (g[j] + ridge * (v[j] - p0[j])) }
            if intercept { b = vb - step * gb }
        }
        return (a, b)
    }

    /// Probability that a "remove" ranks higher than a "keep"
    static func auc(_ s: [Float], _ positive: [Bool]) -> Double {
        let p = positive.count { $0 }, n = s.count - p; guard p > 0, n > 0 else { return 0 }
        let order = s.indices.sorted { s[$0] < s[$1] }; var sum = 0.0, i = 0
        while i < order.count {
            var j = i; while j + 1 < order.count, s[order[j + 1]] == s[order[i]] { j += 1 }
            for k in i...j where positive[order[k]] { sum += Double(i + j) / 2 + 1 }
            i = j + 1
        }
        return (sum - Double(p * (p + 1)) / 2) / Double(p * n)
    }
}

/// From a scene: this photo stayed, that one went.
public struct Preference: Sendable, Codable, Equatable {
    public var win: Item, lose: Item
    /// Did the user change the suggestion (1) or only confirm it (0.25)?
    public var weight: Float
    public var group: String
    public init(win: Item, lose: Item, weight: Float, group: String) { self.win = win; self.lose = lose; self.weight = weight; self.group = group }
}

/// Which photo of a scene the user prefers. The fixed rating is the starting point, the model learns deviations from it.
public struct PickRule: Sendable, Equatable {
    public static let minimumGroups = 15
    public static let names = [L("sharper"), L("better appeal"), L("better faces"), L("higher resolution"), L("brighter"), L("more contrast")]
    static let standard: [Float] = [2, 0.6, 0.8, 0.08, 0, 0]
    var w = standard
    public var groups = 0
    /// Share of correctly predicted pairs on held-out scenes, learned and with the fixed rating
    public var quality = 0.0, before = 0.0
    public init() {}

    static func traits(_ i: Item) -> [Float] {
        guard let m = i.metrics else { return [0, 0, 0, 0, 0, 0] }
        return [1 - m.blur, m.aesthetic, m.faces > 0 ? m.faceQuality : 0, log2(Float(max(1, i.width * i.height))), m.mean, m.std]
    }
    public func quality(_ i: Item) -> Double {
        guard let m = i.metrics else { return i.favorite ? 10 : -1 }
        var q = Double(Taste.dot(w, Self.traits(i)))
        if m.p99 < 0.15 || m.p01 > 0.9 { q -= 3 }
        return i.favorite ? q + 10 : q
    }
    /// What matters more or less to the user than to the fixed rating
    public var changes: (more: [String], less: [String]) {
        let d = zip(w, Self.standard).map { $0 - $1 }, top = Self.names.indices.sorted { abs(d[$0]) > abs(d[$1]) }.prefix(3).filter { abs(d[$0]) > 0.15 }
        return (top.filter { d[$0] > 0 }.map { Self.names[$0] }, top.filter { d[$0] < 0 }.map { Self.names[$0] })
    }

    public static func train(_ pairs: [Preference]) -> PickRule? {
        // Favorites stay anyway, so they teach nothing about photo quality.
        let p = pairs.filter { !$0.win.favorite && $0.win.metrics != nil && $0.lose.metrics != nil }
        let groups = Array(Set(p.map(\.group))).sorted(); guard groups.count >= minimumGroups else { return nil }
        let size = Dictionary(grouping: p, by: \.group).mapValues { Float($0.count) }
        let x = p.map { a in zip(traits(a.win), traits(a.lose)).map { $0 - $1 } }, w = p.map { $0.weight / size[$0.group]! }
        func fit(_ use: [Int]) -> [Float] {
            // Each pair also mirrored, so that the regression prefers no direction.
            Taste.logistic(use.flatMap { x[$0] } + use.flatMap { x[$0].map { -$0 } }, use.map { _ in 1 } + use.map { _ in 0 }, use.map { w[$0] } + use.map { w[$0] },
                           columns: names.count, ridge: 0.6 / Float(groups.count), prior: standard, intercept: false).w
        }
        let fold = Dictionary(uniqueKeysWithValues: groups.enumerated().map { ($1, $0 % 5) })
        var right: Float = 0, old: Float = 0, total: Float = 0
        for f in 0..<5 {
            let m = fit(p.indices.filter { fold[p[$0].group] != f })
            for i in p.indices where fold[p[i].group] == f { total += w[i]; if Taste.dot(m, x[i]) > 0 { right += w[i] }; if Taste.dot(standard, x[i]) > 0 { old += w[i] } }
        }
        var r = PickRule(); r.w = fit(Array(p.indices)); r.groups = groups.count; r.quality = Double(right / total); r.before = Double(old / total)
        return r
    }
    /// It replaces the fixed rating only if it is better on unknown scenes.
    public var isBetter: Bool { quality >= 0.55 && quality > before + 0.05 }
}
