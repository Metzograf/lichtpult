import Accelerate
import Foundation

/// Eine Entscheidung von dir. `weight` ist kleiner, wenn sie nur einen Vorschlag der App bestätigt.
public struct Decision: Sendable {
    public var item: Item, vector: [Float], keep: Bool, weight: Float
    /// Favoriten: helfen beim Lernen, zählen aber weder zur Mindestmenge noch zur Prüfung.
    public var implied: Bool
    public init(item: Item, vector: [Float], keep: Bool, weight: Float = 1, implied: Bool = false) { self.item = item; self.vector = vector; self.keep = keep; self.weight = weight; self.implied = implied }
}

/// Ein kleines persönliches Modell über den Bildvektoren: Wie wahrscheinlich legst du dieses Bild weg?
/// Das Bildmodell selbst bleibt unverändert, gelernt werden nur die Gewichte einer logistischen Regression.
public struct Taste: Sendable {
    /// Unter diesen Mengen wäre jede Aussage Zufall.
    public static let minimumOut = 25, minimumKeep = 25
    /// Trefferquote beim Raten ist 0,5. Darunter zeigt die App keine Vorschläge.
    public static let minimumQuality = 0.70

    let weights: [Float], bias: Float, mean: [Float]
    public let out: Int, keep: Int
    /// An zurückgehaltenen Tagen geprüft: Wie oft steht von zwei Bildern das richtige oben?
    public let quality: Double
    public var isUseful: Bool { quality >= Self.minimumQuality }
    /// Deine Entscheidungen, bewertet von einem Modell, das den jeweiligen Tag nicht kannte
    public struct Tested: Sendable, Equatable { public let value: Float, keep: Bool }
    public let tested: [Tested]
    /// Was den Wert eines Bildes bestimmt: positiv spricht für „weg“. Die Summe ergibt genau den Wert vor der Umrechnung in Prozent.
    public struct Reason: Sendable { public let name: String, push: Float }
    public func reasons(_ i: Item, _ v: [Float]) -> [Reason] {
        guard v.count == mean.count else { return [] }
        let r = Self.row(v[...], i, mean), n = v.count, p = (0..<6).map { weights[n + $0] * r[n + $0] }
        return [Reason(name: L("Subject"), push: Self.dot(Array(weights[..<n]), Array(r[..<n]))), Reason(name: L("Sharpness"), push: p[0]), Reason(name: L("Appeal"), push: p[1]),
                Reason(name: L("Faces"), push: p[2] + p[3]), Reason(name: L("Brightness"), push: p[4]), Reason(name: L("Contrast"), push: p[5]), Reason(name: L("Base value"), push: bias)]
    }

    /// Bewusst ohne Apples Gebrauchsfoto-Merkmal und ohne Datum: Beides würde Entscheidungen einer Sitzung auswendig lernen lassen.
    static func traits(_ i: Item) -> [Float] {
        guard let m = i.metrics else { return [0, 0, 0, 0, 0, 0] }
        return [(Judge.blurScore(m) - 0.4) * 2, m.aesthetic, m.faces > 0 ? 0.5 : -0.5, m.faceQuality - 0.3, (m.mean - 0.45) * 2, (m.std - 0.2) * 3]
    }
    private static func row(_ v: ArraySlice<Float>, _ i: Item, _ mean: [Float]) -> [Float] {
        // Zentriert und gestreckt, damit die 768 Werte ähnlich groß sind wie die Messwerte.
        zip(v, mean).map { ($0 - $1) * 5 } + traits(i).map { $0 * 0.5 }
    }

    /// `background`: unmarkierte Bilder als schwache Gegenbeispiele, damit nicht alles nach „weg“ aussieht, wenn fast nur abgelegt wird.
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
        // Ganze Tage zurückhalten: Bilder einer Strecke auf beiden Seiten würden die Prüfung schönen.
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

    /// 0 = bleibt bestimmt, 1 = kommt bestimmt weg
    public func value(_ i: Item, _ v: [Float]) -> Float {
        guard v.count == mean.count else { return 0.5 }
        return 1 / (1 + exp(-(Self.dot(weights, Self.row(v[...], i, mean)) + bias)))
    }
    public func values(_ items: [Item], _ index: VectorIndex) -> [String: Float] {
        var out: [String: Float] = [:]; guard index.dim == mean.count else { return out }
        out.reserveCapacity(items.count)
        // Rechnet den Vektorteil direkt im Speicher des Index, ohne jede Zeile zu kopieren.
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

    /// Gewichtete logistische Regression mit Nesterov-Schritten.
    static func logistic(_ x: [Float], _ y: [Float], _ w: [Float], columns c: Int, ridge: Float, prior: [Float]? = nil, intercept: Bool = true) -> (w: [Float], b: Float) {
        let n = y.count, total = w.reduce(0, +); guard n > 0, total > 0 else { return (prior ?? .init(repeating: 0, count: c), 0) }
        var xt = [Float](repeating: 0, count: n * c); vDSP_mtrans(x, 1, &xt, 1, vDSP_Length(c), vDSP_Length(n))
        // Obergrenze der Krümmung: mittlere quadrierte Zeilenlänge / 4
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

    /// Wahrscheinlichkeit, dass ein „weg“ höher steht als ein „bleibt“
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

/// Aus einer Strecke: dieses Bild blieb, jenes kam weg.
public struct Preference: Sendable, Codable, Equatable {
    public var win: Item, lose: Item
    /// Hast du den Vorschlag selbst geändert (1) oder nur bestätigt (0,25)?
    public var weight: Float
    public var group: String
    public init(win: Item, lose: Item, weight: Float, group: String) { self.win = win; self.lose = lose; self.weight = weight; self.group = group }
}

/// Welches Bild einer Strecke du bevorzugst. Ausgangspunkt ist die feste Bewertung, davon lernt es Abweichungen.
public struct PickRule: Sendable, Equatable {
    public static let minimumGroups = 15
    public static let names = [L("sharper"), L("better appeal"), L("better faces"), L("higher resolution"), L("brighter"), L("more contrast")]
    static let standard: [Float] = [2, 0.6, 0.8, 0.08, 0, 0]
    var w = standard
    public var groups = 0
    /// Anteil richtig vorhergesagter Paare auf zurückgehaltenen Strecken, gelernt und mit der festen Bewertung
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
    /// Was dir mehr oder weniger wichtig ist als der festen Bewertung
    public var changes: (more: [String], less: [String]) {
        let d = zip(w, Self.standard).map { $0 - $1 }, top = Self.names.indices.sorted { abs(d[$0]) > abs(d[$1]) }.prefix(3).filter { abs(d[$0]) > 0.15 }
        return (top.filter { d[$0] > 0 }.map { Self.names[$0] }, top.filter { d[$0] < 0 }.map { Self.names[$0] })
    }

    public static func train(_ pairs: [Preference]) -> PickRule? {
        // Favoriten bleiben ohnehin, daraus lässt sich nichts über Bildqualität lernen.
        let p = pairs.filter { !$0.win.favorite && $0.win.metrics != nil && $0.lose.metrics != nil }
        let groups = Array(Set(p.map(\.group))).sorted(); guard groups.count >= minimumGroups else { return nil }
        let size = Dictionary(grouping: p, by: \.group).mapValues { Float($0.count) }
        let x = p.map { a in zip(traits(a.win), traits(a.lose)).map { $0 - $1 } }, w = p.map { $0.weight / size[$0.group]! }
        func fit(_ use: [Int]) -> [Float] {
            // Jedes Paar auch gespiegelt, damit die Regression keine Richtung bevorzugt.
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
    /// Nur wenn sie auf unbekannten Strecken besser trifft als die feste Bewertung, ersetzt sie diese.
    public var isBetter: Bool { quality >= 0.55 && quality > before + 0.05 }
}
