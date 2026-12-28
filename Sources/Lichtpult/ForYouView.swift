import LichtpultKit
import SwiftUI

/// Was das persönliche Modell für überflüssig hält, die sichersten Fälle zuerst.
struct ForYouView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        let ready = model.taste?.isUseful == true, ids = model.forYou, open = ids.filter { model.marks[$0] == nil }
        VStack(spacing: 0) {
            PageHead(title: "Für dich", note: ready
                     ? "Bilder, die du nach deinen bisherigen Entscheidungen wahrscheinlich nicht brauchst, die sichersten zuerst. Favoriten und Neues fehlen hier.\n\(Fmt.pictures(ids.count))\(ids.count == 500 ? " (die ersten)" : ""), \(Fmt.bytes(model.bytes(ids)))"
                     : "Lichtpult lernt hier, was du behältst und was wegkann.") {
                Button { model.explaining = true } label: { Image(systemName: "info.circle") }.buttonStyle(PultButton()).help("So lernt Lichtpult").accessibilityLabel("So lernt Lichtpult")
                if ready {
                    Toggle("Mit Gesichtern", isOn: $model.forYouFaces).toggleStyle(.checkbox).font(.note).foregroundStyle(Ink.muted)
                    HStack(spacing: 8) { Text("Mehr zeigen"); Slider(value: $model.forYouLimit, in: 0.55...0.95).frame(width: 90).labelsHidden().accessibilityLabel("Sicherheit"); Text("Nur sichere") }.font(.note).foregroundStyle(Ink.muted)
                    if model.newSince > 0 { Button("Neu sortieren") { model.fillForYou() }.buttonStyle(PultButton()).help("Berücksichtigt deine letzten Entscheidungen") }
                    if !ids.isEmpty { Button(Fmt.all(open.count)) { model.putOut(open) }.buttonStyle(PultButton()).disabled(open.isEmpty) }
                }
            }
            if !model.learning {
                VStack(alignment: .leading, spacing: 14) { Text("Das Lernen ist ausgeschaltet.").font(.system(size: 15, weight: .semibold)); Button("Lernen einschalten") { model.learning = true }.buttonStyle(PultButton(role: .primary)) }
                    .padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if model.searchable == 0 {
                Empty(title: "Dafür fehlen die Bildvektoren", text: "Richte in den Einstellungen das Modell ein. Nach dem Scan kann Lichtpult aus deinen Entscheidungen lernen.")
            } else {
                Questions(large: !ready)
                if ready {
                    if ids.isEmpty { Empty(title: "Gerade nichts Sicheres", text: "Schieb den Regler nach links, um auch unsichere Vorschläge zu sehen.").padding(.top, 24) }
                    else { ContactSheet(ids: ids).padding(.top, 14) }
                } else { Spacer() }
            }
        }
        .onAppear { model.fillForYou() }
    }
}

/// Ein paar Bilder zum schnellen Entscheiden. Gefragt wird, was dem Modell am meisten hilft.
private struct Questions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    let large: Bool
    var body: some View {
        let edge: CGFloat = large ? 190 : 136
        VStack(alignment: .leading, spacing: 14) {
            if large { progress }
            HStack(alignment: .firstTextBaseline) {
                Text(large ? "Brauchst du diese Bilder noch?" : "Hier ist sich Lichtpult unsicher").font(.system(size: 14, weight: .semibold))
                if !large { Text("Deine Antwort hilft am meisten.").font(.note).foregroundStyle(Ink.muted) }
            }
            if model.questions.isEmpty { Text("Gerade gibt es keine offenen Fragen.").font(.row).foregroundStyle(Ink.muted) }
            GeometryReader { g in
                HStack(spacing: 14) {
                    ForEach(model.questions.prefix(max(1, Int((g.size.width + 14) / (edge + 14)))), id: \.self) { id in
                        VStack(spacing: 8) {
                            Button { model.show(id, in: model.questions) } label: { Thumb(id: id).frame(width: edge, height: edge).clipShape(.rect(cornerRadius: 6)) }.buttonStyle(.plain).help("Groß ansehen").accessibilityLabel("Bild vom \(Fmt.day(model.byID[id]?.created)) ansehen")
                            HStack(spacing: 6) {
                                verdict("Behalten", "checkmark", Ink.keep, edge) { model.answer(id, keep: true) }
                                verdict("Weg", "xmark", Ink.grease, edge) { model.answer(id, keep: false) }
                            }
                            if large { Button("Überspringen") { model.skip(id) }.buttonStyle(.plain).font(.note).foregroundStyle(Ink.muted) }
                        }.transition(.opacity)
                    }
                }.animation(calm ? nil : .snappy, value: model.questions)
            }.frame(height: edge + (large ? 66 : 38))
        }
        .padding(.horizontal, 32).padding(.vertical, 16)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1).padding(.horizontal, 32) }
        .overlay(alignment: .bottom) { if !large { Rectangle().fill(Ink.line).frame(height: 1).padding(.horizontal, 32) } }
    }
    private func verdict(_ t: String, _ icon: String, _ c: Color, _ edge: CGFloat, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 9.5, weight: .bold)).foregroundStyle(c); Text(t).font(.system(size: 11.5, weight: .medium)).lineLimit(1).fixedSize() }
                .frame(maxWidth: .infinity).frame(height: 28).background(Ink.pane, in: .rect(cornerRadius: 6)).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Ink.line) }.contentShape(.rect)
        }.buttonStyle(.plain).frame(width: t == "Weg" ? edge * 0.37 : edge * 0.63 - 6)
    }
    private var progress: some View {
        let o = model.decidedOut, k = model.decidedKeep, enough = o >= Taste.minimumOut && k >= Taste.minimumKeep
        return VStack(alignment: .leading, spacing: 10) {
            Text(enough ? "Deine Entscheidungen ergeben noch kein klares Muster. Mit jeder weiteren wird es deutlicher." : "Ab \(Taste.minimumOut) weggelegten und \(Taste.minimumKeep) behaltenen Bildern kann Lichtpult einen ersten Vorschlag machen. Was du auf den anderen Seiten entscheidest, zählt mit.")
                .font(.system(size: 14)).lineSpacing(3).frame(maxWidth: 620, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 28) { bar("Weggelegt", o, Taste.minimumOut, Ink.grease); bar("Behalten", k, Taste.minimumKeep, Ink.keep) }
        }.padding(.bottom, 10)
    }
    private func bar(_ t: String, _ n: Int, _ goal: Int, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(t); Spacer(); Text(n >= goal ? Fmt.n(n) : "\(n) von \(goal)").foregroundStyle(Ink.muted).monospacedDigit() }.font(.note)
            ZStack(alignment: .leading) { Capsule().fill(Ink.sunken); Capsule().fill(c).frame(width: 200 * min(1, CGFloat(n) / CGFloat(goal))) }.frame(width: 200, height: 4)
        }.frame(width: 200).accessibilityElement(children: .combine)
    }
}

/// Was gelernt wurde, und der Schalter dafür.
struct LearnSettings: View {
    @Environment(AppModel.self) private var model
    @State private var asking = false
    var body: some View {
        @Bindable var model = model
        let groups = model.preferences.count, motifs = model.tasteMotifs
        HStack {
            Toggle("Aus meinen Entscheidungen lernen", isOn: $model.learning).toggleStyle(.checkbox).font(.row)
            Spacer()
            Button { model.explaining = true } label: { Label("So lernt Lichtpult", systemImage: "info.circle") }.buttonStyle(PultButton())
        }
        fact("Entscheidungen", "\(Fmt.n(model.decidedOut)) weg, \(Fmt.n(model.decidedKeep)) behalten")
        fact("Vorschläge unter „Für dich“", !model.learning ? "Aus" : taste)
        if !motifs.out.isEmpty { fact("Kommt bei dir eher weg", motifs.out.joined(separator: ", ")) }
        if !motifs.keep.isEmpty { fact("Behältst du eher", motifs.keep.joined(separator: ", ")) }
        fact("Bestes Bild in Strecken", !model.learning ? "Feste Bewertung" : pick(groups))
        if model.learning, let r = model.pickRule, r.isBetter {
            if !r.changes.more.isEmpty { fact("Dir wichtiger als üblich", r.changes.more.joined(separator: ", ")) }
            if !r.changes.less.isEmpty { fact("Dir weniger wichtig", r.changes.less.joined(separator: ", ")) }
        }
        HStack {
            Text("Gespeichert sind Bildvektoren, Messwerte und der Aufnahmetag. Ist ein Bild gelöscht, bleibt das ohne Verweis auf das Bild erhalten.").font(.note).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Gelerntes zurücksetzen …") { asking = true }.buttonStyle(PultButton()).disabled(model.decisions.isEmpty && model.lessons.isEmpty && groups == 0)
        }
        .confirmationDialog("Gelerntes zurücksetzen?", isPresented: $asking) {
            Button("Zurücksetzen", role: .destructive) { model.forgetLessons() }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Lichtpult vergisst, was es aus deinen Entscheidungen gelernt hat. Deine Bilder, die Ablage und behaltene Bilder ändern sich nicht.") }
    }
    private var taste: String {
        guard let t = model.taste else { return "Noch zu wenige Entscheidungen" }
        return t.isUseful ? "Aktiv, ordnet \(Int((t.quality * 100).rounded())) von 100 Bildpaaren richtig" : "Noch kein klares Muster"
    }
    private func pick(_ n: Int) -> String {
        guard let r = model.pickRule else { return "Feste Bewertung, \(n) von \(PickRule.minimumGroups) Strecken gesammelt" }
        return r.isBetter ? "Gelernt, trifft \(Int((r.quality * 100).rounded())) statt \(Int((r.before * 100).rounded())) von 100 Paaren" : "Feste Bewertung, sie trifft deine Wahl schon am besten"
    }
    private func fact(_ t: String, _ v: String) -> some View { HStack(alignment: .firstTextBaseline) { Text(t); Spacer(); Text(v).foregroundStyle(Ink.muted).monospacedDigit().multilineTextAlignment(.trailing) }.font(.row) }
}
