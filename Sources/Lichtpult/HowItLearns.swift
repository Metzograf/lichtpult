import LichtpultKit
import SwiftUI

/// Zeigt den echten Rechenweg des persönlichen Modells, mit den Zahlen dieser Mediathek statt mit einem Schaubild.
struct HowItLearns: View {
    @Environment(AppModel.self) private var model
    @State private var examples: [String] = []
    @State private var at = 0
    var body: some View {
        let t = model.learning ? model.taste : nil
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("So lernt Lichtpult").font(.title)
                Spacer()
                Button("Fertig") { model.explaining = false }.buttonStyle(PultButton()).keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 18)
            Rectangle().fill(Ink.line).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !model.learning { Text("Lernen ist aus").font(.row).padding(.bottom, 20) }
                    step(1, "Du entscheidest", "Legst du viele Bilder auf einmal ab, zählt jedes einzelne weniger, weil du sie nicht einzeln beurteilt hast. Überzählige aus Strecken zählen nicht, denn sie waren nur doppelt. Deine Entscheidungen wiegen so viel wie \(Fmt.n(Int(model.decidedWeight.out.rounded()))) einzelne „Weg“ und \(Fmt.n(Int(model.decidedWeight.keep.rounded()))) einzelne „Behalten“.") { decisions }
                    step(2, "Aus jedem Bild werden Zahlen", "Jeder Strich ist eine von \(Fmt.n(model.activeModel.dimensions)) Zahlen, mit denen \(model.activeModel.title) das Motiv beschreibt. Ähnliche Motive bekommen ähnliche Zahlen. Dazu kommen Schärfe, Bildwirkung, Gesichter, Helligkeit und Kontrast. Das Datum sieht das Modell nicht.") { numbers }
                    step(3, "Lichtpult sucht die Grenze", "Jede Zahl bekommt ein Gewicht, bis Behaltenes und Weggelegtes möglichst weit auseinander liegen (logistische Regression). Favoriten und unmarkierte Bilder zählen schwach als „Behalten“. Jedes Bild wurde von einem Modell einsortiert, das den jeweiligen Tag nicht kannte. Beide Farben sind für sich skaliert.") { border(t) }
                    step(4, "Es prüft sich selbst", "Lichtpult hält beim Üben ganze Tage zurück und sagt danach voraus, was du dort entschieden hast. Verglichen werden Paare aus einem behaltenen und einem weggelegten Bild. Vorschläge gibt es ab \(Int(Taste.minimumQuality * 100)) von 100 richtigen, Raten schafft 50.") { check(t) }
                    step(5, "Daraus wird ein Vorschlag", "Was sicher genug nach „Weg“ aussieht, steht unter „Für dich“. Favoriten, mögliche Belege und Bilder der letzten 30 Tage nie. Der Grundwert gilt für alle Bilder gleich und zeigt, wohin Lichtpult ohne weitere Hinweise neigt.", last: true) { example(t) }
                    Rectangle().fill(Ink.line).frame(height: 1).padding(.vertical, 24)
                    HStack(spacing: 4) { Text("Bestes Bild in Strecken").font(.system(size: 14, weight: .semibold)); InfoDot("Das lernt Lichtpult getrennt. Zuerst zählt eine feste Regel aus Schärfe, Gesichtern und Bildwirkung. Die gelernte Regel übernimmt nur, wenn sie auf anderen Strecken besser trifft.") }.padding(.bottom, 8)
                    series
                }.padding(28)
            }
        }
        .frame(width: 720, height: height).background(Ink.table).foregroundStyle(Ink.text).tint(Ink.accent)
        .onAppear { examples = model.tasteExamples() }
        .onChange(of: model.tasteValues.count) { examples = model.tasteExamples(); at = 0 }
    }
    private var height: CGFloat {
        #if PRUEFSTAND
        if Snapshots.tall { return 1960 }
        #endif
        return 700
    }

    // MARK: 1

    private var decisions: some View {
        let o = model.decidedOut, k = model.decidedKeep
        return
            HStack(spacing: 32) { tally("Weg", o, Ink.grease); tally("Behalten", k, Ink.keep) }
    }
    private func tally(_ t: String, _ n: Int, _ c: Color) -> some View {
            HStack(spacing: 7) { Circle().fill(c).frame(width: 8, height: 8); Text("\(Fmt.n(n)) \(t)").font(.system(size: 15, weight: .semibold)).monospacedDigit() }
            .accessibilityElement(children: .combine)
    }

    // MARK: 2

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let id = current, let v = model.vector(id) {
                HStack(spacing: 14) {
                    Thumb(id: id).frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 6))
                    Barcode(values: v).frame(height: 46).clipShape(.rect(cornerRadius: 5))
                }.accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: 3

    @ViewBuilder private func border(_ t: Taste?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let t, !t.tested.isEmpty {
                Split(tested: t.tested, limit: t.isUseful ? model.forYouLimit : nil).frame(height: 150)
            } else { missing }
        }
    }
    private var missing: some View {
        Text(model.learning ? "\(Fmt.n(model.decidedOut)) von \(Taste.minimumOut) weg, \(Fmt.n(model.decidedKeep)) von \(Taste.minimumKeep) behalten" : "Ausgeschaltet.")
            .font(.row).monospacedDigit().padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Ink.sunken, in: .rect(cornerRadius: 8))
    }

    // MARK: 4

    @ViewBuilder private func check(_ t: Taste?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let t, t.quality > 0 {
                Scale(value: t.quality).frame(height: 44)
                Text(t.isUseful ? "\(Int((t.quality * 100).rounded())) von 100 Paaren richtig. Vorschläge an." : "\(Int((t.quality * 100).rounded())) von 100 Paaren richtig. Noch zu wenig.").font(.rowStrong).monospacedDigit()
            } else if t != nil { Text("Noch zu wenige Tage zum Prüfen").font(.row) }
        }
    }

    // MARK: 5

    private var current: String? { examples.indices.contains(at) ? examples[at] : examples.first }
    @ViewBuilder private func example(_ t: Taste?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let t, t.isUseful, let id = current, let item = model.byID[id], let v = model.vector(id) {
                let r = t.reasons(item, v), top = max(1, r.map { abs($0.push) }.max() ?? 1), p = Int((t.value(item, v) * 100).rounded())
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Thumb(id: id).frame(width: 190, height: 190).clipShape(.rect(cornerRadius: 8))
                        Text("\(p) % Weg").font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(p >= 50 ? Ink.grease : Ink.keep)
                        if examples.count > 1 { Button("Anderes Bild") { at = (at + 1) % examples.count }.buttonStyle(PultButton()) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text("spricht für Behalten").foregroundStyle(Ink.keep); Spacer(); Text("spricht für Weg").foregroundStyle(Ink.grease) }.font(.note).padding(.leading, 104)
                        ForEach(r, id: \.name) { x in
                            HStack(spacing: 12) { Text(x.name).font(.row).frame(width: 92, alignment: .leading); Push(part: CGFloat(x.push / top)).frame(height: 14) }
                                .accessibilityElement(children: .ignore).accessibilityLabel("\(x.name): spricht für \(x.push > 0 ? "Weg" : "Behalten")")
                        }
                        let near = model.nearestDecided(id)
                        if !near.isEmpty {
                            Text("Deine ähnlichsten Entscheidungen").font(.note).foregroundStyle(Ink.muted).padding(.top, 8)
                            HStack(spacing: 6) { ForEach(near, id: \.id) { n in
                                Thumb(id: n.id).frame(width: 66, height: 66).clipShape(.rect(cornerRadius: 5)).overlay(alignment: .bottomTrailing) { VerdictDot(verdict: n.keep ? .keep : .out) }
                                    .accessibilityElement(children: .ignore).accessibilityLabel(n.keep ? "Ähnliches Bild, behalten" : "Ähnliches Bild, weg")
                            } }
                        }
                    }
                }
            }
        }
    }

    // MARK: Strecken

    @ViewBuilder private var series: some View {
        let n = model.preferences.count, r = model.learning ? model.pickRule : nil
        VStack(alignment: .leading, spacing: 12) {
            if let r {
                if r.isBetter {
                    Text("Gelernt: \(Int((r.quality * 100).rounded())) statt \(Int((r.before * 100).rounded())) von 100 Paaren richtig").font(.rowStrong).monospacedDigit()
                    if !r.changes.more.isEmpty { Text("Dir wichtiger als üblich: \(r.changes.more.joined(separator: ", "))").font(.row) }
                    if !r.changes.less.isEmpty { Text("Dir weniger wichtig: \(r.changes.less.joined(separator: ", "))").font(.row) }
                } else { Text("Die feste Regel trifft deine Wahl am besten").font(.rowStrong) }
            } else if model.learning { Text("\(n) von \(PickRule.minimumGroups) Strecken gesammelt").font(.rowStrong).monospacedDigit() }
        }
    }

    // MARK: Bausteine

    /// Die Nummern stehen für eine echte Reihenfolge: Jeder Schritt braucht das Ergebnis des vorigen.
    private func step<C: View>(_ n: Int, _ title: String, _ info: String, last: Bool = false, @ViewBuilder _ c: () -> C) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 6) {
                Text("\(n)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.accent).frame(width: 26, height: 26).background(Ink.pane, in: .circle).overlay { Circle().strokeBorder(Ink.line) }
                if !last { Rectangle().fill(Ink.line).frame(width: 1).frame(maxHeight: .infinity) }
            }
            VStack(alignment: .leading, spacing: 8) { HStack(spacing: 4) { Text(title).font(.system(size: 14, weight: .semibold)); InfoDot(info) }.padding(.top, 2); c() }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, last ? 0 : 28)
        }
    }
}

/// Der echte Vektor eines Bildes als Strichcode
private struct Barcode: View {
    let values: [Float]
    var body: some View {
        Canvas { c, s in
            // Einzelne Ausreißer sollen den Rest nicht blass machen.
            let top = max(1e-4, values.map(abs).sorted()[values.count * 97 / 100]), w = s.width / CGFloat(values.count)
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Ink.sunken))
            for (i, v) in values.enumerated() { c.fill(Path(CGRect(x: CGFloat(i) * w, y: 0, width: w + 0.3, height: s.height)), with: .color(Ink.accent.opacity(Double(min(1, abs(v) / top)) * 0.9))) }
        }.accessibilityHidden(true)
    }
}

/// Behalten nach oben, Weg nach unten, von links „bleibt“ nach rechts „kommt weg“
private struct Split: View {
    let tested: [Taste.Tested]; let limit: Double?
    var body: some View {
        let n = 24
        let k = bins(true, n), o = bins(false, n)
        VStack(spacing: 4) {
            GeometryReader { g in
                let w = g.size.width / CGFloat(n), h = g.size.height / 2
                ForEach(0..<n, id: \.self) { i in
                    UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2).fill(Ink.keep).frame(width: w - 3, height: max(0, k[i] * (h - 6))).position(x: (CGFloat(i) + 0.5) * w, y: h - 1 - k[i] * (h - 6) / 2)
                    UnevenRoundedRectangle(bottomLeadingRadius: 2, bottomTrailingRadius: 2).fill(Ink.grease).frame(width: w - 3, height: max(0, o[i] * (h - 6))).position(x: (CGFloat(i) + 0.5) * w, y: h + 1 + o[i] * (h - 6) / 2)
                }
                Rectangle().fill(Ink.line).frame(width: g.size.width, height: 1).position(x: g.size.width / 2, y: h)
                if let limit {
                    Path { p in p.move(to: .init(x: limit * g.size.width, y: 0)); p.addLine(to: .init(x: limit * g.size.width, y: g.size.height)) }.stroke(Ink.text, style: .init(lineWidth: 1, dash: [3, 3]))
                    Text("ab hier Vorschlag").font(.note).foregroundStyle(Ink.text).fixedSize().position(x: limit * g.size.width - 52, y: 7)
                }
            }
            HStack { Text("bleibt eher"); Spacer(); Text("kommt eher weg") }.font(.note).foregroundStyle(Ink.muted)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Verteilung deiner Entscheidungen von „bleibt eher“ bis „kommt eher weg“")
    }
    private func bins(_ keep: Bool, _ n: Int) -> [CGFloat] {
        var b = [CGFloat](repeating: 0, count: n)
        for t in tested where t.keep == keep { b[min(n - 1, max(0, Int(t.value * Float(n))))] += 1 }
        let top = max(1, b.max() ?? 1); return b.map { $0 / top }
    }
}

/// Von Raten (50) bis fehlerfrei (100), mit der Marke, ab der Vorschläge erscheinen
private struct Scale: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, x = { (v: Double) in CGFloat(min(1, max(0, (v - 0.5) * 2))) * w }, ok = value >= Taste.minimumQuality
            Capsule().fill(Ink.sunken).frame(width: w, height: 8).position(x: w / 2, y: 8)
            Capsule().fill(ok ? Ink.keep : Ink.muted).frame(width: max(8, x(value)), height: 8).position(x: max(8, x(value)) / 2, y: 8)
            Rectangle().fill(Ink.text).frame(width: 1.5, height: 16).position(x: x(Taste.minimumQuality), y: 8)
            Text("50, geraten").position(x: 32, y: 30)
            Text("\(Int(Taste.minimumQuality * 100)), Vorschläge an").position(x: x(Taste.minimumQuality), y: 30)
            Text("100").position(x: w - 11, y: 30)
        }.font(.note).foregroundStyle(Ink.muted).monospacedDigit().accessibilityHidden(true)
    }
}

/// Ein Balken von der Mitte: links für Behalten, rechts für Weg
private struct Push: View {
    let part: CGFloat
    var body: some View {
        GeometryReader { g in
            let half = g.size.width / 2, len = max(1.5, abs(part) * half)
            Rectangle().fill(Ink.sunken).frame(width: g.size.width, height: 1).position(x: half, y: g.size.height / 2)
            RoundedRectangle(cornerRadius: 2).fill(part > 0 ? Ink.grease : Ink.keep).frame(width: len, height: 10).position(x: half + (part > 0 ? len : -len) / 2, y: g.size.height / 2)
            Rectangle().fill(Ink.muted).frame(width: 1, height: g.size.height).position(x: half, y: g.size.height / 2)
        }
    }
}
