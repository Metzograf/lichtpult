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
                Text(L("How Lichtpult learns")).font(.title)
                Spacer()
                Button(L("Done")) { model.explaining = false }.buttonStyle(PultButton()).keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 18)
            Rectangle().fill(Ink.line).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !model.learning { Text(L("Learning is off")).font(.row).padding(.bottom, 20) }
                    step(1, L("You decide"), L("If you remove many photos at once, each one counts less, because you did not judge them one by one. Extra photos from scenes do not count. They were only duplicates. In total, your decisions weigh as much as \(Fmt.n(Int(model.decidedWeight.out.rounded()))) × “Remove” and \(Fmt.n(Int(model.decidedWeight.keep.rounded()))) × “Keep”.")) { decisions }
                    step(2, L("Each photo becomes numbers"), L("Each line is one of \(Fmt.n(model.activeModel.dimensions)) numbers that \(model.activeModel.title) uses to describe the subject. Similar subjects get similar numbers. Sharpness, appeal, faces, brightness and contrast are added. The model does not see the date.")) { numbers }
                    step(3, L("Lichtpult looks for the border"), L("Each number gets a weight until kept and removed photos are as far apart as possible (logistic regression). Favorites and unmarked photos count weakly as “Keep”. Each photo was placed by a model that had not seen that day. The two colors have separate scales.")) { border(t) }
                    step(4, L("It checks itself"), L("While it practices, Lichtpult holds back whole days. Then it predicts what you decided on those days. It compares pairs of one kept and one removed photo. Suggestions start at \(Fmt.n(Int(Taste.minimumQuality * 100))) correct out of 100. Guessing gets 50.")) { check(t) }
                    step(5, L("This becomes a suggestion"), L("Photos that look enough like “Remove” appear under “For you”. Favorites, possible receipts and photos from the last 30 days never do. The base value is the same for all photos. It shows which way Lichtpult leans without other clues."), last: true) { example(t) }
                    Rectangle().fill(Ink.line).frame(height: 1).padding(.vertical, 24)
                    HStack(spacing: 4) { Text(L("Best photo in scenes")).font(.system(size: 14, weight: .semibold)); InfoDot(L("Lichtpult learns this separately. At first, a fixed rule uses sharpness, faces and appeal. The learned rule takes over only if it does better on other scenes.")) }.padding(.bottom, 8)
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
            HStack(spacing: 32) { tally(L("Remove"), o, Ink.grease); tally(L("Keep"), k, Ink.keep) }
    }
    private func tally(_ t: String, _ n: Int, _ c: Color) -> some View {
            HStack(spacing: 7) { Circle().fill(c).frame(width: 8, height: 8); Text(verbatim: "\(t)  \(Fmt.n(n))").font(.system(size: 15, weight: .semibold)).monospacedDigit() }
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
        Text(model.learning ? Fmt.list(L("Removed: \(Fmt.n(model.decidedOut)) of \(Fmt.n(Taste.minimumOut))"), L("Kept: \(Fmt.n(model.decidedKeep)) of \(Fmt.n(Taste.minimumKeep))")) : L("Off"))
            .font(.row).monospacedDigit().padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Ink.sunken, in: .rect(cornerRadius: 8))
    }

    // MARK: 4

    @ViewBuilder private func check(_ t: Taste?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let t, t.quality > 0 {
                Scale(value: t.quality).frame(height: 44)
                Text(Fmt.text(L("Pairs correct: \(Fmt.n(Int((t.quality * 100).rounded()))) of 100."), t.isUseful ? L("Suggestions are on.") : L("Not enough yet."))).font(.rowStrong).monospacedDigit()
            } else if t != nil { Text(L("Not enough days to check yet")).font(.row) }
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
                        Text(verbatim: "\(L("Remove"))  \(Fmt.percent(p))").font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(p >= 50 ? Ink.grease : Ink.keep)
                        if examples.count > 1 { Button(L("Another photo")) { at = (at + 1) % examples.count }.buttonStyle(PultButton()) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(L("speaks for Keep")).foregroundStyle(Ink.keep); Spacer(); Text(L("speaks for Remove")).foregroundStyle(Ink.grease) }.font(.note).padding(.leading, 142)
                        ForEach(r, id: \.name) { x in
                            HStack(spacing: 12) { Text(x.name).font(.row).lineLimit(1).minimumScaleFactor(0.75).frame(width: 130, alignment: .leading); Push(part: CGFloat(x.push / top)).frame(height: 14) }
                                .accessibilityElement(children: .ignore).accessibilityLabel("\(x.name): \(x.push > 0 ? L("speaks for Remove") : L("speaks for Keep"))")
                        }
                        let near = model.nearestDecided(id)
                        if !near.isEmpty {
                            Text(L("Your most similar decisions")).font(.note).foregroundStyle(Ink.muted).padding(.top, 8)
                            HStack(spacing: 6) { ForEach(near, id: \.id) { n in
                                Thumb(id: n.id).frame(width: 66, height: 66).clipShape(.rect(cornerRadius: 5)).overlay(alignment: .bottomTrailing) { VerdictDot(verdict: n.keep ? .keep : .out) }
                                    .accessibilityElement(children: .ignore).accessibilityLabel(n.keep ? L("Similar photo, kept") : L("Similar photo, removed"))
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
                    Text(L("Learned: \(Fmt.n(Int((r.quality * 100).rounded()))) instead of \(Fmt.n(Int((r.before * 100).rounded()))) of 100 pairs correct")).font(.rowStrong).monospacedDigit()
                    if !r.changes.more.isEmpty { Text(L("More important to you than usual: \(Fmt.list(r.changes.more))")).font(.row) }
                    if !r.changes.less.isEmpty { Text(L("Less important to you: \(Fmt.list(r.changes.less))")).font(.row) }
                } else { Text(L("The fixed rule matches your choices best")).font(.rowStrong) }
            } else if model.learning { Text(L("Scenes collected: \(Fmt.n(n)) of \(Fmt.n(PickRule.minimumGroups))")).font(.rowStrong).monospacedDigit() }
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
                    Text(L("suggested from here")).font(.note).foregroundStyle(Ink.text).lineLimit(1).frame(width: max(0, limit * g.size.width - 6), alignment: .trailing).position(x: (limit * g.size.width - 6) / 2, y: 7)
                }
            }
            HStack { Text(L("more likely stays")); Spacer(); Text(L("more likely goes")) }.font(.note).foregroundStyle(Ink.muted)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(L("Your decisions, from “more likely stays” to “more likely goes”"))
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
            Text(L("50, guessing")).lineLimit(1).frame(width: 170, alignment: .leading).position(x: 85, y: 30)
            Text(L("\(Fmt.n(Int(Taste.minimumQuality * 100))), suggestions on")).position(x: x(Taste.minimumQuality), y: 30)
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
