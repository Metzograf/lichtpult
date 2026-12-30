#if PRUEFSTAND
import AppKit
import LichtpultKit

/// Nur für Tests mit LICHTPULT_ORDNER: fotografiert das eigene Fenster in jeder Ansicht, ohne Bildschirmaufnahme-Freigabe.
@MainActor
enum Snapshots {
    static var query = ""
    static var tall = false
    /// Tut so, als stünde die Maus über diesem Bild.
    static var hover: String? { didSet { tick.n += 1 } }
    @Observable final class Tick { var n = 0 }
    static let tick = Tick()
    static var spots: [String: CGRect] = [:]
    static var watch: ((AppModel.Mark?) -> Void)?
    static func runIfAsked(_ m: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        guard env["LICHTPULT_ORDNER"] != nil, let dir = env["LICHTPULT_BILDER"] else { return }
        if env["LICHTPULT_LADEN"] != nil {   // Ansicht während des Scans festhalten
            var n = 0
            while n < 400, m.phase != .ready || m.scanning || n == 0 {
                if let w = NSApp.windows.first(where: { $0.isVisible }), let v = w.contentView?.superview {
                    if n == 0 { w.setContentSize(.init(width: 1320, height: 860)); NSApp.appearance = NSAppearance(named: .aqua) }
                    if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: r)
                        try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appending(path: String(format: "laden-%03d.png", n)))
                    }
                    n += 1
                }
                try? await Task.sleep(for: .seconds(0.9))
            }
            NSApp.terminate(nil); return
        }
        while m.scanning || m.items.isEmpty { try? await Task.sleep(for: .seconds(0.3)) }
        try? await Task.sleep(for: .seconds(2))
        guard let w = NSApp.windows.first(where: { $0.isVisible }) else { return }
        w.setContentSize(.init(width: 1320, height: 860))
        func shot(_ n: String, _ win: () -> NSWindow? = { nil }) async {
            try? await Task.sleep(for: .seconds(1.1))
            guard let v = (win() ?? w).contentView?.superview, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appending(path: "\(n).png"))
        }
        if env["LICHTPULT_SICHER"] != nil {   // Datei ersetzen, löschen, alter Ordner: nur im eigenen Testordner
            await safety(m, env["LICHTPULT_ORDNER"]!, shot); NSApp.terminate(nil); return
        }
        if env["LICHTPULT_SEITE"] != nil {   // Fensterbilder für die Website, mit eigenen Testfotos
            func n(_ id: String) -> String { URL(fileURLWithPath: id).deletingPathExtension().lastPathComponent }
            NSApp.appearance = NSAppearance(named: .aqua); try? await Task.sleep(for: .seconds(2))
            for _ in 0..<60 where !m.purposeReady { try? await Task.sleep(for: .seconds(1)) }
            print("GRENZE", Int(((1 - m.judge.blurLimit) * 100).rounded()))
            for i in m.items.sorted(by: { $0.name < $1.name }) {
                let x = i.metrics, f = m.findings.filter { $0.value.contains(i.id) }.keys.map(\.title).sorted()
                print("BILD", n(i.id), "|", x.map { _ in "\(Int(((1 - min(1, m.judge.score(i))) * 100).rounded()))" } ?? "-", "|", f.joined(separator: ", "), "|", m.series.firstIndex { $0.ids.contains(i.id) }.map { "S\($0 + 1)" } ?? "", "|", m.duplicates.firstIndex { $0.ids.contains(i.id) }.map { "D\($0 + 1)" } ?? "", "|", m.purpose.motif[i.id].flatMap { Motif.named($0)?.title } ?? (m.purpose.held.contains(i.id) ? "held" : ""), "|", Fmt.when(i.created, i.created))
            }
            for (k, g) in m.series.enumerated() { print("SZENE", k + 1, g.ids.map(n), "best", n(g.best)) }
            m.section = .overview; await shot("1-overview")
            m.section = .series; await shot("2a-scenes")
            for k in ["IMG_4579", "IMG_4580"] { if let id = m.items.first(where: { n($0.id) == k })?.id, !m.isOut(id) { m.toggle(id) } }
            m.section = .overview; m.section = .series; await shot("2-scenes")
            m.section = .finding(.blurred); await shot("3-blurred")
            let before = m.strictness; m.strictness = 1; try? await Task.sleep(for: .seconds(2)); await shot("3b-blurred-more")
            print("REGLER GANZ RECHTS, GRENZE", Int(((1 - m.judge.blurLimit) * 100).rounded()), (m.findings[.blurred] ?? []).map(n).sorted()); m.strictness = before; try? await Task.sleep(for: .seconds(1))
            m.section = .purpose; await shot("4-reminder")
            for k in ["IMG_4578", "IMG_4550"] { if let id = m.items.first(where: { n($0.id) == k })?.id { m.show(id, in: m.series.first { $0.ids.contains(id) }?.ids ?? [id]); await shot("5-large-\(k)"); m.loupeID = nil } }
            for (k, q) in [("dog", "dog on a beach"), ("receipt", "receipt")] { let r = await m.search(q); print("SUCHE", q, r.prefix(8).map(n)); query = q; m.section = .overview; try? await Task.sleep(for: .seconds(0.5)); m.section = .search; try? await Task.sleep(for: .seconds(2)); await shot("6-search-\(k)") }
            for f in [Finding.blurred, .black, .white, .blank] { m.putOut(Array((m.findings[f] ?? []).prefix(4))) }
            try? await Task.sleep(for: .seconds(6)); m.section = .tray; await shot("7-tray"); await m.askDelete(); await shot("7b-dialog") { w.attachedSheet }; m.confirming = false; try? await Task.sleep(for: .seconds(1))
            m.section = .forYou; await shot("8-for-you"); m.explaining = true; await shot("8b-learning") { w.attachedSheet }; m.explaining = false
            print("FERTIG", m.items.count, m.searchable); NSApp.terminate(nil); return
        }
        if env["LICHTPULT_SPRACHEN"] != nil {   // nur die Ansichten, für jede Sprache einmal
            NSApp.appearance = NSAppearance(named: .aqua); m.clearTray(); m.forgetLessons()
            for n in [0, 1, 2, 5, 11, 21, 23815] { print("MEHRZAHL", n, "|", Fmt.pictures(n), "|", Fmt.scenes(n), "|", L("\(n) photos could go"), "|", L("macOS did not delete \(n) photos. They stay here.")) }
            print("ZEIT", Fmt.left(30), "|", Fmt.left(600), "|", Fmt.left(9000), "|", Fmt.day(m.items.first?.created), "|", Fmt.bytes(1_234_567_890), "|", Fmt.percent(42), "|", Fmt.list("A", "B"))
            m.section = .overview; await shot("01-uebersicht")
            m.section = .forYou; await shot("02-fuer-dich-start")
            let ids = m.items.filter { $0.kind == .photo && ($0.metrics?.p99 ?? 0) > 0.2 }.map(\.id).sorted()
            for id in ids where id.contains("Ball") || id.contains("ball") || ["Guitar", "Drum", "Golf", "Hockey", "Tennis", "Soccer", "Bowling", "Target", "Piano", "Violin", "zweck"].contains(where: id.contains) { m.answer(id, keep: false) }
            for id in ids where m.marks[id] == nil && (id.contains("Flower") || id.contains("Bird") || id.contains("Parrot") || id.contains("Owl") || id.hashValue % 2 == 0) { m.answer(id, keep: true) }
            try? await Task.sleep(for: .seconds(3)); m.fillForYou(); m.forYouLimit = 0.6; await shot("03-fuer-dich")
            m.section = .settings; await shot("04-einstellungen"); w.setContentSize(.init(width: 1320, height: 2300)); await shot("05-einstellungen-ganz"); w.setContentSize(.init(width: 1320, height: 860))
            tall = true; m.explaining = true; await shot("06-erklaerung") { w.attachedSheet }; m.explaining = false; tall = false; try? await Task.sleep(for: .seconds(1))
            m.clearTray(); m.section = .finding(.blurred); for id in (m.findings[.blurred] ?? []).prefix(4) where !m.isOut(id) { m.toggle(id) }; await shot("07-unscharf")
            m.section = .series; if let g = m.series.first { m.putOut(m.surplus(g)) }; await shot("08-szenen")
            m.section = .duplicates; await shot("09-duplikate"); m.section = .purpose; await shot("10-erinnerung")
            if let o = m.purpose.occasions.first { m.showAlike([o.ids[0]], title: Motif.all.first { $0.id == o.motif }?.title ?? ""); await shot("11-aehnlich") }
            m.section = .tray; await shot("12-ablage"); await m.askDelete(); await shot("13-dialog") { w.attachedSheet }; m.confirming = false; try? await Task.sleep(for: .seconds(1))
            m.section = .overview; if let id = m.findings[.blurred]?.last { m.show(id, in: m.findings[.blurred]!) }; await shot("14-gross"); m.loupeID = nil
            m.section = .search; await shot("15-suche"); print("FERTIG", Bundle.main.preferredLocalizations); NSApp.terminate(nil); return
        }
        for (look, name) in [("hell", NSAppearance.Name.aqua), ("dunkel", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: name)
            m.section = .overview; await shot("\(look)-1-uebersicht")
            m.section = .finding(.blurred); await shot("\(look)-2-unscharf")
            for id in (m.findings[.blurred] ?? []).prefix(4) where !m.isOut(id) { m.toggle(id) }
            await shot("\(look)-3-markiert")
            if let g = m.series.first(where: { $0.ids.count > 3 }) {
                m.section = .series
                let first = m.keepers(g), extra = g.ids.filter { !first.contains($0) }.prefix(2)
                for id in extra { m.toggleKeep(id, in: g) }
                print("MEHRERE BEHALTEN:", m.keepers(g) == first.union(extra), m.keepers(g).count)
                m.putOut(m.surplus(g))
                print("REST IN ABLAGE:", m.surplus(g).allSatisfy(m.isOut), "Behaltene frei:", !m.keepers(g).contains(where: m.isOut))
                m.toggleKeep(extra[0], in: g); print("ABWÄHLEN:", !m.keepers(g).contains(extra[0])); m.toggleKeep(extra[0], in: g)
            }
            await shot("\(look)-4-strecken")
            m.section = .tray; await shot("\(look)-5-ablage")
            await m.askDelete(); await shot("\(look)-6-dialog", { w.attachedSheet }); m.confirming = false
            m.section = .overview
            if let id = m.findings[.blurred]?.last { m.show(id, in: m.findings[.blurred]!) }
            await shot("\(look)-7-lupe"); m.loupeID = nil
            _ = await m.search("Vogel"); query = "Vogel"; m.section = .search; await shot("\(look)-8-suche")
            m.loupeID = nil; m.section = .settings; await shot("\(look)-9-einstellungen")
            m.clearTray()
        }
        if !m.purpose.occasions.isEmpty {
            NSApp.appearance = NSAppearance(named: .aqua); let o = m.purpose.occasions[0]
            for g in m.purpose.occasions { print("ZWECK:", g.motif, g.year ?? 0, g.ids.map { URL(fileURLWithPath: $0).lastPathComponent }) }
            print("ZURÜCKGEHALTEN:", m.purpose.held.map { URL(fileURLWithPath: $0).lastPathComponent }.sorted())
            m.section = .purpose; try? await Task.sleep(for: .seconds(1)); m.putOut(Array(o.ids.dropFirst())); m.keep(o.ids[0])
            print("GELERNT:", m.lessons.count, "davon behalten", m.lessons.count { $0.keep }); await shot("hell-10-zweckfotos")
            m.refreshPurpose(); try? await Task.sleep(for: .seconds(1)); print("BLEIBT STEHEN:", m.purpose.motif[o.ids[0]] != nil)
            m.showAlike([o.ids[0]], title: "Test"); await shot("hell-11-mehr-davon"); print("MEHR DAVON:", m.alike.ids.count)
            NSApp.appearance = NSAppearance(named: .darkAqua); m.section = .purpose; await shot("dunkel-10-zweckfotos")
            print("BEHALTENES weg nach Rückkehr:", m.purpose.motif[o.ids[0]] == nil, "Ablage noch da:", o.ids.dropFirst().allSatisfy { m.purpose.motif[$0] != nil })
            m.purposeOptions.enabled.remove(o.motif); try? await Task.sleep(for: .seconds(1.5)); print("MOTIV AUS:", !m.purpose.occasions.contains { $0.motif == o.motif }); m.purposeOptions = .init()
            m.undo(); m.undo(); print("RÜCKGÄNGIG:", m.lessons.count, m.out.count); try? await Task.sleep(for: .seconds(1))
            print("WIEDER DA:", o.ids.allSatisfy { m.purpose.motif[$0] != nil }); NSApp.appearance = NSAppearance(named: .aqua)
        }
        // Lernen: gespielte Vorliebe „Blumen und Vögel bleiben, Bälle und Instrumente gehen“
        do {
            NSApp.appearance = NSAppearance(named: .aqua); m.clearTray(); m.forgetLessons(); m.section = .forYou; await shot("hell-12-fuer-dich-start"); tall = true; m.explaining = true; await shot("hell-26-erklaerung-leer") { w.attachedSheet }; m.explaining = false; tall = false; try? await Task.sleep(for: .seconds(1))
            print("FRAGEN:", m.questions.count, "Vorschläge vor dem Lernen:", m.forYou.count)
            func name(_ id: String) -> String { URL(fileURLWithPath: id).lastPathComponent }
            let play = ["ball", "Ball", "Golf", "Hockey", "Tennis", "Soccer", "Bowling", "Target", "Drum", "Guitar", "Piano", "Violin", "Turntable", "zweck"]
            func gone(_ id: String) -> Bool { play.contains { name(id).contains($0) } }
            let all = m.items.filter { $0.kind == .photo && m.marks[$0.id] == nil && ($0.metrics?.p99 ?? 0) > 0.2 }.map(\.id).sorted()
            let test = all.enumerated().filter { $0.offset % 4 == 0 }.map(\.element), learn = all.enumerated().filter { $0.offset % 4 != 0 }.map(\.element)
            for id in learn { m.answer(id, keep: !gone(id)) }
            try? await Task.sleep(for: .seconds(3)); m.fillForYou()
            print("GELERNT:", m.decidedOut, "weg", m.decidedKeep, "behalten, Güte", m.taste?.quality ?? -1, "nützlich", m.taste?.isUseful ?? false)
            let right = test.count { ((m.tasteValues[$0] ?? 0.5) > 0.5) == gone($0) }; print("UNBEKANNTE richtig:", right, "von", test.count)
            print("VORSCHLÄGE:", m.forYou.count, "davon falsch:", m.forYou.filter { !gone($0) }.map(name)); m.forYouLimit = 0.6; await shot("hell-12-fuer-dich")
            NSApp.appearance = NSAppearance(named: .darkAqua); await shot("dunkel-12-fuer-dich"); NSApp.appearance = NSAppearance(named: .aqua)
            let n = m.decisions.count; m.answer(m.questions[0], keep: true); print("NEU:", m.decisions.count == n + 1); m.undo(); print("ZURÜCKGENOMMEN:", m.decisions.count == n)
            m.section = .tray; let x = m.out[0], weight = m.decisions[x]?.weight; m.toggle(x); print("ZURÜCKGELEGT:", m.decisions[x] == nil); m.toggle(x); print("WIEDER ABGELEGT:", m.decisions[x]?.weight == weight)
            m.section = .settings; await shot("hell-13-lernen")
            m.explaining = true; await shot("hell-24-erklaerung") { w.attachedSheet }; m.explaining = false; try? await Task.sleep(for: .seconds(1))
            tall = true; m.explaining = true; await shot("hell-25-erklaerung-ganz") { w.attachedSheet }; NSApp.appearance = NSAppearance(named: .darkAqua); await shot("dunkel-25-erklaerung-ganz") { w.attachedSheet }
            NSApp.appearance = NSAppearance(named: .aqua); m.explaining = false; try? await Task.sleep(for: .seconds(1))
            if let t = m.taste { let e = m.tasteExamples(); print("ERKLÄRUNG Beispiele:", e.count, "Summe stimmt:", e.allSatisfy { id in let i = m.byID[id]!, v = m.vector(id)!; let s = t.reasons(i, v).reduce(Float(0)) { $0 + $1.push }; return abs(1 / (1 + exp(-s)) - m.tasteValues[id]!) < 0.001 }, "geprüft:", t.tested.count) }
            m.clearTray(); for id in m.marks.keys { m.keep(id) }
            m.section = .series; let g = m.series[0], other = g.ids.first { $0 != g.best }!; m.toggleKeep(other, in: g); m.set(release: g.best, in: g)
            let before = m.decisions.count; m.putOut(m.surplus(g)); print("STRECKE lehrt:", m.preferences[g.id]?.count ?? 0, "Gewicht", m.preferences[g.id]?.first?.weight ?? 0, "Überzählige keine Entscheidung:", m.decisions.count == before)
            m.undo(); print("STRECKE zurück:", m.preferences[g.id] == nil)
            m.learning = false; try? await Task.sleep(for: .seconds(1)); print("AUS:", m.taste == nil, m.tasteValues.isEmpty); m.learning = true
            m.forgetLessons(); print("VERGESSEN:", m.decisions.isEmpty, m.preferences.isEmpty, "Marken bleiben:", !m.marks.isEmpty)
            m.clearTray(); for id in m.marks.keys { m.keep(id) }; m.section = .overview
        }
        // Bedienung: echte Mausklicks ins Fenster
        do {
            NSApp.appearance = NSAppearance(named: .aqua); m.clearTray(); for id in m.marks.keys where m.marks[id] == .keep { m.keep(id) }
            m.section = .month(m.months.max { $0.total < $1.total }!.month); try? await Task.sleep(for: .seconds(1))
            let ids = m.ids(in: m.months.max { $0.total < $1.total }!.month), first = ids[0]
            func click(_ x: CGFloat, _ y: CGFloat) async {   // y von oben
                let p = NSPoint(x: x, y: w.contentView!.superview!.bounds.height - y)
                for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { w.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }
                try? await Task.sleep(for: .seconds(0.6))
            }
            m.section = .series; try? await Task.sleep(for: .seconds(1)); await click(406, 66)
            func pop() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") } }
            print("INFO öffnet:", pop() != nil); await shot("hell-29-info", pop); pop()?.close(); m.section = .month(m.months.max { $0.total < $1.total }!.month); try? await Task.sleep(for: .seconds(1))
            hover = first; await shot("hell-14-kachel")
            let edge = spots[first]!; print("FLÄCHE", edge)
            var steps: [AppModel.Mark?] = []; watch = { steps.append($0) }
            await click(edge.midX, edge.midY); print("KLICK aufs Bild öffnet groß:", m.loupeID == first, "ohne Markierung:", m.marks[first] == nil, steps.count); await shot("hell-15-gross"); m.loupeID = nil; try? await Task.sleep(for: .seconds(0.4))
            await click(edge.maxX - 7 - 3 - 28 - 2 - 14, edge.maxY - 7 - 3 - 14); print("KLICK Behalten:", m.marks[first] == .keep, "Schritte:", steps.map { $0?.rawValue ?? "-" }, "groß:", m.loupeID != nil); steps = []
            await click(edge.maxX - 11 - 3 - 14, edge.maxY - 11 - 3 - 14); print("KLICK Weg:", m.marks[first] == .out, "Schritte:", steps.map { $0?.rawValue ?? "-" }, "groß:", m.loupeID != nil)
            watch = nil; hover = nil; m.keep(ids[1]); m.toggle(ids[2]); hover = ids[3]; await shot("hell-16-zustaende")
            NSApp.appearance = NSAppearance(named: .darkAqua); await shot("dunkel-16-zustaende"); m.show(ids[1], in: ids); await shot("dunkel-15-gross"); m.loupeID = nil; NSApp.appearance = NSAppearance(named: .aqua); hover = nil
            m.putOut(Array(ids[4...6])); m.suspectsUntil(.distantFuture); m.section = .tray; await shot("hell-17-ablage-pruefen"); print("PRÜFEN:", m.suspects.count, "von", m.out.count); m.confirmSuspects(); print("GEPRÜFT:", m.suspects.isEmpty, m.out.count); UserDefaults.standard.removeObject(forKey: "vergroessertGeprueft")
            // Zurück: Filter, verschachteltes „Mehr davon“ und Großansicht
            let o = m.purpose.occasions[1]; m.section = .purpose; m.purposeOnly = o.motif; m.purposeAnchor = o.id; m.showAlike(o.ids, title: "A"); let a = m.alike.ids
            m.show(a[0], in: a); m.showAlike([a[0]], title: "B"); await shot("hell-18-mehr-davon"); m.goBack(); print("ZURÜCK 1:", m.section == .alike, m.alike.title == "A", m.alike.ids == a, m.loupeID == a[0]); m.loupeID = nil
            m.goBack(); print("ZURÜCK 2:", m.section == .purpose, m.purposeOnly == o.motif); try? await Task.sleep(for: .seconds(1)); m.purposeOnly = nil
            // iCloud: ein Bild, von dem hier nur eine kleine Vorschau liegt
            // Serienaufnahme, die nur zum Teil in der Ablage liegt
            do {
                let b = Array(ids[4...8]); m.clearTray(); for id in m.marks.keys { m.keep(id) }; m.fakeBurst(b); m.burstStates = ["prüfstand": BurstState(members: Set(b), leads: [b[0]], picked: false)]; m.putOut([b[0], b[1], b[2], ids[0]]); m.section = .tray
                print("SERIE zurückgehalten:", m.heldBack.count, "Serien:", m.heldBursts.map(\.ids.count)); await shot("hell-22-serie-band")
                m.toggle(ids[0]); m.keep(b[4]); await shot("hell-23-serien"); NSApp.appearance = NSAppearance(named: .darkAqua); await shot("dunkel-23-serien"); NSApp.appearance = NSAppearance(named: .aqua)
                m.confirming = true; await shot("hell-27-serie-dialog") { w.attachedSheet }; m.confirming = false; print("SERIE löschbar:", m.burstPlan.partial == [b[1], b[2]], "nur Titelbild bleibt:", m.heldBack == [b[0]])
                m.burstStates["prüfstand"]!.picked = true; print("SERIE mit Auswahl:", m.heldBack.count); await shot("hell-28-serie-zeile"); m.burstStates = [:]; print("SERIE unbekannt:", m.heldBack.count); m.burstStates = ["prüfstand": BurstState(members: Set(b), leads: [b[0]], picked: false)]
                m.putOut([b[3], b[4]]); print("SERIE Behaltenes bleibt:", m.marks[b[4]] == .keep, "noch zurück:", m.heldBack.count)
                m.keep(b[4]); m.putOut([b[4]]); print("SERIE ganz:", m.heldBack.count, "Ablage:", m.out.count)
                let base = m.sourceNow!; m.swap(source: CloudFake(base)); let n = m.items.count, had = m.deleted.count
                await m.deleteConfirmed(b); while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
                print("NACHSEHEN:", m.notice ?? "-", "Bestand", n, "->", m.items.count, "Ablage:", m.out.count, "Bilanz +", m.deleted.count - had, "Dateien da:", b.allSatisfy { FileManager.default.fileExists(atPath: $0) })
                m.swap(source: base); m.fakeBurst(nil); m.clearTray(); m.notice = nil
            }
            let real = m.sourceNow!, cloud = CloudFake(real); m.swap(source: cloud); let c = m.items.first { $0.width >= 700 && $0.kind == .photo && m.marks[$0.id] == nil }!.id
            m.show(c, in: [c]); try? await Task.sleep(for: .seconds(0.7)); await shot("hell-19-wolke-laedt"); try? await Task.sleep(for: .seconds(2.5)); await shot("hell-20-wolke-da")
            print("ICLOUD: Abrufe mit Netz", cloud.loaded, "Markierung:", m.marks[c] == nil); m.loupeID = nil
            cloud.offline = true; m.show(c, in: [c]); try? await Task.sleep(for: .seconds(3.5)); await shot("hell-21-wolke-weg"); m.loupeID = nil; m.swap(source: real)
            m.clearTray(); for id in m.marks.keys { m.keep(id) }; m.section = .overview
        }
        let t0 = m.tuning, s0 = m.series.count; m.tuning.series = 0.95; m.tuning.gap = 30; try? await Task.sleep(for: .seconds(1.5))
        print("PARAMETER wirken:", s0, "->", m.series.count); m.tuning = t0; try? await Task.sleep(for: .seconds(1.5)); print("zurück:", m.series.count)
        if env["LICHTPULT_ABLAGE"] != nil {   // nur mit eigener Ablage, nie am echten Modell
            let b = m.activeModel, n = m.vectorCounts[b.kind] ?? 0, k = m.items.count
            await m.use(.large); print("WECHSEL:", m.activeModel.title, "durchsuchbar", m.searchable, "Objekte", m.items.count == k)
            await m.use(b); while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
            print("ZURÜCK:", m.activeModel.title, "durchsuchbar", m.searchable, "von", n)
            await m.removeModel(b); print("MODELL WEG:", m.installed[b.id] == nil, "Vektoren", m.vectorCounts[b.kind] ?? 0, "von", n, m.modelError ?? "")
            await shot("modell-geloescht")
            if env["LICHTPULT_LADEN_ECHT"] != nil {
                m.install(b); try? await Task.sleep(for: .seconds(2)); await shot("modell-laedt")
                while m.installing != nil { try? await Task.sleep(for: .seconds(0.3)) }
                let r = await m.search("Eule"); print("NEU INSTALLIERT:", m.installed[b.id] != nil, m.modelError ?? "", "Suche:", r.first ?? "-")
            }
        }
        do {   // „Neue suchen“ meldet, was dazukam
            m.scan(tell: true); while m.scanning { try? await Task.sleep(for: .seconds(0.1)) }; print("SUCHEN ohne Neues:", m.notice ?? "-"); m.section = .overview; await shot("hell-30-suchen")
            let root = env["LICHTPULT_ORDNER"]!, a = m.items.first { $0.kind == .photo }!.id, b = root + "/neu_dazu.jpg", marks = m.marks.count
            if a.hasPrefix(root + "/"), FileManager.default.fileExists(atPath: root + "/.lichtpult-testordner") {
                try? FileManager.default.copyItem(atPath: a, toPath: b); m.scan(tell: true); while m.scanning { try? await Task.sleep(for: .seconds(0.1)) }
                print("SUCHEN mit Neuem:", m.notice ?? "-", "da:", m.byID[b] != nil, "Marken gleich:", m.marks.count == marks); try? FileManager.default.removeItem(atPath: b); m.scan(); while m.scanning { try? await Task.sleep(for: .seconds(0.1)) }
            }
        }
        // Löschweg einmal echt durchspielen, nur im Testordner.
        // Die Markerdatei legt nur die Werkbank an. Ohne sie wird nichts gelöscht.
        let root = env["LICHTPULT_ORDNER"]!
        if FileManager.default.fileExists(atPath: root + "/.lichtpult-testordner"), let id = m.findings[.black]?.first, id.hasPrefix(root + "/") {
            m.keep(id); m.toggle(id); m.toggle(id); print("BEHALTEN bleibt:", m.marks[id] == .keep); m.toggle(id); let n = m.items.count
            let d0 = m.byID[id]!.modified!
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: id)
            await m.deleteConfirmed([id]); print("ERSETZTE DATEI bleibt:", FileManager.default.fileExists(atPath: id), m.notice ?? "-")
            while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
            print("MARKE verfallen:", !m.isOut(id), "neues Datum:", m.byID[id]!.modified! != d0)
            await m.deleteConfirmed([id]); print("OHNE MARKE bleibt:", FileManager.default.fileExists(atPath: id))
            while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
            m.toggle(id)
            await m.deleteConfirmed([id])
            print("LÖSCHTEST", m.notice ?? "-", "Datei weg:", !FileManager.default.fileExists(atPath: id), "Bestand:", n, "->", m.items.count, "Ablage:", m.out.count, "Bilanz:", m.deleted.count, m.deleted.bytes); await shot("bilanz")
            // Verschwindet ein markiertes Bild von selbst, darf Rückgängig es nicht wieder eintragen.
            if let x = m.items.first(where: { $0.kind == .photo && m.marks[$0.id] == nil })?.id {
                m.toggle(x); let had = m.decisions[x] != nil; try? FileManager.default.removeItem(atPath: x)
                m.scan(); try? await Task.sleep(for: .seconds(0.5)); while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
                m.undo(); print("VERSCHWUNDEN:", had, m.byID[x] == nil, "nach Rückgängig ohne Marke:", m.marks[x] == nil, "Kennung:", x)
            }
        }
        NSApp.terminate(nil)
    }

    /// Prüft an echten Dateien und mit dem echten Tastenbefehl, dass eine Entscheidung nie für ein anderes Bild gilt.
    private static func safety(_ m: AppModel, _ root: String, _ shot: (String, () -> NSWindow?) async -> Void) async {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root + "/.lichtpult-testordner") else { print("KEIN TESTORDNER"); return }
        func wait() async { try? await Task.sleep(for: .seconds(0.6)); while m.scanning { try? await Task.sleep(for: .seconds(0.1)) }; try? await Task.sleep(for: .seconds(0.6)) }
        func pressCmdR() async {
            NSApp.activate(); NSApp.windows.first { $0.isVisible }?.makeKeyAndOrderFront(nil); try? await Task.sleep(for: .seconds(0.4))
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "r", charactersIgnoringModifiers: "r", isARepeat: false, keyCode: 15)!
            print("Cmd+R angenommen:", NSApp.mainMenu?.performKeyEquivalent(with: e) ?? false); await wait()
        }
        func marks() -> String { m.marks.sorted { $0.key < $1.key }.map { URL(fileURLWithPath: $0.key).lastPathComponent + "=" + $0.value.rawValue }.joined(separator: " ") }
        print("BESTAND", m.items.count, "ausgewertet", m.items.count { $0.state == .analyzed }, "suchbar", m.searchable, "Marken", marks(), "Entscheidungen", m.decisions.count)
        for (round, sameDate) in [false, true].enumerated() {
            let id = root + (sameDate ? "/IMG_4711.jpg" : "/IMG_4596.jpg"), new = root + (sameDate ? "/IMG_4550.jpg" : "/IMG_4636.jpg")
            m.show(id, in: [id]); await shot("a\(round)-1-vorher", { nil })
            if !m.isOut(id) { m.toggle(id) }
            print("RUNDE", sameDate ? "gleiches Datum" : "neues Datum", "in Ablage:", m.isOut(id)); await shot("a\(round)-2-markiert", { nil })
            let date = try! fm.attributesOfItem(atPath: id)[.modificationDate] as! Date
            try! Data(contentsOf: URL(fileURLWithPath: new)).write(to: URL(fileURLWithPath: id))
            try! fm.setAttributes([.modificationDate: sameDate ? date : Date()], ofItemAtPath: id)
            // Löschen, bevor die App die neue Datei kennt
            await m.deleteConfirmed([id]); print("  Löschen vor dem Suchen: Datei noch da:", fm.fileExists(atPath: id), m.notice ?? "-"); await wait()
            await pressCmdR()
            print("  Marke weg:", m.marks[id] == nil, "Rückgängig holt sie zurück:", { m.undo(); return m.marks[id] != nil }()); await shot("a\(round)-3-ersetzt", { nil })
            m.loupeID = nil
        }
        let id = root + "/IMG_4640.jpg", n = m.items.count
        if !m.isOut(id) { m.toggle(id) }; m.section = .tray; await m.askDelete(); await shot("b-1-dialog", { NSApp.windows.first { $0.isSheet && $0.isVisible } })
        await m.deleteConfirmed([id]); await wait()
        print("LÖSCHEN", m.notice ?? "-", "aus dem Ordner weg:", !fm.fileExists(atPath: id), "Bestand", n, "->", m.items.count); await shot("b-2-danach", { nil })
    }
}

/// Verhält sich wie iCloud-Fotos mit „Speicher optimieren“: lokal nur klein, groß erst nach einer Weile.
final class CloudFake: PhotoSource, @unchecked Sendable {
    let base: any PhotoSource; var loaded = 0, offline = false
    init(_ b: any PhotoSource) { base = b }
    var isPhotosLibrary: Bool { base.isPhotosLibrary }
    func list() async throws -> [Item] { try await base.list() }
    func bytes(of id: String) -> Int64 { base.bytes(of: id) }
    func image(_ id: String, edge: Int, network: Bool) async -> LoadedImage {
        guard edge > 400 else { return await base.image(id, edge: edge, network: false) }
        if !network { return LoadedImage(image: await base.image(id, edge: 120, network: false).image, inCloud: true) }
        loaded += 1; try? await Task.sleep(for: .seconds(2.5))
        return offline ? LoadedImage(image: nil, inCloud: true) : await base.image(id, edge: edge, network: true)
    }
    /// Behauptet Erfolg, lässt aber die Hälfte stehen. Es wird nichts angefasst.
    func moveToTrash(_ ids: [String]) async throws -> TrashResult { TrashResult(gone: Set(ids.prefix(ids.count / 2))) }
    func bursts(_ keys: Set<String>) -> [String: BurstState] { base.bursts(keys) }
    func replaced(among items: [Item]) -> [String] { base.replaced(among: items) }
    func favorites(among ids: [String]) -> Set<String> { base.favorites(among: ids) }
}
#endif
