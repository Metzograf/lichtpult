import LichtpultKit
import SwiftUI

struct Thumb: View {
    @Environment(AppModel.self) private var model
    let id: String; var edge = 400; var fit = false
    @State private var image: NSImage?
    @State private var failed = false
    var body: some View {
        let shown = image ?? model.cached(id, edge)
        Color.clear.overlay {
            if let shown { Image(nsImage: shown).resizable().aspectRatio(contentMode: fit ? .fit : .fill) }
            else { Ink.sunken.overlay { if failed { Image(systemName: "icloud.slash").foregroundStyle(Ink.muted) } } }
        }
        .clipped()
        .overlay { if !fit { Rectangle().strokeBorder(Ink.text.opacity(0.09), lineWidth: 1) } }
        .task(id: id) { image = await model.thumbnail(id, edge); failed = image == nil }
    }
}

/// Ein Bild auf dem Kontaktbogen: Klick markiert, Doppelklick oder Leertaste öffnet die Lupe.
struct Frame: View {
    @Environment(AppModel.self) private var model
    let id: String; let list: [String]; var focused = false; var caption: String?; var keepable = false
    @State private var hover = false
    var body: some View {
        let out = model.isOut(id), item = model.byID[id]
        Thumb(id: id)
            .saturation(out ? 0.25 : 1).opacity(out ? 0.6 : 1)
            .overlay { Drawn(shape: GreaseCross(seed: id), on: out, color: Ink.grease, width: 6) }
            .overlay(alignment: .bottomLeading) {
                if let c = caption { Text(c).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3).background(.black.opacity(0.62), in: .rect(cornerRadius: 4)).padding(6) }
            }
            .overlay(alignment: .topLeading) { if item?.favorite == true { Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(.white).shadow(radius: 2).padding(7).help("Favorit") } }
            .overlay(alignment: .topTrailing) {
                if hover {
                    Button { model.show(id, in: list) } label: { Image(systemName: "plus.magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).frame(width: 26, height: 26).background(.black.opacity(0.62), in: .circle) }
                        .buttonStyle(.plain).padding(6).help("In der Lupe ansehen")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if keepable, hover, model.marks[id] != .keep {
                    Button { model.keep(id) } label: { Text("Behalten").font(.system(size: 11, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 8).frame(height: 24).background(.black.opacity(0.62), in: .capsule) }
                        .buttonStyle(.plain).padding(6).help("Behalten (K)")
                }
            }
            .clipShape(.rect(cornerRadius: 3))
            .overlay { if keepable { Drawn(shape: GreaseRing(seed: id), on: model.marks[id] == .keep, color: Ink.ochre, width: 4).padding(1) } }
            .overlay { if focused { RoundedRectangle(cornerRadius: 5).strokeBorder(Ink.accent, lineWidth: 2.5).padding(-4) } }
            .contentShape(.rect).onHover { hover = $0 }
            .animation(.easeOut(duration: 0.16), value: out)
            .accessibilityElement().accessibilityLabel("\(item?.kind == .video ? "Video" : "Bild") vom \(Fmt.day(item?.created))")
            .accessibilityValue(out ? "aussortiert" : "").accessibilityAddTraits(.isButton)
            .accessibilityAction { model.toggle(id) }
    }
}

/// Kontaktbogen mit Tastatursteuerung.
struct ContactSheet: View {
    @Environment(AppModel.self) private var model
    let ids: [String]
    /// In der Suche aus: sonst springt der Fokus beim Tippen ins Raster und ein „x“ würde ein Bild aussortieren.
    var takesFocus = true
    var caption: ((Item) -> String?)?
    @AppStorage("bildgroesse") private var size = 170.0
    @State private var cursor: String?
    @State private var columns = 5
    @FocusState private var focused: Bool
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
                    ForEach(ids, id: \.self) { id in
                        Frame(id: id, list: ids, focused: focused && cursor == id, caption: model.byID[id].flatMap { caption?($0) }, keepable: true)
                            .aspectRatio(1, contentMode: .fit).id(id)
                            .onTapGesture(count: 2) { cursor = id; model.show(id, in: ids) }
                            .simultaneousGesture(TapGesture().onEnded { cursor = id; focused = true; model.toggle(id) })
                    }
                }.padding(.horizontal, 32).padding(.top, 6).padding(.bottom, 40)
            }
            .onGeometryChange(for: Int.self) { max(2, Int(($0.size.width - 54) / (size + 10))) } action: { columns = $0 }
            .focusable().focusEffectDisabled().focused($focused).onAppear { if takesFocus { focused = true }; cursor = cursor ?? ids.first }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { k in
                let step = k.key == .leftArrow ? -1 : k.key == .rightArrow ? 1 : k.key == .upArrow ? -columns : columns
                let i = (cursor.flatMap { ids.firstIndex(of: $0) } ?? 0) + step
                if ids.indices.contains(i) { cursor = ids[i]; proxy.scrollTo(ids[i]) }
                return .handled
            }
            .onKeyPress(.space) { if let c = cursor { model.show(c, in: ids) }; return .handled }
            .onKeyPress("k") { if let c = cursor { model.keep(c) }; return .handled }
            .onKeyPress("x") { if let c = cursor { model.toggle(c) }; return .handled }
        }
    }
}

struct PageHead<Trailing: View>: View {
    let title: String; let note: String; @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.title)
                Text(note).font(.row).foregroundStyle(Ink.muted).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 20)
            HStack(spacing: 10) { trailing }.fixedSize()
        }.padding(.horizontal, 32).padding(.top, 22).padding(.bottom, 18)
    }
}

struct Empty: View {
    let title: String; let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) { Text(title).font(.system(size: 15, weight: .semibold)); Text(text).font(.row).foregroundStyle(Ink.muted).lineSpacing(3) }
            .frame(maxWidth: 420, alignment: .leading).padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
