import LysbordKit
import SwiftUI

struct LoupeView: View {
    @Environment(AppModel.self) private var model
    private enum Cloud { case none, loading, failed }
    @State private var shown: (version: String, image: NSImage)?
    @State private var cloud = Cloud.none
    @State private var retry = 0
    @State private var similar: [String] = []
    @State private var film = Film()
    @FocusState private var focus: Bool
    var body: some View {
        if let id = model.loupeID, let item = model.byID[id] {
            let verdict = model.verdict(id), version = model.version(id)
            HStack(spacing: 0) {
                ZStack {
                    Ink.sunken
                    // The photo itself always stays unchanged here, only the frame shows the decision.
                    if let im = (shown?.version == version ? shown?.image : nil) ?? model.cached(id, 400) {
                        Image(nsImage: im).resizable().aspectRatio(contentMode: .fit)
                            .overlay { if let p = film.player { FilmView(player: p) } }.clipShape(.rect(cornerRadius: 4))
                            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(verdict.color, lineWidth: 3).padding(-8).opacity(verdict == .open ? 0 : 1).animation(.easeOut(duration: 0.15), value: verdict) }
                            .padding(.horizontal, 64).padding(.vertical, 56)
                    } else if let p = film.player { FilmView(player: p).padding(.horizontal, 64).padding(.vertical, 56) }
                    if item.kind == .video, film.step == .still {
                        Button { film.play(id, model) } label: {
                            Image(systemName: "play.fill").font(.system(size: 24)).offset(x: 2).frame(width: 68, height: 68).background(Ink.pane, in: .circle).overlay { Circle().strokeBorder(Ink.line) }.contentShape(.circle)
                        }.buttonStyle(.plain).help(L("Play (space bar)")).accessibilityLabel(L("Play"))
                    }
                    HStack { step("chevron.left", -1, L("Previous photo")); Spacer(); step("chevron.right", 1, L("Next photo")) }.padding(14)
                }
                .overlay(alignment: .topLeading) {
                    Button { model.loupeID = nil } label: { Label(L("Close"), systemImage: "xmark") }.buttonStyle(PultButton()).padding(14).padding(.top, 20)
                }
                .overlay(alignment: .bottom) {
                    if item.kind == .video {
                        switch film.step {
                        case .still, .playing: EmptyView()
                        case .loading(let cloud): capsule { ProgressView().controlSize(.small); Text(cloud ? L("Loading from iCloud") : L("Loading")) }
                        case .offline: Button(L("Try iCloud again")) { film.play(id, model) }.buttonStyle(PultButton()).padding(12)
                        case .unplayable: capsule { Text(L("macOS cannot play this video")) }
                        }
                    } else if cloud == .loading {
                        capsule { ProgressView().controlSize(.small); Text(L("Getting sharper")) }
                    } else if cloud == .failed {
                        Button(L("Try iCloud again")) { retry += 1 }.buttonStyle(PultButton()).padding(12)
                    }
                }
                Rectangle().fill(Ink.line).frame(width: 1)
                panel(item, verdict).frame(width: 300)
            }
            .background(Ink.pane.ignoresSafeArea())
            .focusable().focusEffectDisabled().focused($focus).onAppear { focus = true }
            .onKeyPress(.escape) { model.loupeID = nil; return .handled }
            .onKeyPress(.space) { if item.kind == .video { film.toggle(id, model) } else { model.loupeID = nil }; return .handled }
            .onKeyPress(.leftArrow) { move(-1); return .handled }
            .onKeyPress(.rightArrow) { move(1); return .handled }
            .onKeyPress("x") { model.toggle(id); return .handled }
            .onKeyPress("k") { model.keep(id); return .handled }
            .onChange(of: version) { film.stop() }.onDisappear { film.stop() }
            .task(id: version) { similar = model.similar(to: id) }
            .task(id: "\(version)#\(retry)") { await load(item, version) }
        }
    }

    private func capsule<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 8) { content() }.font(.note).padding(.horizontal, 13).frame(height: 32)
            .background(Ink.pane, in: .capsule).overlay { Capsule().strokeBorder(Ink.line) }.padding(12)
    }

    /// First show what is on the Mac. If that is too small, a medium version arrives from iCloud by itself.
    private func load(_ item: Item, _ version: String) async {
        cloud = .none
        func show(_ c: CGImage) { shown = (version, NSImage(cgImage: c, size: .init(width: c.width, height: c.height))) }
        let local = await model.large(item.id, network: false)
        guard !Task.isCancelled else { return }
        if let c = local.image { show(c) }
        guard item.kind == .photo, local.isTooSmall(for: item) else { return }
        cloud = .loading
        try? await Task.sleep(for: .seconds(0.2))   // load nothing while paging quickly
        if Task.isCancelled { return }
        let big = await model.large(item.id, network: true)
        guard !Task.isCancelled else { return }
        if let c = big.image { show(c); cloud = .none } else { cloud = .failed }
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

    private func panel(_ item: Item, _ verdict: Verdict) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.day(item.created)).font(.system(size: 15, weight: .semibold))
                Text(Fmt.list(Fmt.time(item.created), item.width > 0 ? "\(item.width) × \(item.height)" : "", Fmt.bytes(item.bytes))).font(.note).foregroundStyle(Ink.muted).monospacedDigit().padding(.top, 3)
                if !item.name.isEmpty { Text(item.name).font(.note).foregroundStyle(Ink.muted).lineLimit(1).truncationMode(.middle).padding(.top, 2) }

                VerdictPicker(verdict: verdict, keep: { model.keep(item.id) }, out: { model.toggle(item.id) }).padding(.top, 20)

                if let f = model.judge.finding(for: item) {
                    HStack(spacing: 4) { Label(f.title, systemImage: f.icon).font(.rowStrong); InfoDot(f.hint) }.padding(.top, 22)
                }
                if let m = item.metrics, item.kind == .photo {
                    VStack(spacing: 13) {
                        meter(L("Sharpness"), Double(1 - min(1, model.judge.score(item))), 1 - Double(model.judge.blurLimit))
                        meter(L("Brightness"), Double(m.mean), nil)
                        meter(L("Appeal"), Double(m.aesthetic + 1) / 2, nil)
                        if let v = model.tasteValues[item.id] { meter(v > 0.6 ? L("For you: more likely remove") : v < 0.4 ? L("For you: more likely keep") : L("For you: undecided"), Double(v), nil) }
                        if m.faces > 0 { meter(L("\(m.faces) faces"), Double(m.faceQuality), nil) }
                    }.padding(.top, 24)
                    if m.analyzedPixels < 300 { HStack(spacing: 4) { Text(L("Sharpness not rated")); InfoDot(L("During the scan, only a very small preview was on this Mac.")) }.font(.note).foregroundStyle(Ink.muted).padding(.top, 10) }
                }
                if let p = model.purpose.motif[item.id].flatMap(Motif.named) {
                    Label(p.title, systemImage: "pin").font(.rowStrong).help(L("Reminder photo")).padding(.top, 24)
                }
                if !similar.isEmpty {
                    HStack { Text(L("Similar photos")).font(.rowStrong); Spacer(); Button(L("Show all")) { model.showAlike([item.id], title: L("Photo from \(Fmt.day(item.created))")) }.buttonStyle(.plain).font(.note).foregroundStyle(Ink.accent) }.padding(.top, 28).padding(.bottom, 10)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                        ForEach(similar, id: \.self) { s in
                            Button { model.show(s, in: [item.id] + similar) } label: { Thumb(id: s, edge: 160).aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 2)).overlay(alignment: .bottomTrailing) { VerdictDot(verdict: model.verdict(s)) } }
                                .buttonStyle(.plain).accessibilityLabel(L("Open similar photo"))
                        }
                    }
                }
            }.padding(22)
        }
    }
    private func meter(_ name: String, _ v: Double, _ limit: Double?) -> some View {
        VStack(spacing: 5) {
            HStack { Text(name); Spacer(); Text("\(Int((min(1, max(0, v)) * 100).rounded()))").monospacedDigit().foregroundStyle(Ink.muted) }.font(.note)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Ink.sunken)
                    Capsule().fill(limit.map { v < $0 } == true ? Ink.grease : Ink.accent).frame(width: max(4, g.size.width * min(1, max(0, v))))
                }.frame(height: 4)
                .overlay(alignment: .leading) { if let limit { Rectangle().fill(Ink.text).frame(width: 1.5, height: 10).offset(x: g.size.width * limit) } }
            }.frame(height: 4).help(limit == nil ? "" : L("Left of the line, the photo counts as blurred"))
        }.accessibilityElement(children: .combine)
    }
}
