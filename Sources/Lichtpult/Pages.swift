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
                    Text(sub(defects.count, extra.count)).font(.system(size: 14)).foregroundStyle(Ink.muted).padding(.top, 8)
                }
                if !model.months.isEmpty { Timeline().padding(.top, 30) }
                VStack(spacing: 0) {
                    ForEach(rows, id: \.title) { r in Strip(row: r) }
                }.padding(.top, 34)
            }.padding(.horizontal, 32).padding(.top, 26).padding(.bottom, 40)
        }
    }
    private func headline(_ ids: [String]) -> String {
        if model.items.isEmpty { return model.scanning ? "Die ersten Bilder kommen gleich" : "Hier liegen noch keine Bilder" }
        if ids.isEmpty { return "Bisher ist nichts auszusortieren" }
        return "\(Fmt.pictures(ids.count)) \(ids.count == 1 ? "könnte" : "könnten") weg, zusammen \(Fmt.bytes(model.bytes(ids)))"
    }
    private func sub(_ d: Int, _ e: Int) -> String {
        "\(Fmt.n(d)) misslungen, \(Fmt.n(e)) überzählig aus Strecken und Duplikaten. Insgesamt \(Fmt.n(model.items.count)) Objekte mit \(Fmt.bytes(model.items.reduce(0) { $0 + $1.bytes }))."
    }
    struct Row { let title: String; let ids: [String]; let count: String; let target: Section }
    private var rows: [Row] {
        var r: [Row] = []
        for f in Finding.allCases where f.isDefect { if let i = model.findings[f], !i.isEmpty { r.append(.init(title: f.title, ids: i, count: Fmt.pictures(i.count), target: .finding(f))) } }
        if !model.series.isEmpty { r.append(.init(title: "Strecken", ids: model.series.flatMap(\.ids), count: "\(Fmt.n(model.series.count)) Strecken", target: .series)) }
        if !model.duplicates.isEmpty { r.append(.init(title: "Duplikate", ids: model.duplicates.flatMap(\.ids), count: "\(Fmt.n(model.duplicates.count)) Gruppen", target: .duplicates)) }
        if !model.purpose.motif.isEmpty { r.append(.init(title: "Zweckfotos", ids: model.purpose.occasions.flatMap(\.ids), count: Fmt.pictures(model.purpose.motif.count), target: .purpose)) }
        for f in [Finding.bigVideo, .screenshot, .document] { if let i = model.findings[f], !i.isEmpty { r.append(.init(title: f.title, ids: i, count: f == .bigVideo ? "\(Fmt.n(i.count)) Videos" : Fmt.pictures(i.count), target: .finding(f))) } }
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
                Text(p.total == 0 ? "Deine Bilder werden gezählt" : "\(Fmt.n(p.done)) von \(Fmt.n(p.total)) angesehen").font(.display).monospacedDigit().contentTransition(.numericText())
                Spacer()
                if let r = p.remaining { Text("Noch \(Fmt.span(r))").font(.system(size: 14)).foregroundStyle(Ink.muted).monospacedDigit() }
            }
            GeometryReader { g in
                let n = max(1, Int((g.size.width + 6) / 98))
                HStack(spacing: 6) {
                    ForEach(model.recent.prefix(n + 1), id: \.self) { id in
                        Button { model.show(id, in: model.recent) } label: { Thumb(id: id, edge: 400).frame(width: 92, height: 92).clipShape(.rect(cornerRadius: 3)) }
                            .buttonStyle(.plain).accessibilityLabel("Gerade angesehenes Bild öffnen")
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
            .accessibilityElement().accessibilityLabel("Fortschritt").accessibilityValue("\(Int(share * 100)) Prozent")
            Text(found == 0 ? "Treffer erscheinen hier, sobald sie gefunden sind." : "Bisher \(found == 1 ? "könnte" : "könnten") \(Fmt.pictures(found)) weg, zusammen \(Fmt.bytes(bytes)). Du kannst schon durchsehen, während der Scan weiterläuft.")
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
                    Text("\(row.count), \(Fmt.bytes(model.bytes(row.ids)))").font(.note).foregroundStyle(Ink.muted).monospacedDigit()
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
                    Text(s[h].month.formatted(.dateTime.month(.wide).year().locale(Fmt.de))).fontWeight(.semibold)
                    Text("\(Fmt.n(s[h].total)) Aufnahmen, \(Fmt.n(s[h].bad)) misslungen, \(Fmt.bytes(s[h].bytes))").foregroundStyle(Ink.muted)
                } else {
                    Text("Aufnahmen pro Monat").fontWeight(.semibold)
                    HStack(spacing: 5) { RoundedRectangle(cornerRadius: 1.5).fill(Ink.grease).frame(width: 8, height: 8); Text("davon misslungen") }.foregroundStyle(Ink.muted)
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
        .accessibilityElement().accessibilityLabel("Aufnahmen pro Monat, \(s.count) Monate")
    }
}

// MARK: Kategorien

struct FindingView: View {
    @Environment(AppModel.self) private var model
    let finding: Finding
    var body: some View {
        @Bindable var model = model
        let ids = model.findings[finding] ?? [], open = ids.filter { !model.isOut($0) }
        VStack(spacing: 0) {
            PageHead(title: finding.title, note: "\(finding.hint)\n\(finding == .bigVideo ? "\(Fmt.n(ids.count)) Videos" : Fmt.pictures(ids.count)), \(Fmt.bytes(model.bytes(ids)))") {
                if finding == .blurred {
                    HStack(spacing: 8) {
                        Text("Nur klare Fälle"); Slider(value: $model.strictness, in: 0...1).frame(width: 110).labelsHidden().accessibilityLabel("Strenge"); Text("Auch Grenzfälle")
                    }.font(.note).foregroundStyle(Ink.muted)
                }
                if !ids.isEmpty {
                    Button("Alle in die Ablage") { model.putOut(ids) }.buttonStyle(PultButton(role: finding.isDefect ? .primary : .plain)).disabled(open.isEmpty)
                }
            }
            if ids.isEmpty { Empty(title: "Nichts gefunden", text: model.scanning ? "Der Scan läuft noch. Treffer erscheinen hier von selbst." : "In dieser Kategorie liegt kein Bild.") }
            else { ContactSheet(ids: ids, caption: { i in i.kind == .video ? "\(Fmt.bytes(i.bytes)), \(Fmt.duration(i.duration))" : nil }) }
        }
    }
}

struct MonthView: View {
    @Environment(AppModel.self) private var model
    let month: Date
    var body: some View {
        let ids = model.ids(in: month)
        VStack(spacing: 0) {
            PageHead(title: month.formatted(.dateTime.month(.wide).year().locale(Fmt.de)), note: "\(Fmt.n(ids.count)) Aufnahmen, \(Fmt.bytes(model.bytes(ids)))", back: { model.section = .overview }) {}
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
            PageHead(title: kind == .series ? "Strecken" : "Duplikate",
                     note: (kind == .series ? "Dieselbe Szene, kurz hintereinander fotografiert. Grün gerahmte Bilder bleiben, gestrichelt ist ein Vorschlag. Du kannst beliebig viele behalten." : "Fast identische Bilder aus verschiedenen Zeiten. Grün gerahmte Bilder bleiben, gestrichelt ist ein Vorschlag. Du kannst beliebig viele behalten.")
                        + "\n\(Fmt.pictures(rest.count)) überzählig, \(Fmt.bytes(model.bytes(rest)))") {
                Toggle("Fertige ausblenden", isOn: $hideDone).toggleStyle(.checkbox).font(.note).foregroundStyle(Ink.muted)
            }
            if groups.isEmpty { Empty(title: all.isEmpty ? "Keine Gruppen gefunden" : "Alles durchgesehen", text: model.scanning ? "Der Scan läuft noch. Gruppen erscheinen hier von selbst." : all.isEmpty ? "Kein Bild kommt mehrfach vor." : "Die aussortierten Bilder warten in der Ablage.") }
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
                Text("\(Fmt.pictures(items.count)), \(kept.count == 1 ? "1 bleibt" : "\(kept.count) bleiben"), \(Fmt.bytes(model.bytes(rest))) überzählig").font(.note).foregroundStyle(Ink.muted).monospacedDigit()
                Spacer()
                Button(rest.isEmpty ? "Alle bleiben" : open.isEmpty ? "Erledigt" : "\(open.count) \(open.count == 1 ? "übriges" : "übrige") in die Ablage") { model.putOut(open) }.buttonStyle(PultButton()).monospacedDigit().disabled(open.isEmpty)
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
        guard let a = i.first?.created, let b = i.last?.created else { return "Ohne Datum" }
        if !Calendar.current.isDate(a, inSameDayAs: b) { return "\(Fmt.day(a)) bis \(Fmt.day(b))" }
        return "\(Fmt.day(a)), \(Fmt.time(a))" + (Fmt.time(a) == Fmt.time(b) ? "" : " bis \(Fmt.time(b))")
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
            Text("Suche").font(.title).padding(.horizontal, 32).padding(.top, 22)
            if model.siglip != nil {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
                    TextField("Beschreibe, was auf dem Bild ist", text: $query).textFieldStyle(.plain).font(.system(size: 16)).focused($focus)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Ink.muted).accessibilityLabel("Suche leeren") }
                }
                .padding(.horizontal, 14).frame(height: 44).background(Ink.pane, in: .rect(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(focus ? Ink.accent : Ink.line, lineWidth: focus ? 2 : 1) }
                .padding(.horizontal, 32).padding(.top, 14).padding(.bottom, 16)
                .onAppear { focus = true }
                .task { _ = await model.search("Bild") }   // Textmodell vorwärmen
                .task(id: query) {
                    try? await Task.sleep(for: .seconds(0.25)); if Task.isCancelled { return }
                    let q = query.trimmingCharacters(in: .whitespaces), late = Task { try? await Task.sleep(for: .seconds(0.4)); if !Task.isCancelled { busy = true } }
                    let r = await model.search(q)
                    late.cancel()
                    if !Task.isCancelled { hits = r; searched = q; busy = false }
                }
                if busy, hits.isEmpty { Empty(title: "Suche läuft", text: "Beim ersten Mal wird das Modell in den Speicher geladen. Das dauert ein paar Sekunden.") }
                else if searched.isEmpty { Empty(title: "Suche in eigenen Worten", text: "Zum Beispiel „Hund am Strand“, „Kassenbon“ oder „Kinder mit Schlitten“. \(Fmt.n(model.searchable)) Bilder sind durchsuchbar.") }
                else if hits.isEmpty { Empty(title: "Kein passendes Bild", text: "Beschreibe das Motiv anders oder allgemeiner.") }
                else {
                    HStack { Text("\(Fmt.pictures(hits.count)), die besten zuerst").font(.row).foregroundStyle(Ink.muted) }.padding(.horizontal, 32).padding(.bottom, 12)
                    ContactSheet(ids: hits, takesFocus: false).id(searched)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Für die Suche in eigenen Worten braucht Lichtpult das Modell \(model.activeModel.title) von Google. Es wird einmal geladen und arbeitet danach ohne Internet.").font(.system(size: 14)).lineSpacing(4)
                    Text("\(Fmt.bytes(model.activeModel.bytes)) von huggingface.co/\(model.activeModel.repo). Lizenz: Apache 2.0. Andere Modelle findest du in den Einstellungen.").font(.row).foregroundStyle(Ink.muted)
                    if let p = model.modelProgress { ProgressView(value: p) { Text(p < 0.999 ? "\(Int(p * 100)) % geladen" : "Wird eingerichtet").font(.note).monospacedDigit() } }
                    else { Button("Modell laden, \(Fmt.bytes(model.activeModel.bytes))") { model.install(model.activeModel) }.buttonStyle(PultButton(role: .primary)) }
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
            PageHead(title: "Ablage", note: note(free, held)) {
                if !ids.isEmpty {
                    Button(some || !held.isEmpty ? "Diese \(Fmt.n(ids.count)) zurücklegen" : "Alle zurücklegen") { model.release(ids) }.buttonStyle(PultButton())
                    if !some, !free.isEmpty { Button("\(Fmt.n(free.count)) löschen …") { Task { await model.askDelete() } }.buttonStyle(PultButton(role: .danger)) }
                }
            }
            if !odd.isEmpty {
                band("exclamationmark.circle", odd.count == 1 ? "1 Bild kurz prüfen" : "\(Fmt.n(odd.count)) Bilder kurz prüfen",
                     "Bisher landete ein Bild auch dann hier, wenn du es nur vergrößern wolltest. Diese Bilder wurden einzeln markiert.") {
                    Button(some ? "Ganze Ablage zeigen" : "Nur diese zeigen") { only.toggle() }.buttonStyle(PultButton())
                    Button("Passt so") { model.confirmSuspects(); only = false }.buttonStyle(PultButton())
                }
            }
            if !held.isEmpty, !some {
                band("square.stack.3d.down.right", held.count == 1 ? "1 Serienbild bleibt vorerst hier" : "\(Fmt.n(held.count)) Serienbilder bleiben vorerst hier",
                     PhotosLibrary.partlyWorks == false ? "macOS löscht auf diesem Mac nur ganze Serien. Behältst du Bilder daraus, bleibt der Rest deshalb hier."
                         : "Mit dem Titelbild einer Serie löscht macOS die ganze Serie. Behältst du andere Bilder daraus, bleibt das Titelbild deshalb hier.") {
                    if !free.isEmpty { Button(inBursts ? "Ganze Ablage zeigen" : "Serien zeigen") { bursts.toggle() }.buttonStyle(PultButton()) }
                }
            }
            if inBursts {
                ScrollView { LazyVStack(alignment: .leading, spacing: 0) { ForEach(model.heldBursts) { BurstRow(burst: $0) } }.padding(.bottom, 40) }
            } else if ids.isEmpty { Empty(title: "Die Ablage ist leer", text: "Fahr mit der Maus über ein Bild und klick auf das Kreuz, oder drück X. Dann liegt es hier.") }
            else { ContactSheet(ids: ids, inTray: true) }
            if let since = model.deleted.since {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Seit \(Fmt.day(since)) gelöscht: \(Fmt.n(model.deleted.count)) \(model.deleted.count == 1 ? "Objekt" : "Objekte"), \(Fmt.bytes(model.deleted.bytes))").monospacedDigit()
                        if model.source?.isPhotosLibrary == true { Text("Platz in iCloud wird erst frei, wenn du in der Fotos-App auch „Zuletzt gelöscht“ leerst. Sonst passiert das nach bis zu 30 Tagen von selbst.") }
                    }.font(.note).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    if model.source?.isPhotosLibrary == true { Button("Fotos öffnen") { openPhotos() }.buttonStyle(PultButton()) }
                }
                .padding(.horizontal, 32).padding(.vertical, 12)
                .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
            }
        }
        .task(id: model.burstKeys) { await model.refreshBursts() }
    }
    private func note(_ free: [String], _ held: [String]) -> String {
        if free.isEmpty, held.isEmpty { return "Hier sammelst du, was wegkann." }
        if free.isEmpty { return "\(Fmt.pictures(held.count)), \(Fmt.bytes(model.bytes(held)))." }
        return "\(Fmt.pictures(free.count)) zum Löschen bereit, \(Fmt.bytes(model.bytes(free))). Noch ist davon nichts gelöscht."
    }
    private func band(_ icon: String, _ title: String, _ text: String, @ViewBuilder _ buttons: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Ink.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.rowStrong)
                Text(text).font(.note).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            buttons()
        }
        .padding(14).background(Ink.pane, in: .rect(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.line) }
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
                Text(first.map { "\(Fmt.day($0)), \(Fmt.time($0))" } ?? "Ohne Datum").font(.system(size: 14, weight: .semibold))
                Text("\(Fmt.n(burst.ids.count - rest.count)) von \(Fmt.pictures(burst.ids.count)) in der Ablage" + (kept > 0 ? ", \(Fmt.n(kept)) behalten oder Favorit" : "")).font(.note).foregroundStyle(Ink.muted).monospacedDigit()
                Spacer()
                Button("Zurücklegen") { model.release(burst.ids) }.buttonStyle(PultButton())
                if !free.isEmpty { Button(free.count == 1 ? "Übriges auch ablegen" : "Übrige \(Fmt.n(free.count)) auch ablegen") { model.putOut(free) }.buttonStyle(PultButton()).monospacedDigit() }
            }
            if kept > 0 {
                Text((state?.picked == true ? "Für diese Serie hast du in der Fotos-App schon eine Auswahl getroffen, deshalb ändert Lichtpult daran nichts. " : "")
                     + "Den Rest wirst du in der Fotos-App los: Serie öffnen, „Auswahl treffen“, deine Bilder anklicken, „Fertig“ und dann „Nur Auswahl behalten“.").font(.note).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(burst.ids.sorted { !model.isOut($0) && model.isOut($1) }, id: \.self) { id in
                        Frame(id: id, list: burst.ids).frame(width: 150, height: 150).overlay(alignment: .topLeading) {
                            if state?.leads.contains(id) == true { Text("Titelbild").font(.note).foregroundStyle(Ink.text).padding(.horizontal, 7).padding(.vertical, 3).background(Ink.pane, in: .capsule).padding(7).allowsHitTesting(false) }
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
            Text("\(videos == 0 ? Fmt.pictures(ids.count) : "\(Fmt.n(ids.count)) Objekte") löschen?").font(.title)
            HStack(spacing: 3) { ForEach(ids.prefix(7), id: \.self) { Thumb(id: $0, edge: 160).frame(width: 60, height: 60).clipShape(.rect(cornerRadius: 2)) } }.padding(.top, 16)
            VStack(alignment: .leading, spacing: 9) {
                if library {
                    Text("Sie verschwinden mit iCloud-Fotos auf allen deinen Geräten.").fontWeight(.semibold)
                    Text("In der Fotos-App liegen sie noch bis zu 30 Tage unter „Zuletzt gelöscht“. Der iCloud-Speicher wird erst frei, wenn sie auch dort weg sind. macOS fragt gleich noch einmal nach.")
                } else { Text("Die Dateien wandern in den Papierkorb dieses Macs.") }
                Text("Zusammen \(Fmt.bytes(model.bytes(ids))).")
                if videos > 0 { warn("Darunter \(videos == 1 ? "ist 1 Video" : "sind \(Fmt.n(videos)) Videos").") }
                if held > 0 { Text("\(Fmt.n(held)) \(held == 1 ? "Serienbild bleibt" : "Serienbilder bleiben") in der Ablage, damit deine behaltenen Bilder aus \(held == 1 ? "der Serie" : "den Serien") nicht mit verschwinden.") }
                if !plan.probe.isEmpty, PhotosLibrary.partlyWorks == nil { probe }
                let odd = model.suspects.count { chosen.contains($0) }
                if odd > 0 { warn("\(Fmt.pictures(odd)) davon \(odd == 1 ? "liegt" : "liegen") vielleicht nur hier, weil du \(odd == 1 ? "es" : "sie") vergrößert hast. Sieh in der Ablage nach.") }
                if favorites > 0 { warn("Darunter \(favorites == 1 ? "ist 1 Favorit" : "sind \(Fmt.n(favorites)) Favoriten").") }
                if whole > 0 { warn("Bei \(whole == 1 ? "1 Gruppe" : "\(Fmt.n(whole)) Gruppen") bleibt kein einziges Bild übrig.") }
            }.font(.row).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
            HStack {
                Spacer()
                Button("Abbrechen") { model.confirming = false }.buttonStyle(PultButton()).keyboardShortcut(.cancelAction).disabled(model.deleting)
                Button(model.deleting ? "Wird gelöscht" : "\(Fmt.n(ids.count)) löschen") { Task { await model.deleteConfirmed(ids) } }.buttonStyle(PultButton(role: .danger)).disabled(model.deleting || ids.isEmpty)
            }.padding(.top, 24)
        }.padding(26).frame(width: 490).background(Ink.pane).foregroundStyle(Ink.text).interactiveDismissDisabled(model.deleting)
    }
    /// Der erste Versuch dieser Art auf diesem Mac: eine Serie allein, mit einer Zahl zum Vergleichen
    private var probe: some View {
        let n = plan.probe.count, one = n == 1 ? "nur ein Foto" : "genau \(Fmt.n(n)) Fotos"
        return VStack(alignment: .leading, spacing: 4) {
            Text(ids.count > n ? "macOS fragt diesmal zweimal" : "Vergleiche gleich die Zahl").fontWeight(.semibold)
            Text("Lichtpult löscht zum ersten Mal nur einen Teil einer Serie und \(ids.count > n ? "beginnt mit einer einzigen" : "prüft danach das Ergebnis"). Die \(ids.count > n ? "erste " : "")Nachfrage muss **\(one)** nennen. Steht dort eine andere Zahl, brich ab, dann ist nichts gelöscht.")
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Ink.sunken, in: .rect(cornerRadius: 8))
    }
    private func warn(_ t: String) -> some View { Label(t, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Ink.grease) }
}
