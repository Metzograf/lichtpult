import LichtpultKit
import SwiftUI

extension Motif.Area {
    var icon: String {
        switch self { case .car: "car"; case .shopping: "cart"; case .home: "wrench.and.screwdriver"; case .notes: "note.text"; case .travel: "signpost.right"; case .chance: "dice" }
    }
}

/// Fotos, die nur eine Notiz waren: nach Anlass gestapelt, nach Motiv filterbar.
struct PurposeView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        let only = model.purposeOnly
        let all = model.purpose.occasions, shown = only.map { o in all.filter { $0.motif == o } } ?? all
        let ids = shown.flatMap(\.ids), open = model.undecided(ids)
        VStack(spacing: 0) {
            PageHead(title: L("Reminder photos"), note: Fmt.list(Fmt.pictures(ids.count), Fmt.bytes(model.bytes(ids))), info: Fmt.text(L("Photos that were probably just a note. Favorites and photos with faces never appear here."), model.purpose.held.isEmpty ? "" : L("\(model.purpose.held.count) more photos are still new and may serve as proof. They appear later."))) {
                LessMore(value: $model.purposeOptions.strictness, range: 0...1)
                if only != nil, !ids.isEmpty { PutAway(count: open.count) { model.putOut(open) } }
            }
            if model.siglip == nil && all.isEmpty {
                NeedsModel()
            } else if all.isEmpty {
                Empty(title: model.purposeReady ? L("Nothing found") : L("Sorting photos"))
            } else {
                chips(all)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) { ForEach(shown) { OccasionRow(occasion: $0).id($0.id) } }.padding(.bottom, 40)
                    }.id(only)
                    .task {   // nach „Mehr davon“ wieder an derselben Stelle
                        guard let a = model.purposeAnchor else { return }
                        for wait in [0.05, 0.5] { try? await Task.sleep(for: .seconds(wait)); proxy.scrollTo(a, anchor: .top) }
                        model.purposeAnchor = nil
                    }
                }
            }
        }
        .onAppear { model.refreshPurpose() }
        .onDisappear { model.leavePurpose() }
        .onChange(of: all.contains { $0.motif == only }) { _, still in if !still { model.purposeOnly = nil } }
    }

    private func chips(_ all: [Occasion]) -> some View {
        var n: [String: Int] = [:]; for o in all { n[o.motif, default: 0] += o.ids.count }
        let motifs = Motif.all.filter { n[$0.id] != nil }.sorted { (n[$0.id]!, $1.id) > (n[$1.id]!, $0.id) }
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                chip(nil, L("All subjects"), n.values.reduce(0, +), "square.grid.2x2")
                ForEach(motifs) { chip($0.id, $0.title, n[$0.id]!, $0.area.icon) }
            }.padding(.horizontal, 32).padding(.bottom, 14)
        }.scrollIndicators(.never)
    }
    private func chip(_ id: String?, _ title: String, _ count: Int, _ icon: String) -> some View {
        let on = model.purposeOnly == id
        return Button { model.purposeOnly = id } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11)).foregroundStyle(on ? Ink.accent : Ink.muted)
                Text(title).font(on ? .rowStrong : .row)
                Text(Fmt.n(count)).font(.note).foregroundStyle(Ink.muted).monospacedDigit()
            }
            .padding(.horizontal, 11).frame(height: 30)
            .background(on ? Ink.accent.opacity(0.11) : Ink.pane, in: .rect(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(on ? Ink.accent.opacity(0.5) : Ink.line) }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct OccasionRow: View {
    @Environment(AppModel.self) private var model
    let occasion: Occasion
    var body: some View {
        let items = occasion.ids.compactMap { model.byID[$0] }, motif = Motif.named(occasion.motif)
        let open = model.undecided(items.map(\.id))
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(motif?.title ?? "").font(.system(size: 14, weight: .semibold))
                Text(Fmt.list(when(items), Fmt.pictures(items.count))).font(.note).foregroundStyle(Ink.muted).monospacedDigit()
                Spacer()
                Button(L("More like this")) { model.purposeAnchor = occasion.id; model.showAlike(occasion.ids, title: motif?.title ?? "") }.buttonStyle(PultButton()).help(L("Looks for similar photos in the whole library"))
                PutAway(count: open.count) { model.putOut(open) }
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { i in
                        Frame(id: i.id, list: occasion.ids)
                            .frame(width: 170 * min(1.6, max(0.62, CGFloat(max(1, i.width)) / CGFloat(max(1, i.height)))), height: 170)
                    }
                }.padding(.horizontal, 32).padding(.vertical, 8)
            }.frame(height: 186).scrollIndicators(.automatic).padding(.horizontal, -32)
        }
        .padding(.horizontal, 32).padding(.vertical, 16)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1).padding(.horizontal, 32) }
    }
    private func when(_ i: [Item]) -> String {
        if let y = occasion.year { return L("taken one by one in \(String(y))") }
        return Fmt.when(i.first?.created, i.last?.created)
    }
}

/// Alles, was den Bildern eines Stapels ähnelt, aus der ganzen Mediathek.
struct AlikeView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        let ids = model.alike.ids, open = model.undecided(ids)
        VStack(spacing: 0) {
            PageHead(title: L("More like this"), note: Fmt.list(model.alike.title, Fmt.pictures(ids.count), Fmt.bytes(model.bytes(ids))), info: Fmt.text(L("The most similar photos come first."), model.alike.faces ? L("Not shown: favorites, and new photos that may still serve as proof.") : L("Not shown: favorites, photos with faces, and new photos that may still serve as proof.")), back: { model.goBack() }) {
                LessMore(value: $model.alikeReach, range: 0...1)
                if !ids.isEmpty { PutAway(count: open.count) { model.putOut(open) } }
            }
            if ids.isEmpty { Empty(title: L("Nothing else is similar"), text: L("Move the slider toward “More”.")) }
            else { ContactSheet(ids: ids, caption: { i in i.created.map { $0.formatted(.dateTime.month(.abbreviated).year()) } }) }
        }
    }
}

/// Steht überall dort, wo ohne Modell nichts zu sehen ist, und führt direkt dorthin.
struct NeedsModel: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { Text(L("This needs the model")).font(.system(size: 15, weight: .semibold)); Button(L("Set up model")) { model.section = .settings }.buttonStyle(PultButton(role: .primary)) }
            .padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Welche Motive vorgeschlagen werden, in den Einstellungen.
struct MotifPicker: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        ForEach(Motif.Area.allCases) { a in
            VStack(alignment: .leading, spacing: 7) {
                Text(a.title).font(.rowStrong)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 7) {
                    ForEach(Motif.all.filter { $0.area == a }) { m in
                        Toggle(isOn: Binding(get: { model.purposeOptions.enabled.contains(m.id) }, set: { if $0 { model.purposeOptions.enabled.insert(m.id) } else { model.purposeOptions.enabled.remove(m.id) } })) {
                            Text("\(Text(verbatim: m.title))\(Text(verbatim: m.holdMonths > 1 ? "  " + L("after \(m.holdMonths) months") : "").foregroundStyle(Ink.muted))")
                        }.toggleStyle(.checkbox).font(.row)
                    }
                }
            }
        }
    }
}
