import LichtpultKit
import SwiftUI

struct LoupeView: View {
    @Environment(AppModel.self) private var model
    @State private var image: NSImage?
    @State private var inCloud = false
    @State private var loading = false
    @State private var similar: [String] = []
    @FocusState private var focus: Bool
    var body: some View {
        if let id = model.loupeID, let item = model.byID[id] {
            let out = model.isOut(id)
            HStack(spacing: 0) {
                ZStack {
                    Ink.sunken
                    if let im = image ?? model.cached(id, 400) {
                        Image(nsImage: im).resizable().aspectRatio(contentMode: .fit)
                            .saturation(out ? 0.3 : 1).opacity(out ? 0.65 : 1)
                            .overlay { Drawn(shape: GreaseCross(seed: id), on: out, color: Ink.grease, width: 12) }
                            .padding(36)
                    }
                    HStack { step("chevron.left", -1, "Vorheriges Bild"); Spacer(); step("chevron.right", 1, "Nächstes Bild") }.padding(14)
                }
                .overlay(alignment: .topLeading) {
                    Button { model.loupeID = nil } label: { Label("Schließen", systemImage: "xmark") }.buttonStyle(PultButton()).padding(14).padding(.top, 20)
                }
                .overlay(alignment: .bottom) {
                    if item.kind == .video { Text("Standbild aus dem Video").font(.note).foregroundStyle(Ink.muted).padding(12) }
                    else if inCloud {
                        Button(loading ? "Wird geladen" : "Nur Vorschau. Original aus iCloud laden") { Task { await load(id, network: true) } }.buttonStyle(PultButton()).disabled(loading).padding(14)
                    }
                }
                Rectangle().fill(Ink.line).frame(width: 1)
                panel(item, out).frame(width: 300)
            }
            .background(Ink.pane.ignoresSafeArea())
            .focusable().focusEffectDisabled().focused($focus).onAppear { focus = true }
            .onKeyPress(.escape) { model.loupeID = nil; return .handled }
            .onKeyPress(.space) { model.loupeID = nil; return .handled }
            .onKeyPress(.leftArrow) { move(-1); return .handled }
            .onKeyPress(.rightArrow) { move(1); return .handled }
            .onKeyPress("x") { model.toggle(id); return .handled }
            .onKeyPress("k") { model.keep(id); return .handled }
            .task(id: id) { image = nil; similar = model.similar(to: id); await load(id, network: false) }
        }
    }

    private func load(_ id: String, network: Bool) async {
        loading = true; defer { loading = false }
        let r = await model.large(id, network: network)
        guard !Task.isCancelled, model.loupeID == id else { return }
        inCloud = r.inCloud
        if let c = r.image { image = NSImage(cgImage: c, size: .init(width: c.width, height: c.height)) }
    }
    private func move(_ d: Int) {
        guard let id = model.loupeID, let i = model.loupe.firstIndex(of: id), model.loupe.indices.contains(i + d) else { return }
        model.loupeID = model.loupe[i + d]
    }
    private func step(_ icon: String, _ d: Int, _ label: String) -> some View {
        let i = model.loupeID.flatMap { model.loupe.firstIndex(of: $0) } ?? 0
        return Button { move(d) } label: { Image(systemName: icon).font(.system(size: 15, weight: .semibold)).frame(width: 36, height: 36).background(Ink.pane, in: .circle).overlay { Circle().strokeBorder(Ink.line) } }
            .buttonStyle(.plain).accessibilityLabel(label).opacity(model.loupe.indices.contains(i + d) ? 1 : 0)
    }

    private func panel(_ item: Item, _ out: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.day(item.created)).font(.system(size: 15, weight: .semibold))
                Text([Fmt.time(item.created), item.width > 0 ? "\(item.width) × \(item.height)" : "", Fmt.bytes(item.bytes)].filter { !$0.isEmpty }.joined(separator: ", ")).font(.note).foregroundStyle(Ink.muted).monospacedDigit().padding(.top, 3)
                if !item.name.isEmpty { Text(item.name).font(.note).foregroundStyle(Ink.muted).lineLimit(1).truncationMode(.middle).padding(.top, 2) }

                VStack(spacing: 8) {
                    Button { model.toggle(item.id) } label: { wide(out ? "Zurücklegen" : "In die Ablage", "X") }.buttonStyle(PultButton(role: out ? .plain : .danger))
                    Button { model.keep(item.id) } label: { wide(model.marks[item.id] == .keep ? "Behalten, geschützt" : "Behalten", "K") }.buttonStyle(PultButton()).help("Geschützte Bilder werden bei Sammelaktionen übersprungen")
                }.padding(.top, 20)

                if let f = model.judge.finding(for: item) {
                    VStack(alignment: .leading, spacing: 4) { Text(f.title).font(.rowStrong); Text(f.hint).font(.row).foregroundStyle(Ink.muted).lineSpacing(2) }.padding(.top, 24)
                }
                if let m = item.metrics, item.kind == .photo {
                    VStack(spacing: 13) {
                        meter("Schärfe", Double(1 - min(1, Judge.blurScore(m))), 1 - Double(model.judge.blurLimit))
                        meter("Helligkeit", Double(m.mean), nil)
                        meter("Bildwirkung", Double(m.aesthetic + 1) / 2, nil)
                        if let v = model.tasteValues[item.id] { meter(v > 0.6 ? "Für dich eher weg" : v < 0.4 ? "Für dich eher behalten" : "Für dich unentschieden", Double(v), nil) }
                        if m.faces > 0 { meter(m.faces == 1 ? "Gesicht" : "\(m.faces) Gesichter", Double(m.faceQuality), nil) }
                    }.padding(.top, 24)
                    if m.analyzedPixels < 300 { Text("Es lag nur eine Minivorschau vor. Die Schärfe wurde deshalb nicht bewertet.").font(.note).foregroundStyle(Ink.muted).padding(.top, 10) }
                }
                if let p = model.purpose.motif[item.id].flatMap(Motif.named) {
                    VStack(alignment: .leading, spacing: 4) { Text("Zweckfoto: \(p.title)").font(.rowStrong); Text("Wahrscheinlich nur zum Merken aufgenommen.").font(.row).foregroundStyle(Ink.muted) }.padding(.top, 24)
                }
                if !similar.isEmpty {
                    HStack { Text("Ähnliche Bilder").font(.rowStrong); Spacer(); Button("Alle zeigen") { model.showAlike([item.id], title: "Bild vom \(Fmt.day(item.created))") }.buttonStyle(.plain).font(.note).foregroundStyle(Ink.accent) }.padding(.top, 28).padding(.bottom, 10)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                        ForEach(similar, id: \.self) { s in
                            Button { model.show(s, in: [item.id] + similar) } label: { Thumb(id: s, edge: 160).aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 2)).overlay { Drawn(shape: GreaseCross(seed: s), on: model.isOut(s), color: Ink.grease, width: 3) } }
                                .buttonStyle(.plain).accessibilityLabel("Ähnliches Bild öffnen")
                        }
                    }
                }
            }.padding(22)
        }
    }
    private func wide(_ t: String, _ key: String) -> some View { HStack { Text(t); Spacer(); Text(key).opacity(0.65) }.frame(width: 232) }
    private func meter(_ name: String, _ v: Double, _ limit: Double?) -> some View {
        VStack(spacing: 5) {
            HStack { Text(name); Spacer(); Text("\(Int((min(1, max(0, v)) * 100).rounded()))").monospacedDigit().foregroundStyle(Ink.muted) }.font(.note)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Ink.sunken)
                    Capsule().fill(limit.map { v < $0 } == true ? Ink.grease : Ink.accent).frame(width: max(4, g.size.width * min(1, max(0, v))))
                }.frame(height: 4)
                .overlay(alignment: .leading) { if let limit { Rectangle().fill(Ink.text).frame(width: 1.5, height: 10).offset(x: g.size.width * limit) } }
            }.frame(height: 4).help(limit == nil ? "" : "Links vom Strich gilt das Bild als unscharf")
        }.accessibilityElement(children: .combine)
    }
}
