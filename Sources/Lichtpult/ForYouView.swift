import LichtpultKit
import SwiftUI

/// Was das persönliche Modell für überflüssig hält, die sichersten Fälle zuerst.
struct ForYouView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        let ready = model.taste?.isUseful == true, ids = model.forYou, open = model.undecided(ids)
        VStack(spacing: 0) {
            PageHead(title: "Für dich", note: ready ? "\(Fmt.pictures(ids.count))\(ids.count == 500 ? " (die ersten)" : ""), \(Fmt.bytes(model.bytes(ids)))" : "") {
                Button { model.explaining = true } label: { Image(systemName: "info.circle") }.buttonStyle(PultButton()).help("So lernt Lichtpult").accessibilityLabel("So lernt Lichtpult")
                if ready {
                    Toggle("Mit Gesichtern", isOn: $model.forYouFaces).toggleStyle(.checkbox).font(.note).foregroundStyle(Ink.muted)
                    LessMore(value: $model.forYouLimit, range: 0.55...0.95, flipped: true)
                    if model.newSince > 0 { Button("Neu sortieren") { model.fillForYou() }.buttonStyle(PultButton()).help("Berücksichtigt deine letzten Entscheidungen") }
                    if !ids.isEmpty { PutAway(count: open.count) { model.putOut(open) } }
                }
            }
            if !model.learning {
                VStack(alignment: .leading, spacing: 14) { Text("Lernen ist aus").font(.system(size: 15, weight: .semibold)); Button("Einschalten") { model.learning = true }.buttonStyle(PultButton(role: .primary)) }
                    .padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if model.searchable == 0 {
                NeedsModel()
            } else {
                Questions(large: !ready)
                if ready {
                    if ids.isEmpty { Empty(title: "Gerade nichts Sicheres", text: "Schieb den Regler auf „Mehr“.").padding(.top, 24) }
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
            HStack(spacing: 4) {
                Text("Behalten oder weg?").font(.system(size: 14, weight: .semibold))
                InfoDot(large ? "Ab \(Taste.minimumOut) weggelegten und \(Taste.minimumKeep) behaltenen Bildern versucht Lichtpult erste Vorschläge. Deine Entscheidungen auf den anderen Seiten zählen mit." : "Bei diesen Bildern ist sich Lichtpult unsicher. Deine Antwort hilft ihm am meisten.")
            }
            if model.questions.isEmpty { Text("Keine offenen Fragen").font(.row).foregroundStyle(Ink.muted) }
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
        let o = model.decidedOut, k = model.decidedKeep
        return VStack(alignment: .leading, spacing: 10) {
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
            Button { model.explaining = true } label: { Label("So funktioniert es", systemImage: "info.circle") }.buttonStyle(PultButton())
        }
        fact("Entscheidungen", "\(Fmt.n(model.decidedOut)) weg, \(Fmt.n(model.decidedKeep)) behalten")
        fact("Vorschläge unter „Für dich“", !model.learning ? "Aus" : taste)
        if !motifs.out.isEmpty { fact("Kommt bei dir eher weg", motifs.out.joined(separator: ", ")) }
        if !motifs.keep.isEmpty { fact("Behältst du eher", motifs.keep.joined(separator: ", ")) }
        HStack {
            Spacer()
            Button("Zurücksetzen …") { asking = true }.buttonStyle(PultButton()).disabled(model.decisions.isEmpty && model.lessons.isEmpty && groups == 0)
        }
        .confirmationDialog("Gelerntes zurücksetzen?", isPresented: $asking) {
            Button("Zurücksetzen", role: .destructive) { model.forgetLessons() }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Deine Bilder und die Ablage bleiben unverändert.") }
    }
    private var taste: String {
        guard let t = model.taste else { return "Noch zu wenige Entscheidungen" }
        return t.isUseful ? "Aktiv" : "Noch kein klares Muster"
    }
    private func fact(_ t: String, _ v: String) -> some View { HStack(alignment: .firstTextBaseline) { Text(t); Spacer(); Text(v).foregroundStyle(Ink.muted).monospacedDigit().multilineTextAlignment(.trailing) }.font(.row) }
}
