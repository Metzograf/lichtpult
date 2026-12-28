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
            if let g = m.series.first { m.section = .series; m.keepOnlyBest(g) }
            await shot("\(look)-4-strecken")
            m.section = .tray; await shot("\(look)-5-ablage")
            await m.askDelete(); await shot("\(look)-6-dialog", { w.attachedSheet }); m.confirming = false
            m.section = .overview
            if let id = m.findings[.blurred]?.last { m.show(id, in: m.findings[.blurred]!) }
            await shot("\(look)-7-lupe"); m.loupeID = nil
            _ = await m.search("Vogel"); query = "Vogel"; m.section = .search; await shot("\(look)-8-suche")
            m.clearTray()
        }
        // Löschweg einmal echt durchspielen, nur im Testordner.
        // Die Markerdatei legt nur die Werkbank an. Ohne sie wird nichts gelöscht.
        let root = env["LICHTPULT_ORDNER"]!
        if FileManager.default.fileExists(atPath: root + "/.lichtpult-testordner"), let id = m.findings[.black]?.first, id.hasPrefix(root + "/") {
            m.keep(id); m.toggle(id); m.toggle(id); print("BEHALTEN bleibt:", m.marks[id] == .keep); m.toggle(id); let n = m.items.count
            await m.deleteConfirmed([id])
            print("LÖSCHTEST", m.notice ?? "-", "Datei weg:", !FileManager.default.fileExists(atPath: id), "Bestand:", n, "->", m.items.count, "Ablage:", m.out.count)
        }
        NSApp.terminate(nil)
    }
}
#endif
