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
    @State private var only: String?
    var body: some View {
        @Bindable var model = model
        let all = model.purpose.occasions, shown = only.map { o in all.filter { $0.motif == o } } ?? all
        let ids = shown.flatMap(\.ids), open = ids.filter { !model.isOut($0) && model.marks[$0] != .keep }
        VStack(spacing: 0) {
            PageHead(title: "Zweckfotos", note: "Bilder, die wahrscheinlich nur eine Notiz waren. Favoriten und Bilder mit Gesichtern stehen hier nie.\n\(Fmt.pictures(ids.count)), \(Fmt.bytes(model.bytes(ids)))" + (model.purpose.held.isEmpty ? "" : ". \(Fmt.n(model.purpose.held.count)) weitere sind noch zu neu, falls du sie als Nachweis brauchst.")) {
                HStack(spacing: 8) {
                    Text("Nur klare Fälle"); Slider(value: $model.purposeOptions.strictness, in: 0...1).frame(width: 110).labelsHidden().accessibilityLabel("Strenge"); Text("Auch Grenzfälle")
                }.font(.note).foregroundStyle(Ink.muted)
                if let only, let m = Motif.named(only), !ids.isEmpty { Button("Alle \(Fmt.n(open.count)) in die Ablage") { model.putOut(open) }.buttonStyle(PultButton()).disabled(open.isEmpty).help("Legt alle Vorschläge zu „\(m.title)“ in die Ablage") }
            }
            if model.siglip == nil && all.isEmpty {
                Empty(title: "Dafür fehlt das Modell", text: "Zweckfotos erkennt Lichtpult mit demselben Modell wie die Suche. Du richtest es in den Einstellungen ein.")
            } else if all.isEmpty {
                Empty(title: model.purposeReady ? "Nichts gefunden" : "Bilder werden zugeordnet", text: model.purposeReady ? "Kein Bild passt eindeutig zu einem der eingeschalteten Motive." : "Das dauert nur ein paar Sekunden.")
            } else {
                chips(all)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) { ForEach(shown) { OccasionRow(occasion: $0) } }.padding(.bottom, 40)
                }.id(only)
            }
        }
        .onAppear { model.refreshPurpose() }
        .onDisappear { model.leavePurpose() }
        .onChange(of: all.contains { $0.motif == only }) { _, still in if !still { only = nil } }
    }

    private func chips(_ all: [Occasion]) -> some View {
        var n: [String: Int] = [:]; for o in all { n[o.motif, default: 0] += o.ids.count }
        let motifs = Motif.all.filter { n[$0.id] != nil }.sorted { (n[$0.id]!, $1.id) > (n[$1.id]!, $0.id) }
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                chip(nil, "Alle Motive", n.values.reduce(0, +), "square.grid.2x2")
                ForEach(motifs) { chip($0.id, $0.title, n[$0.id]!, $0.area.icon) }
            }.padding(.horizontal, 32).padding(.bottom, 14)
        }.scrollIndicators(.never)
    }
    private func chip(_ id: String?, _ title: String, _ count: Int, _ icon: String) -> some View {
        let on = only == id
        return Button { only = id } label: {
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
        let open = items.filter { !model.isOut($0.id) && model.marks[$0.id] != .keep }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(motif?.title ?? "").font(.system(size: 14, weight: .semibold))
                Text("\(when(items)), \(Fmt.pictures(items.count)), \(Fmt.bytes(model.bytes(occasion.ids)))").font(.note).foregroundStyle(Ink.muted).monospacedDigit()
                Spacer()
                Button("Mehr davon") { model.showAlike(occasion.ids, title: motif?.title ?? "") }.buttonStyle(PultButton()).help("Sucht in der ganzen Mediathek nach ähnlichen Bildern")
                Button(open.isEmpty ? "Erledigt" : open.count == 1 ? "In die Ablage" : "Alle \(open.count) in die Ablage") { model.putOut(open.map(\.id)) }.buttonStyle(PultButton()).monospacedDigit().disabled(open.isEmpty)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { i in
                        let kept = model.marks[i.id] == .keep
                        VStack(spacing: 7) {
                            Frame(id: i.id, list: occasion.ids)
                                .frame(width: 150 * min(1.6, max(0.62, CGFloat(max(1, i.width)) / CGFloat(max(1, i.height)))), height: 150)
                                .overlay { Drawn(shape: GreaseRing(seed: i.id), on: kept, color: Ink.ochre, width: 4).padding(-5) }
                                .onTapGesture { model.toggle(i.id) }
                            Button(kept ? "Bleibt" : "Behalten") { model.keep(i.id) }.buttonStyle(.plain).font(kept ? .system(size: 11.5, weight: .semibold) : .note).foregroundStyle(kept ? Ink.text : Ink.accent)
                                .help(kept ? "Noch einmal klicken hebt „Behalten“ auf" : "Bleibt und wird nicht mehr vorgeschlagen")
                        }
                    }
                }.padding(.horizontal, 32).padding(.vertical, 8)
            }.frame(height: 194).scrollIndicators(.automatic).padding(.horizontal, -32)
        }
        .padding(.horizontal, 32).padding(.vertical, 16)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1).padding(.horizontal, 32) }
    }
    private func when(_ i: [Item]) -> String {
        if let y = occasion.year { return "einzeln aufgenommen \(String(y))" }
        guard let a = i.first?.created, let b = i.last?.created else { return "Ohne Datum" }
        if !Calendar.current.isDate(a, inSameDayAs: b) { return "\(Fmt.day(a)) bis \(Fmt.day(b))" }
        return "\(Fmt.day(a)), \(Fmt.time(a))" + (Fmt.time(a) == Fmt.time(b) ? "" : " bis \(Fmt.time(b))")
    }
}

/// Alles, was den Bildern eines Stapels ähnelt, aus der ganzen Mediathek.
struct AlikeView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        let ids = model.alike.ids, open = ids.filter { !model.isOut($0) && model.marks[$0] != .keep }
        VStack(spacing: 0) {
            PageHead(title: "Mehr davon", note: "Ähnlich wie „\(model.alike.title)“, die ähnlichsten zuerst. Favoriten\(model.alike.faces ? "" : ", Bilder mit Gesichtern") und Neues, das noch als Nachweis dienen könnte, fehlen hier.\n\(Fmt.pictures(ids.count)), \(Fmt.bytes(model.bytes(ids)))") {
                HStack(spacing: 8) {
                    Text("Sehr ähnlich"); Slider(value: $model.alikeReach, in: 0...1).frame(width: 110).labelsHidden().accessibilityLabel("Ähnlichkeit"); Text("Weiter gefasst")
                }.font(.note).foregroundStyle(Ink.muted)
                Button("Zurück") { model.section = model.alike.from }.buttonStyle(PultButton())
                if !ids.isEmpty { Button("Alle \(Fmt.n(open.count)) in die Ablage") { model.putOut(open) }.buttonStyle(PultButton()).disabled(open.isEmpty) }
            }
            if ids.isEmpty { Empty(title: "Sonst nichts Ähnliches", text: "Schieb den Regler nach rechts, um weiter zu suchen.") }
            else { ContactSheet(ids: ids) { i in i.created.map { $0.formatted(.dateTime.month(.abbreviated).year().locale(Fmt.de)) } } }
        }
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
                            Text(m.title) + Text(m.holdMonths > 1 ? "  ab \(m.holdMonths) Monaten" : "").foregroundStyle(Ink.muted)
                        }.toggleStyle(.checkbox).font(.row)
                    }
                }
            }
        }
    }
}
