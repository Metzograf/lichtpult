#if PRUEFSTAND
import AppKit
import LichtpultKit

/// Nur für Tests mit LICHTPULT_ORDNER: fotografiert das eigene Fenster in jeder Ansicht, ohne Bildschirmaufnahme-Freigabe.
@MainActor
enum Snapshots {
    static var query = ""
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
        }
        NSApp.terminate(nil)
    }
}
#endif
