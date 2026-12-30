import LichtpultKit
import SwiftUI

/// Was das persönliche Modell für überflüssig hält, die sichersten Fälle zuerst.
struct ForYouView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        let ready = model.taste?.isUseful == true, ids = model.forYou, open = model.undecided(ids)
        VStack(spacing: 0) {
            PageHead(title: L("For you"), note: ready ? Fmt.list(ids.count == 500 ? L("the first 500 photos") : Fmt.pictures(ids.count), Fmt.bytes(model.bytes(ids))) : "") {
                Button { model.explaining = true } label: { Image(systemName: "info.circle") }.buttonStyle(PultButton()).help(L("How Lichtpult learns")).accessibilityLabel(L("How Lichtpult learns"))
                if ready {
                    Toggle(L("With faces"), isOn: $model.forYouFaces).toggleStyle(.checkbox).font(.note).foregroundStyle(Ink.muted)
                    LessMore(value: $model.forYouLimit, range: 0.55...0.95, flipped: true)
                    if model.newSince > 0 { Button(L("Sort again")) { model.fillForYou() }.buttonStyle(PultButton()).help(L("Uses your latest decisions")) }
                    if !ids.isEmpty { PutAway(count: open.count) { model.putOut(open) } }
                }
            }
            if !model.learning {
                VStack(alignment: .leading, spacing: 14) { Text(L("Learning is off")).font(.system(size: 15, weight: .semibold)); Button(L("Turn on")) { model.learning = true }.buttonStyle(PultButton(role: .primary)) }
                    .padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if model.searchable == 0 {
                NeedsModel()
            } else {
                Questions(large: !ready)
                if ready {
                    if ids.isEmpty { Empty(title: L("Nothing certain right now"), text: L("Move the slider toward “More”.")).padding(.top, 24) }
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
                Text(L("Keep or remove?")).font(.system(size: 14, weight: .semibold))
                InfoDot(large ? L("Lichtpult makes its first suggestions after you remove \(Fmt.n(Taste.minimumOut)) and keep \(Fmt.n(Taste.minimumKeep)) photos. Your decisions on the other pages count too.") : L("Lichtpult is not sure about these photos. Your answer helps the most here."))
            }
            if model.questions.isEmpty { Text(L("No open questions")).font(.row).foregroundStyle(Ink.muted) }
            GeometryReader { g in
                HStack(spacing: 14) {
                    ForEach(model.questions.prefix(max(1, Int((g.size.width + 14) / (edge + 14)))), id: \.self) { id in
                        VStack(spacing: 8) {
                            Button { model.show(id, in: model.questions) } label: { Thumb(id: id).frame(width: edge, height: edge).clipShape(.rect(cornerRadius: 6)) }.buttonStyle(.plain).help(L("View large")).accessibilityLabel(L("Photo from \(Fmt.day(model.byID[id]?.created))"))
                            HStack(spacing: 6) {
                                verdict(L("Keep"), large, "checkmark", Ink.keep, edge) { model.answer(id, keep: true) }
                                verdict(L("Remove"), large, "xmark", Ink.grease, edge) { model.answer(id, keep: false) }
                            }
                            if large { Button(L("Skip")) { model.skip(id) }.buttonStyle(.plain).font(.note).foregroundStyle(Ink.muted) }
                        }.transition(.opacity)
                    }
                }.animation(calm ? nil : .snappy, value: model.questions)
            }.frame(height: edge + (large ? 66 : 38))
        }
        .padding(.horizontal, 32).padding(.vertical, 16)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1).padding(.horizontal, 32) }
        .overlay(alignment: .bottom) { if !large { Rectangle().fill(Ink.line).frame(height: 1).padding(.horizontal, 32) } }
    }
    private func verdict(_ t: String, _ words: Bool, _ icon: String, _ c: Color, _ edge: CGFloat, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 5) { Image(systemName: icon).font(.system(size: words ? 9.5 : 12, weight: .bold)).foregroundStyle(c); if words { Text(t).font(.system(size: 11.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75) } }.padding(.horizontal, 5)
                .frame(maxWidth: .infinity).frame(height: 28).background(Ink.pane, in: .rect(cornerRadius: 6)).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Ink.line) }.contentShape(.rect)
        }.buttonStyle(.plain).help(t).accessibilityLabel(t).frame(width: edge / 2 - 3)
    }
    private var progress: some View {
        let o = model.decidedOut, k = model.decidedKeep
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 28) { bar(L("Removed"), o, Taste.minimumOut, Ink.grease); bar(L("Kept"), k, Taste.minimumKeep, Ink.keep) }
        }.padding(.bottom, 10)
    }
    private func bar(_ t: String, _ n: Int, _ goal: Int, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(t); Spacer(); Text(n >= goal ? Fmt.n(n) : L("\(Fmt.n(n)) of \(Fmt.n(goal))")).foregroundStyle(Ink.muted).monospacedDigit() }.font(.note)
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
            Toggle(L("Learn from my decisions"), isOn: $model.learning).toggleStyle(.checkbox).font(.row)
            Spacer()
            Button { model.explaining = true } label: { Label(L("How it works"), systemImage: "info.circle") }.buttonStyle(PultButton())
        }
        fact(L("Decisions"), Fmt.list(L("\(Fmt.n(model.decidedOut)) removed"), L("\(Fmt.n(model.decidedKeep)) kept")))
        fact(L("Suggestions under “For you”"), !model.learning ? L("Off") : taste)
        if !motifs.out.isEmpty { fact(L("You tend to remove"), Fmt.list(motifs.out)) }
        if !motifs.keep.isEmpty { fact(L("You tend to keep"), Fmt.list(motifs.keep)) }
        HStack {
            Spacer()
            Button(L("Reset …")) { asking = true }.buttonStyle(PultButton()).disabled(model.decisions.isEmpty && model.lessons.isEmpty && groups == 0)
        }
        .confirmationDialog(L("Reset what was learned?"), isPresented: $asking) {
            Button(L("Reset"), role: .destructive) { model.forgetLessons() }
            Button(L("Cancel"), role: .cancel) {}
        } message: { Text(Fmt.text(L("This resets only the library or folder that is open now."), L("Your photos and the tray do not change."))) }
    }
    private var taste: String {
        guard let t = model.taste else { return L("Not enough decisions yet") }
        return t.isUseful ? L("Active") : L("No clear pattern yet")
    }
    private func fact(_ t: String, _ v: String) -> some View { HStack(alignment: .firstTextBaseline) { Text(t); Spacer(); Text(v).foregroundStyle(Ink.muted).monospacedDigit().multilineTextAlignment(.trailing) }.font(.row) }
}
