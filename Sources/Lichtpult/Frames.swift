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

/// Kontaktbogen mit Tastatursteuerung.
struct ContactSheet: View {
    @Environment(AppModel.self) private var model
    let ids: [String]
    /// In der Suche aus: sonst springt der Fokus beim Tippen ins Raster und ein „x“ würde ein Bild aussortieren.
    var takesFocus = true
    var caption: ((Item) -> String?)?
    var inTray = false
    @AppStorage("bildgroesse") private var size = 170.0
    @State private var cursor: String?
    @State private var columns = 5
    @FocusState private var focused: Bool
    /// Der Rahmen zeigt nur bei Tastaturbedienung, wo man steht. Mit der Maus sieht man das ohnehin.
    @State private var byKey = false
    @State private var keyed = Date.distantPast
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
                    ForEach(ids, id: \.self) { id in
                        Frame(id: id, list: ids, focused: focused && byKey && cursor == id, caption: model.byID[id].flatMap { caption?($0) }, inTray: inTray, onHover: { near in
                            // X und K gelten für das Bild unter der Maus. Beim Blättern mit den Pfeilen zählt die Maus kurz nicht.
                            if near, Date().timeIntervalSince(keyed) > 0.4 { cursor = id; byKey = false }
                        })
                            .aspectRatio(1, contentMode: .fit).id(id)
                    }
                }.padding(.horizontal, 32).padding(.top, 6).padding(.bottom, 40)
            }
            .onGeometryChange(for: Int.self) { max(2, Int(($0.size.width - 54) / (size + 10))) } action: { columns = $0 }
            .focusable().focusEffectDisabled().focused($focused).onAppear { if takesFocus { focused = true }; cursor = cursor ?? ids.first }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { k in
                byKey = true; keyed = Date()
                let step = k.key == .leftArrow ? -1 : k.key == .rightArrow ? 1 : k.key == .upArrow ? -columns : columns
                let i = (cursor.flatMap { ids.firstIndex(of: $0) } ?? 0) + step
                if ids.indices.contains(i) { cursor = ids[i]; proxy.scrollTo(ids[i]) }
                return .handled
            }
            .onKeyPress(.return) { if let c = cursor { model.show(c, in: ids) }; return .handled }
            .onKeyPress(.space) { if let c = cursor { model.show(c, in: ids) }; return .handled }
            .onKeyPress("k") { if let c = cursor { model.keep(c) }; return .handled }
            .onKeyPress("x") { if let c = cursor { model.toggle(c) }; return .handled }
        }
    }
}

struct PageHead<Trailing: View>: View {
    let title: String; let note: String; var back: (() -> Void)?; @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            if let back { BackButton(act: back).padding(.top, -3) }
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.title)
                Text(note).font(.row).foregroundStyle(Ink.muted).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 20)
            HStack(spacing: 10) { trailing }.fixedSize()
        }.padding(.horizontal, 32).padding(.top, 22).padding(.bottom, 18)
    }
}

/// Pfeil links neben der Überschrift, führt dorthin zurück, wo man herkam.
struct BackButton: View {
    let act: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: act) {
            Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold)).frame(width: 32, height: 32)
                .background(hover ? Ink.sunken : Ink.pane, in: .circle).overlay { Circle().strokeBorder(Ink.line) }.contentShape(.circle)
        }.buttonStyle(.plain).onHover { hover = $0 }.keyboardShortcut("[").help("Zurück (⌘[)").accessibilityLabel("Zurück")
    }
}

struct Empty: View {
    let title: String; let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) { Text(title).font(.system(size: 15, weight: .semibold)); Text(text).font(.row).foregroundStyle(Ink.muted).lineSpacing(3) }
            .frame(maxWidth: 420, alignment: .leading).padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
