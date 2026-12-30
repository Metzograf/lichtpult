import LichtpultKit
import SwiftUI

// MARK: Übersicht

struct Overview: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let defects = Finding.allCases.filter(\.isDefect).flatMap { model.findings[$0] ?? [] }
        let extra = (model.series + model.duplicates).flatMap(model.surplus)
        let all = Array(Set(defects + extra))
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if model.scanning, model.progress.done < model.progress.total || model.progress.total == 0 {
                    ScanHeader(found: all.count, bytes: model.bytes(all))
                } else {
                    Text(headline(all)).font(.display).lineSpacing(3).fixedSize(horizontal: false, vertical: true).contentTransition(.numericText())
                    if !model.items.isEmpty { Text(L("\(Fmt.bytes(model.bytes(all))) of \(Fmt.bytes(model.items.reduce(0) { $0 + $1.bytes }))")).font(.system(size: 14)).foregroundStyle(Ink.muted).monospacedDigit().padding(.top, 8) }
                }
                if !model.months.isEmpty { Timeline().padding(.top, 30) }
                VStack(spacing: 0) {
                    ForEach(rows, id: \.title) { r in Strip(row: r) }
                }.padding(.top, 34)
            }.padding(.horizontal, 32).padding(.top, 26).padding(.bottom, 40)
        }
    }
    private func headline(_ ids: [String]) -> String {
        if model.items.isEmpty { return model.scanning ? L("The first photos are on their way") : L("There are no photos here yet") }
        if ids.isEmpty { return L("Nothing to sort out so far") }
        return L("\(ids.count) photos could go")
    }
    struct Row { let title: String; let ids: [String]; let count: String; let target: Section }
    private var rows: [Row] {
        var r: [Row] = []
        for f in Finding.allCases where f.isDefect { if let i = model.findings[f], !i.isEmpty { r.append(.init(title: f.title, ids: i, count: Fmt.pictures(i.count), target: .finding(f))) } }
        if !model.series.isEmpty { r.append(.init(title: L("Scenes"), ids: model.series.flatMap(\.ids), count: Fmt.scenes(model.series.count), target: .series)) }
        if !model.duplicates.isEmpty { r.append(.init(title: L("Duplicates"), ids: model.duplicates.flatMap(\.ids), count: Fmt.groups(model.duplicates.count), target: .duplicates)) }
        if !model.purpose.motif.isEmpty { r.append(.init(title: L("Reminder photos"), ids: model.purpose.occasions.flatMap(\.ids), count: Fmt.pictures(model.purpose.motif.count), target: .purpose)) }
        for f in [Finding.bigVideo, .screenshot, .document] { if let i = model.findings[f], !i.isEmpty { r.append(.init(title: f.title, ids: i, count: f == .bigVideo ? Fmt.videos(i.count) : Fmt.pictures(i.count), target: .finding(f))) } }
        return r
    }
}

/// Solange der Scan läuft: Fortschritt, die gerade angesehenen Bilder und was schon gefunden ist.
private struct ScanHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    let found: Int; let bytes: Int64
    var body: some View {
        let p = model.progress, share = p.total > 0 ? Double(p.done) / Double(p.total) : 0
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.total == 0 ? L("Counting your photos") : L("\(Fmt.n(p.done)) of \(Fmt.n(p.total)) checked")).font(.display).monospacedDigit().contentTransition(.numericText())
                Spacer()
                if let r = p.remaining { Text(Fmt.left(r)).font(.system(size: 14)).foregroundStyle(Ink.muted).monospacedDigit() }
            }
            GeometryReader { g in
                let n = max(1, Int((g.size.width + 6) / 98))
                HStack(spacing: 6) {
                    ForEach(model.recent.prefix(n + 1), id: \.self) { id in
                        Button { model.show(id, in: model.recent) } label: { Thumb(id: id, edge: 400).frame(width: 92, height: 92).clipShape(.rect(cornerRadius: 3)) }
                            .buttonStyle(.plain).accessibilityLabel(L("Open the photo being checked"))
                            .transition(.asymmetric(insertion: .opacity, removal: .identity))
                    }
                }.frame(width: g.size.width, alignment: .leading)
                .animation(calm ? nil : .easeOut(duration: 0.45), value: model.recent)
            }
            .frame(height: 92).clipped().background(alignment: .bottom) { if model.recent.isEmpty { RoundedRectangle(cornerRadius: 3).fill(Ink.sunken) } }
            .padding(.top, 20)
            GeometryReader { g in
                ZStack(alignment: .leading) { Capsule().fill(Ink.sunken); Capsule().fill(Ink.accent).frame(width: g.size.width * share) }
            }.frame(height: 6).animation(calm ? nil : .linear(duration: 0.5), value: share).padding(.top, 14)
            .accessibilityElement().accessibilityLabel(L("Progress")).accessibilityValue(Fmt.percent(Int(share * 100)))
            Text(found == 0 ? " " : Fmt.list(L("\(found) photos could go so far"), Fmt.bytes(bytes)))
                .font(.system(size: 14)).foregroundStyle(Ink.muted).monospacedDigit().padding(.top, 12)
        }
    }
}

private struct Strip: View {
    @Environment(AppModel.self) private var model
    let row: Overview.Row
    @State private var hover = false
    var body: some View {
        Button { model.section = row.target } label: {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).font(.system(size: 14, weight: .semibold))
                    Text(Fmt.list(row.count, Fmt.bytes(model.bytes(row.ids)))).font(.note).foregroundStyle(Ink.muted).monospacedDigit()
                }.frame(width: 190, alignment: .leading)
                GeometryReader { g in
                    HStack(spacing: 3) { ForEach(row.ids.prefix(max(1, Int(g.size.width / 67))), id: \.self) { Thumb(id: $0, edge: 160).frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 2)) } }
                }.frame(height: 64)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(hover ? Ink.accent : Ink.muted)
            }
            .padding(.vertical, 12).padding(.horizontal, 12)
            .background(hover ? Ink.pane : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
        }.buttonStyle(.plain).onHover { hover = $0 }.padding(.horizontal, -12)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
    }
}

/// Die ganze Mediathek auf einen Blick: ein Balken je Monat, der rote Teil ist misslungen.
struct Timeline: View {
    @Environment(AppModel.self) private var model
    @State private var hover: Int?
    private var slots: [AppModel.MonthBar] {
        guard let a = model.months.first?.month, let b = model.months.last?.month else { return [] }
        let have = Dictionary(uniqueKeysWithValues: model.months.map { ($0.month, $0) })
        var out: [AppModel.MonthBar] = [], d = a
        while d <= b, out.count < 1200 { out.append(have[d] ?? .init(month: d)); d = Calendar.current.date(byAdding: .month, value: 1, to: d)! }
        return out
    }
    var body: some View {
        let s = slots, top = max(1, s.map(\.total).max() ?? 1)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let h = hover, s.indices.contains(h) {
                    Text(Fmt.month(s[h].month)).fontWeight(.semibold)
                    Text(Fmt.list(Fmt.shots(s[h].total), L("\(Fmt.n(s[h].bad)) failed"), Fmt.bytes(s[h].bytes))).foregroundStyle(Ink.muted)
                } else {
                    Text(L("Shots per month")).fontWeight(.semibold)
                    HStack(spacing: 5) { RoundedRectangle(cornerRadius: 1.5).fill(Ink.grease).frame(width: 8, height: 8); Text(L("failed")) }.foregroundStyle(Ink.muted)
                }
            }.font(.note).monospacedDigit().frame(height: 16)
            GeometryReader { g in
                let w = g.size.width / CGFloat(max(1, s.count))
                Canvas { c, size in
                    let base = size.height - 20
                    var lastLabel: CGFloat = -100
                    for (i, m) in s.enumerated() {
                        let x = CGFloat(i) * w, bw = max(1, min(26, w - (w > 4 ? 2 : 0.5)))
                        // Wurzel statt linear, sonst verschwinden ruhige Monate neben dem Urlaub.
                        let h = m.total == 0 ? 0 : max(3, base * sqrt(Double(m.total) / Double(top)))
                        let bad = m.total == 0 ? 0 : h * Double(m.bad) / Double(m.total)
                        c.fill(Path(roundedRect: CGRect(x: x, y: base - h, width: bw, height: h), cornerRadius: min(2, bw / 3)), with: .color(hover == i ? Ink.accent : Ink.accent.opacity(0.32)))
                        if bad > 0 { c.fill(Path(roundedRect: CGRect(x: x, y: base - max(2, bad), width: bw, height: max(2, bad)), cornerRadius: min(2, bw / 3)), with: .color(Ink.grease)) }
                        if Calendar.current.component(.month, from: m.month) == 1 || i == 0, x - lastLabel > 42, x < size.width - 30 {
                            c.draw(Text(m.month.formatted(.dateTime.year())).font(.system(size: 11)).foregroundStyle(Ink.muted), at: CGPoint(x: x, y: size.height - 6), anchor: .leading); lastLabel = x
                        }
                    }
                    c.fill(Path(CGRect(x: 0, y: base, width: size.width, height: 1)), with: .color(Ink.line))
                }
                .contentShape(.rect)
                .onContinuousHover { if case .active(let p) = $0 { let i = Int(p.x / w); hover = s.indices.contains(i) && s[i].total > 0 ? i : nil } else { hover = nil } }
                .onTapGesture { p in let i = Int(p.x / w); if s.indices.contains(i), s[i].total > 0 { model.section = .month(s[i].month) } }
            }.frame(height: 132)
        }
        .accessibilityElement().accessibilityLabel(L("Shots per month"))
    }
}

// MARK: Kategorien

struct FindingView: View {
    @Environment(AppModel.self) private var model
    let finding: Finding
    var body: some View {
        @Bindable var model = model
        let ids = model.findings[finding] ?? [], open = model.undecided(ids)
        VStack(spacing: 0) {
            PageHead(title: finding.title, note: Fmt.list(finding == .bigVideo ? Fmt.videos(ids.count) : Fmt.pictures(ids.count), Fmt.bytes(model.bytes(ids))), info: finding.hint) {
                if finding == .blurred {
                    LessMore(value: $model.strictness, range: 0...1)
                }
                if !ids.isEmpty { PutAway(count: open.count, role: finding.isDefect ? .primary : .plain) { model.putOut(open) } }
            }
            if ids.isEmpty { Empty(title: model.scanning ? L("Nothing found yet") : L("Nothing found")) }
            else { ContactSheet(ids: ids, caption: { i in i.kind == .video ? Fmt.list(Fmt.bytes(i.bytes), Fmt.duration(i.duration)) : nil }) }
        }
    }
}

struct MonthView: View {
    @Environment(AppModel.self) private var model
    let month: Date
    var body: some View {
        let ids = model.ids(in: month)
        VStack(spacing: 0) {
            PageHead(title: Fmt.month(month), note: Fmt.list(Fmt.shots(ids.count), Fmt.bytes(model.bytes(ids))), back: { model.section = .overview }) {}
            ContactSheet(ids: ids)
        }
    }
}

// MARK: Strecken und Duplikate

struct GroupsView: View {
    enum Kind { case series, duplicates }
    @Environment(AppModel.self) private var model
    let kind: Kind
    @AppStorage("fertigeAusblenden") private var hideDone = false
    var body: some View {
        let all = kind == .series ? model.series : model.duplicates
        let groups = hideDone ? all.filter { !model.surplus($0).allSatisfy(model.isOut) } : all
        let rest = all.flatMap(model.surplus)
        VStack(spacing: 0) {
            PageHead(title: kind == .series ? L("Scenes") : L("Duplicates"),
                     note: Fmt.list(L("\(rest.count) extra photos"), Fmt.bytes(model.bytes(rest))),
                     info: Fmt.text(kind == .series ? L("The same scene, photographed several times in a row.") : L("Almost identical photos, no matter when you took them."), L("Photos with a green frame stay. A dashed frame is a suggestion. You can keep as many as you like."))) {
                Toggle(L("Hide finished"), isOn: $hideDone).toggleStyle(.checkbox).font(.note).foregroundStyle(Ink.muted)
            }
            if groups.isEmpty { Empty(title: !all.isEmpty ? L("All done") : model.scanning ? L("Nothing found yet") : L("Nothing found")) }
            else { ScrollView { LazyVStack(alignment: .leading, spacing: 0) { ForEach(groups) { GroupRow(group: $0) } }.padding(.bottom, 40) } }
        }.onDisappear { model.usePickRule() }
    }
}

private struct GroupRow: View {
    @Environment(AppModel.self) private var model
    let group: PhotoGroup
    var body: some View {
        let kept = model.keepers(group), items = group.ids.compactMap { model.byID[$0] }
        let rest = group.ids.filter { !kept.contains($0) }, open = rest.filter { !model.isOut($0) }
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(when(items)).font(.system(size: 14, weight: .semibold))
                Text(Fmt.pictures(items.count)).font(.note).foregroundStyle(Ink.muted).monospacedDigit()
                Spacer()
                PutAway(count: open.count) { model.putOut(open) }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 16) {
                    ForEach(items) { i in
                        Frame(id: i.id, list: group.ids, verdict: !kept.contains(i.id) ? (model.isOut(i.id) ? .out : .open) : model.chosenIn(group, i.id) ? .keep : .suggested) { model.keepIn(group, i.id) }
                            .frame(width: 200 * ratio(i), height: 200)
                    }
                }.padding(.horizontal, 32).padding(.vertical, 10)
            }.scrollIndicators(.automatic).padding(.horizontal, -32)
        }
        .padding(.horizontal, 32).padding(.vertical, 18)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1).padding(.horizontal, 32) }
    }
    private func ratio(_ i: Item) -> CGFloat { min(1.8, max(0.56, CGFloat(max(1, i.width)) / CGFloat(max(1, i.height)))) }
    private func when(_ i: [Item]) -> String {
        return Fmt.when(i.first?.created, i.last?.created)
    }
}

// MARK: Suche

struct SearchView: View {
    @Environment(AppModel.self) private var model
    #if PRUEFSTAND
    @State private var query = Snapshots.query
    #else
    @State private var query = ""
    #endif
    @State private var hits: [String] = []
    @State private var searched = ""
    @State private var busy = false
    @State private var asking = false
    @FocusState private var focus: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Search")).font(.title).padding(.horizontal, 32).padding(.top, 22)
            if model.siglip != nil {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
                    TextField(L("Describe what is in the photo"), text: $query).textFieldStyle(.plain).font(.system(size: 16)).focused($focus)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Ink.muted).accessibilityLabel(L("Clear search")) }
                }
                .padding(.horizontal, 14).frame(height: 44).background(Ink.pane, in: .rect(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(focus ? Ink.accent : Ink.line, lineWidth: focus ? 2 : 1) }
                .padding(.horizontal, 32).padding(.top, 14).padding(.bottom, 16)
                .onAppear { focus = true }
                .task { _ = await model.search("photo") }   // Textmodell vorwärmen
                .task(id: query) {
                    try? await Task.sleep(for: .seconds(0.25)); if Task.isCancelled { return }
                    let q = query.trimmingCharacters(in: .whitespaces), late = Task { try? await Task.sleep(for: .seconds(0.4)); if !Task.isCancelled { busy = true } }
                    let r = await model.search(q)
                    late.cancel()
                    if !Task.isCancelled { hits = r; searched = q; busy = false }
                }
                if busy, hits.isEmpty { Empty(title: L("Searching")) }
                else if searched.isEmpty { HStack(spacing: 8) { ForEach([L("Dog on the beach"), L("Receipt"), L("Children with a sled")], id: \.self) { e in Button(e) { query = e }.buttonStyle(PultButton()) } }
                        .padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
                else if hits.isEmpty { Empty(title: L("Nothing found"), text: L("Try something more general.")) }
                else {
                    ContactSheet(ids: hits, takesFocus: false).id(searched)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 6) { Text(L("Search needs a model")).font(.system(size: 14)); InfoDot(L("\(model.activeModel.title) by Google, downloaded from huggingface.co/\(model.activeModel.repo), Apache 2.0 license. After that, search works offline. You can find other models in Settings.")) }
                    if let p = model.modelProgress { ProgressView(value: p) { Text(p < 0.999 ? L("\(Fmt.percent(Int(p * 100))) loaded") : L("Setting up")).font(.note).monospacedDigit() } }
                    else { Button(L("Download model (\(Fmt.bytes(model.activeModel.bytes)))")) { model.install(model.activeModel) }.buttonStyle(PultButton(role: .primary)) }
                    if let e = model.modelError { Text(e).font(.row).foregroundStyle(Ink.grease) }
                }.frame(maxWidth: 520, alignment: .leading).padding(.horizontal, 32).padding(.top, 16)
                Spacer()
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Ablage

struct TrayView: View {
    @Environment(AppModel.self) private var model
    @State private var only = false
    @State private var bursts = false
    var body: some View {
        let odd = model.suspects, some = only && !odd.isEmpty, held = model.heldBack, skip = Set(held)
        let free = model.out.filter { !skip.contains($0) }, inBursts = !some && !held.isEmpty && (bursts || free.isEmpty)
        let ids = some ? odd : inBursts ? held : free
        VStack(spacing: 0) {
            PageHead(title: L("Tray"), note: note(free, held)) {
                if !ids.isEmpty {
                    Button(L("Put back \(Fmt.n(ids.count))")) { model.release(ids) }.buttonStyle(PultButton())
                    if !some, !free.isEmpty { Button(L("Delete \(Fmt.n(free.count)) …")) { Task { await model.askDelete() } }.buttonStyle(PultButton(role: .danger)) }
                }
            }
            if !odd.isEmpty {
                band("exclamationmark.circle", L("Take a quick look at \(odd.count) photos"),
                     L("In earlier versions, a photo landed here even if you only wanted to enlarge it. These photos were marked one by one.")) {
                    Button(some ? L("Show all") : L("Show")) { only.toggle() }.buttonStyle(PultButton())
                    Button(L("Looks right")) { model.confirmSuspects(); only = false }.buttonStyle(PultButton())
                }
            }
            if !held.isEmpty, !some {
                band("square.stack.3d.down.right", L("\(held.count) burst photos are still locked"),
                     PhotosLibrary.partlyWorks == false ? L("On this Mac, macOS deletes only whole bursts. If you keep photos from a burst, the rest stays here.")
                         : L("If macOS deletes the key photo of a burst, it deletes the whole burst. If you keep other photos from it, the key photo stays here.")) {
                    if !free.isEmpty { Button(inBursts ? L("Show all") : L("Show")) { bursts.toggle() }.buttonStyle(PultButton()) }
                }
            }
            if inBursts {
                ScrollView { LazyVStack(alignment: .leading, spacing: 0) { ForEach(model.heldBursts) { BurstRow(burst: $0) } }.padding(.bottom, 40) }
            } else if ids.isEmpty { Empty(title: L("The tray is empty"), text: L("Click the cross on a photo.")) }
            else { ContactSheet(ids: ids, inTray: true) }
            if let since = model.deleted.since {
                HStack(spacing: 14) {
                    HStack(spacing: 4) {
                        Text(L("\(Fmt.bytes(model.deleted.bytes)) deleted so far")).monospacedDigit()
                        InfoDot(Fmt.text(L("\(Fmt.objects(model.deleted.count)) since \(Fmt.day(since))."), model.source?.isPhotosLibrary == true ? L("iCloud storage becomes free only after you also empty “Recently Deleted” in the Photos app. Otherwise this happens by itself after up to 30 days.") : ""))
                    }.font(.note).foregroundStyle(Ink.muted)
                    Spacer(minLength: 12)
                    if model.source?.isPhotosLibrary == true { Button(L("Open Photos")) { openPhotos() }.buttonStyle(PultButton()) }
                }
                .padding(.horizontal, 32).padding(.vertical, 12)
                .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
            }
        }
        .task(id: model.burstKeys) { await model.refreshBursts() }
    }
    private func note(_ free: [String], _ held: [String]) -> String {
        if free.isEmpty, held.isEmpty { return "" }
        if free.isEmpty { return Fmt.list(Fmt.pictures(held.count), Fmt.bytes(model.bytes(held))) }
        return Fmt.list(Fmt.pictures(free.count), Fmt.bytes(model.bytes(free)))
    }
    private func band(_ icon: String, _ title: String, _ text: String, @ViewBuilder _ buttons: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Ink.accent)
            HStack(spacing: 4) { Text(title).font(.rowStrong); InfoDot(text) }
            Spacer(minLength: 12)
            buttons()
        }
        .padding(.horizontal, 14).padding(.vertical, 10).background(Ink.pane, in: .rect(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.line) }
        .padding(.horizontal, 32).padding(.bottom, 16)
    }
}

@MainActor private func openPhotos() {
    if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos") { NSWorkspace.shared.openApplication(at: u, configuration: .init()) }
}

/// Eine Serienaufnahme, die erst zum Teil in der Ablage liegt. Sie wird löschbar, sobald auch der Rest dort ist.
private struct BurstRow: View {
    @Environment(AppModel.self) private var model
    let burst: AppModel.Burst
    var body: some View {
        let rest = burst.ids.filter { !model.isOut($0) }
        let free = rest.filter { model.marks[$0] != .keep && model.byID[$0]?.favorite != true }, kept = rest.count - free.count
        let first = model.byID[burst.ids[0]]?.created, state = model.burstStates[burst.id]
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Fmt.when(first, first)).font(.system(size: 14, weight: .semibold))
                Text(L("In the tray: \(Fmt.n(burst.ids.count - rest.count)) of \(Fmt.n(burst.ids.count))")).font(.note).foregroundStyle(Ink.muted).monospacedDigit()
                Spacer()
                if kept > 0 {
                    InfoDot(Fmt.text(state?.picked == true ? L("You already made a selection for this burst in Photos, so Lichtpult does not change it.") : "",
                        L("Remove the rest in the Photos app:\n\n1. Open the burst and choose “Make a Selection”\n2. Click the photos you want to keep\n3. Click “Done”, then “Keep Only Selection”")))
                    if model.source?.isPhotosLibrary == true { Button(L("Open Photos")) { openPhotos() }.buttonStyle(PultButton()) }
                }
                Button(L("Put back")) { model.release(burst.ids) }.buttonStyle(PultButton())
                if !free.isEmpty { PutAway(count: free.count) { model.putOut(free) } }
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(burst.ids.sorted { !model.isOut($0) && model.isOut($1) }, id: \.self) { id in
                        Frame(id: id, list: burst.ids).frame(width: 150, height: 150).overlay(alignment: .topLeading) {
                            if state?.leads.contains(id) == true { Text(L("Key photo")).font(.note).foregroundStyle(Ink.text).padding(.horizontal, 7).padding(.vertical, 3).background(Ink.pane, in: .capsule).padding(7).allowsHitTesting(false) }
                        }
                    }
                }.padding(.horizontal, 32).padding(.vertical, 6)
            }.frame(height: 176).padding(.horizontal, -32)
        }
        .padding(.horizontal, 32).padding(.vertical, 18)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1).padding(.horizontal, 32) }
    }
}

struct ConfirmDelete: View {
    @Environment(AppModel.self) private var model
    let ids: [String]; let held: Int; let plan: BurstPlan
    var body: some View {
        let chosen = Set(ids)
        let favorites = ids.count { model.byID[$0]?.favorite == true }
        let videos = ids.count { model.byID[$0]?.kind == .video }
        let whole = (model.series + model.duplicates).count { g in g.ids.contains(where: chosen.contains) && g.ids.allSatisfy { model.byID[$0] == nil || model.isOut($0) } }
        let library = model.source?.isPhotosLibrary == true
        VStack(alignment: .leading, spacing: 0) {
            Text(videos == 0 ? L("Delete \(ids.count) photos?") : L("Delete \(ids.count) items?")).font(.title)
            HStack(spacing: 3) { ForEach(ids.prefix(7), id: \.self) { Thumb(id: $0, edge: 160).frame(width: 60, height: 60).clipShape(.rect(cornerRadius: 2)) } }.padding(.top, 16)
            VStack(alignment: .leading, spacing: 9) {
                fact(Fmt.bytes(model.bytes(ids)), "internaldrive")
                if library {
                    fact(L("Also on your other devices"), "icloud")
                    HStack(spacing: 4) { fact(L("Can be restored for up to 30 days"), "clock.arrow.circlepath"); InfoDot(L("Until then they are in the Photos app under “Recently Deleted”. iCloud storage becomes free only after they are gone from there too.")) }
                } else {
                    fact(L("To the Trash on this Mac"), "trash")
                    if model.source?.isSynced == true { fact(L("Also on your other devices"), "icloud") }
                }
                if held > 0 { HStack(spacing: 4) { fact(L("\(held) burst photos stay in the tray"), "lock"); InfoDot(L("Otherwise the burst photos you keep would disappear too.")) } }
                if videos > 0 { warn(L("Includes \(videos) videos")) }
                let odd = model.suspects.count { chosen.contains($0) }
                if odd > 0 { warn(L("\(odd) photos not checked yet")) }
                if favorites > 0 { warn(L("Includes \(favorites) favorites")) }
                if whole > 0 { warn(L("\(whole) groups will have no photo left")) }
                if !plan.probe.isEmpty, PhotosLibrary.partlyWorks == nil { probe }
            }.font(.row).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
            HStack {
                Spacer()
                Button(L("Cancel")) { model.confirming = false }.buttonStyle(PultButton()).keyboardShortcut(.cancelAction).disabled(model.deleting)
                Button(model.deleting ? L("Deleting") : L("Delete \(Fmt.n(ids.count))")) { Task { await model.deleteConfirmed(ids) } }.buttonStyle(PultButton(role: .danger)).disabled(model.deleting || ids.isEmpty)
            }.padding(.top, 24)
        }.padding(26).frame(width: 490).background(Ink.pane).foregroundStyle(Ink.text).interactiveDismissDisabled(model.deleting)
    }
    /// Der erste Versuch dieser Art auf diesem Mac: eine Serie allein, mit einer Zahl zum Vergleichen
    private var probe: some View {
        let n = plan.probe.count, more = ids.count > n
        return HStack(alignment: .top, spacing: 4) {
            Text(LocalizedStringKey(L("macOS will now ask about **\(n) photos**.\nA different number? Then cancel."))).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            InfoDot(Fmt.text(L("This is the first time Lichtpult deletes only a part of a burst. It starts with one burst and then checks that the photos you keep are still there."), more ? L("macOS will ask a second time about the rest.") : "", L("If you cancel, nothing is deleted.")))
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Ink.sunken, in: .rect(cornerRadius: 8)).padding(.top, 4)
    }
    private func warn(_ t: String) -> some View { fact(t, "exclamationmark.triangle.fill").foregroundStyle(Ink.grease) }
    private func fact(_ t: String, _ icon: String) -> some View { HStack(spacing: 8) { Image(systemName: icon).frame(width: 20); Text(t) }.frame(minHeight: 20) }
}
