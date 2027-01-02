#if TESTBED
import AppKit
import AVKit
import LysbordKit

/// Only for tests with LYSBORD_FOLDER: photographs the app's own window in each view, without the screen recording permission.
@MainActor
enum Snapshots {
    static var query = ""
    /// First start, for screenshots: this step is visible.
    static var onboarding: Int? = ProcessInfo.processInfo.environment["LYSBORD_ONBOARDING"] == nil ? nil : 0 { didSet { tick.n += 1 } }
    static var tall = false
    /// Pretends that the pointer is over this photo.
    static var hover: String? { didSet { tick.n += 1 } }
    @Observable final class Tick { var n = 0 }
    static let tick = Tick()
    static var spots: [String: CGRect] = [:]
    static var watch: ((AppModel.Mark?) -> Void)?
    static func runIfAsked(_ m: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        guard env["LYSBORD_FOLDER"] != nil, let dir = env["LYSBORD_SHOTS"] else { return }
        if env["LYSBORD_SCAN_SHOTS"] != nil {   // capture the view during the scan
            var n = 0
            while n < 400, m.phase != .ready || m.scanning || n == 0 {
                if let w = NSApp.windows.first(where: { $0.isVisible }), let v = w.contentView?.superview {
                    if n == 0 { w.setContentSize(.init(width: 1320, height: 860)); NSApp.appearance = NSAppearance(named: .aqua) }
                    if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: r)
                        try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appending(path: String(format: "scan-%03d.png", n)))
                    }
                    n += 1
                }
                try? await Task.sleep(for: .seconds(0.9))
            }
            NSApp.terminate(nil); return
        }
        if onboarding != nil {   // First start: steps, setup with a real download and scan
            while NSApp.windows.first(where: { $0.isVisible }) == nil { try? await Task.sleep(for: .seconds(0.2)) }
            let w = NSApp.windows.first { $0.isVisible }!; w.setContentSize(.init(width: 1320, height: 860))
            func shot(_ n: String) async {
                try? await Task.sleep(for: .seconds(1.2)); guard let v = w.contentView?.superview, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appending(path: "\(n).png"))
            }
            for (look, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                NSApp.appearance = NSAppearance(named: name); m.phase = .welcome
                for s in 0...2 { onboarding = s; if s == 0 { try? await Task.sleep(for: .seconds(1.5)) }; await shot("\(look)-\(s + 1)") }
                m.phase = .denied; await shot("\(look)-denied")
            }
            guard let id = env["LYSBORD_MODEL"], let spec = EmbeddingModel.all.first(where: { $0.id == id }) else { NSApp.terminate(nil); return }
            NSApp.appearance = NSAppearance(named: .aqua); let t0 = Date()
            m.begin(folder: nil, with: spec); try? await Task.sleep(for: .seconds(3)); await shot("start")
            while m.installing != nil || m.scanning { try? await Task.sleep(for: .seconds(1)) }
            try? await Task.sleep(for: .seconds(3))
            print("SET UP", m.installed.keys.sorted(), "active", m.activeModel.id, "photos", m.items.count, "searchable", m.searchable, "errors", m.modelError ?? "-", m.scanError ?? "-", "seconds", Int(Date().timeIntervalSince(t0)))
            for q in ["dog on a beach", "receipt"] { print("SEARCH", q, await m.search(q).prefix(4).map { URL(fileURLWithPath: $0).lastPathComponent }) }
            await shot("done"); NSApp.terminate(nil); return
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
        if env["LYSBORD_FEEDBACK"] != nil {   // Feedback, and the question after a real crash of the test app
            for _ in 0..<25 where m.crash == nil { try? await Task.sleep(for: .seconds(1)) }
            let c = m.crash; print("CRASH", c?.text ?? "none")
            for (look, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                NSApp.appearance = NSAppearance(named: name); m.crash = c; m.section = .overview; await shot("\(look)-crash-note"); m.crash = nil
                for (k, d) in [("feedback", FeedbackDraft()), ("report", FeedbackDraft(crash: c))] { m.feedback = d; await shot("\(look)-\(k)") { w.attachedSheet }; m.feedback = nil; try? await Task.sleep(for: .seconds(1)) }
            }
            // Write, press Return, then open the email with Command-Return.
            func press(_ flags: NSEvent.ModifierFlags) {
                guard let s = w.attachedSheet, let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: s.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) else { return }
                if !s.performKeyEquivalent(with: e) { s.sendEvent(e) }
            }
            for d in [FeedbackDraft(), FeedbackDraft(crash: c)] {
                m.feedback = d; try? await Task.sleep(for: .seconds(1.5))
                guard let t = w.attachedSheet?.firstResponder as? NSTextView else { print("NO TEXT FIELD"); continue }
                t.insertText("Größe 1 + 1 & mehr?", replacementRange: t.selectedRange()); press([]); t.insertText("写真 #2", replacementRange: t.selectedRange())
                try? await Task.sleep(for: .seconds(0.5)); print("TEXT", t.string.debugDescription); press(.command)
                await shot("light-opened-\(d.crash == nil ? "feedback" : "report")") { w.attachedSheet }; m.feedback = nil; try? await Task.sleep(for: .seconds(1))
            }
            NSApp.terminate(nil); return
        }
        if let mode = env["LYSBORD_UPDATE"] {   // Updates from a local server, see LYSBORD_FEED
            let u = m.updates; for _ in 0..<40 where u.checked == nil || u.working { try? await Task.sleep(for: .seconds(0.25)) }
            print("UPDATE", Updates.current, "newer", u.newer.map(\.version), "can install", u.canInstall, "step", u.step, "notice", m.notice ?? "-")
            if mode == "install" || mode == "cancel" {
                guard !u.newer.isEmpty else { await shot("after-update"); NSApp.terminate(nil); return }
                m.section = .settings; u.install(m)
                if mode == "cancel" { try? await Task.sleep(for: .seconds(0.1)); u.cancel() }
                while u.working { try? await Task.sleep(for: .seconds(0.1)) }
                print("STOPPED", u.step); NSApp.terminate(nil); return
            }
            for (look, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                NSApp.appearance = NSAppearance(named: name); m.section = .overview; await shot("\(look)-1-overview")
                m.section = .settings; await shot("\(look)-2-settings")
                u.show(.loading(0.42)); await shot("\(look)-3-loading"); u.show(.failed(L("The update is damaged or does not come from the developer. Nothing was changed."))); await shot("\(look)-4-failed"); u.show(.idle)
                u.history = true; await shot("\(look)-5-changelog") { w.attachedSheet }; u.history = false; try? await Task.sleep(for: .seconds(1))
            }
            NSApp.terminate(nil); return
        }
        if env["LYSBORD_FILM"] != nil {   // Play videos in the large view, also as if they were only in iCloud
            w.makeKeyAndOrderFront(nil); NSApp.activate()
            func find<V: NSView>(_ v: NSView?, _ t: V.Type) -> V? { guard let v else { return nil }; return v as? V ?? v.subviews.lazy.compactMap { find($0, t) }.first }
            var view: AVPlayerView? { find(w.contentView, AVPlayerView.self) }
            func state() -> String { guard let v = view, let p = v.player else { return "no player" }; return "\(p.timeControlStatus == .playing ? "playing" : p.timeControlStatus == .paused ? "paused" : "waiting") at \(String(format: "%.1f", p.currentTime().seconds)) picture \(v.isReadyForDisplay)" }
            func key(_ c: String, _ code: UInt16) async {
                for t in [NSEvent.EventType.keyDown, .keyUp] { w.sendEvent(NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!) }
                try? await Task.sleep(for: .seconds(0.5))
            }
            func click(_ p: NSPoint) async {
                for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { w.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }
                try? await Task.sleep(for: .seconds(0.6))
            }
            func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
            let all = m.items.sorted { $0.name < $1.name }.map(\.id), hold = Double(env["LYSBORD_FILM"]!) ?? 0
            func id(_ n: String) -> String { all.first { $0.hasSuffix("/" + n) }! }
            let wide = id("b-wide.mp4"), stage = NSPoint(x: (w.contentView!.bounds.width - 301) / 2, y: w.contentView!.bounds.height / 2)
            NSApp.appearance = NSAppearance(named: .aqua)
            m.show(wide, in: all); await shot("film-1-still"); print("STILL:", state()); await pause(hold)
            await click(stage); await pause(1.5); print("CLICK on play:", state(), "WINDOW", w.windowNumber); await shot("film-2-playing"); await pause(hold)
            await key(" ", 49); print("SPACE:", state()); await key(" ", 49); print("SPACE:", state())
            await key("x", 7); print("X:", m.isOut(wide), state()); await key("k", 40); print("K:", m.marks[wide]?.rawValue ?? "-", state())
            if let v = view { await click(v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil)) }
            await key("x", 7); print("X after a click into the video:", m.isOut(wide), state()); m.clearTray()
            let old = view?.player; await key("\u{F703}", 124); print("RIGHT ARROW:", m.loupeID.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "-", state(), "old one stopped:", old?.rate == 0, old?.currentItem == nil)
            m.loupeID = id("c-tall.mov"); await pause(0.5); await key(" ", 49); await pause(1.5); print("TALL:", state()); await shot("film-3-tall"); await pause(hold)
            await pause(5); print("AT THE END:", state()); await key(" ", 49); await pause(0.5); print("AGAIN:", state())
            let p2 = view?.player; await key("\u{1B}", 53); print("ESCAPE:", m.loupeID == nil, "stopped:", p2?.currentItem == nil)
            m.show(id("d-broken.mp4"), in: all); await pause(0.5); await key(" ", 49); await pause(1); print("BROKEN:", state()); await shot("film-4-broken"); m.loupeID = nil; await pause(0.5)
            let real = m.sourceNow!, cloud = CloudFake(real); m.swap(source: cloud); m.show(wide, in: all); await pause(0.5)
            print("CLOUD before play, loads:", cloud.videos); await key(" ", 49); await pause(0.2); await shot("film-5-cloud"); await pause(hold); await pause(2.5); print("CLOUD:", state(), "loads:", cloud.videos)
            m.loupeID = nil; await pause(0.5); m.show(wide, in: all); await pause(0.5); await key(" ", 49); await pause(0.3); await key("\u{F703}", 124); await pause(3); print("LEFT while loading:", state())
            cloud.offline = true; m.loupeID = nil; await pause(0.5); m.show(wide, in: all); await pause(0.5); await key(" ", 49); await pause(3); print("OFFLINE:", state()); await shot("film-6-offline")
            cloud.offline = false; await key(" ", 49); await pause(3.5); print("TRY AGAIN:", state()); m.loupeID = nil; m.swap(source: real)
            await pause(0.5); m.show(id("a-photo.jpg"), in: all); await pause(0.5); await key(" ", 49); print("SPACE on a photo closes:", m.loupeID == nil)
            NSApp.appearance = NSAppearance(named: .darkAqua); m.show(wide, in: all); await shot("film-7-dark"); NSApp.terminate(nil); return
        }
        if env["LYSBORD_SAFETY"] != nil {   // Replace a file, delete, old folder: only in its own test folder
            await safety(m, env["LYSBORD_FOLDER"]!, shot); NSApp.terminate(nil); return
        }
        if env["LYSBORD_SITE"] != nil {   // Window pictures for the website, with our own test photos
            func n(_ id: String) -> String { URL(fileURLWithPath: id).deletingPathExtension().lastPathComponent }
            NSApp.appearance = NSAppearance(named: .aqua); try? await Task.sleep(for: .seconds(2))
            for _ in 0..<60 where !m.purposeReady { try? await Task.sleep(for: .seconds(1)) }
            print("LIMIT", Int(((1 - m.judge.blurLimit) * 100).rounded()))
            for i in m.items.sorted(by: { $0.name < $1.name }) {
                let x = i.metrics, f = m.findings.filter { $0.value.contains(i.id) }.keys.map(\.title).sorted()
                print("PHOTO", n(i.id), "|", x.map { _ in "\(Int(((1 - min(1, m.judge.score(i))) * 100).rounded()))" } ?? "-", "|", f.joined(separator: ", "), "|", m.series.firstIndex { $0.ids.contains(i.id) }.map { "S\($0 + 1)" } ?? "", "|", m.duplicates.firstIndex { $0.ids.contains(i.id) }.map { "D\($0 + 1)" } ?? "", "|", m.purpose.motif[i.id].flatMap { Motif.named($0)?.title } ?? (m.purpose.held.contains(i.id) ? "held" : ""), "|", Fmt.when(i.created, i.created))
            }
            for (k, g) in m.series.enumerated() { print("SCENE", k + 1, g.ids.map(n), "best", n(g.best)) }
            m.section = .overview; await shot("1-overview")
            m.section = .series; await shot("2a-scenes")
            for k in ["IMG_4579", "IMG_4580"] { if let id = m.items.first(where: { n($0.id) == k })?.id, !m.isOut(id) { m.toggle(id) } }
            m.section = .overview; m.section = .series; await shot("2-scenes")
            m.section = .finding(.blurred); await shot("3-blurred")
            let before = m.strictness; m.strictness = 1; try? await Task.sleep(for: .seconds(2)); await shot("3b-blurred-more")
            print("SLIDER FULLY RIGHT, LIMIT", Int(((1 - m.judge.blurLimit) * 100).rounded()), (m.findings[.blurred] ?? []).map(n).sorted()); m.strictness = before; try? await Task.sleep(for: .seconds(1))
            m.section = .purpose; await shot("4-reminder")
            for k in ["IMG_4578", "IMG_4550"] { if let id = m.items.first(where: { n($0.id) == k })?.id { m.show(id, in: m.series.first { $0.ids.contains(id) }?.ids ?? [id]); await shot("5-large-\(k)"); m.loupeID = nil } }
            for (k, q) in [("dog", "dog on a beach"), ("receipt", "receipt")] { let r = await m.search(q); print("SEARCH", q, r.prefix(8).map(n)); query = q; m.section = .overview; try? await Task.sleep(for: .seconds(0.5)); m.section = .search; try? await Task.sleep(for: .seconds(2)); await shot("6-search-\(k)") }
            for f in [Finding.blurred, .black, .white, .blank] { m.putOut(Array((m.findings[f] ?? []).prefix(4))) }
            try? await Task.sleep(for: .seconds(6)); m.section = .tray; await shot("7-tray"); await m.askDelete(); await shot("7b-dialog") { w.attachedSheet }; m.confirming = false; try? await Task.sleep(for: .seconds(1))
            m.section = .forYou; await shot("8-for-you"); m.explaining = true; await shot("8b-learning") { w.attachedSheet }; m.explaining = false
            print("DONE", m.items.count, m.searchable); NSApp.terminate(nil); return
        }
        if env["LYSBORD_LANGUAGES"] != nil {   // only the views, once for each language
            NSApp.appearance = NSAppearance(named: .aqua); m.clearTray(); m.forgetLessons()
            for n in [0, 1, 2, 5, 11, 21, 23815] { print("PLURAL", n, "|", Fmt.pictures(n), "|", Fmt.scenes(n), "|", L("\(n) photos could go"), "|", L("macOS did not delete \(n) photos. They stay here.")) }
            print("TIME", Fmt.left(30), "|", Fmt.left(600), "|", Fmt.left(9000), "|", Fmt.day(m.items.first?.created), "|", Fmt.bytes(1_234_567_890), "|", Fmt.percent(42), "|", Fmt.list("A", "B"))
            m.section = .overview; await shot("01-overview")
            m.section = .forYou; await shot("02-for-you-start")
            let ids = m.items.filter { $0.kind == .photo && ($0.metrics?.p99 ?? 0) > 0.2 }.map(\.id).sorted()
            for id in ids where id.contains("Ball") || id.contains("ball") || ["Guitar", "Drum", "Golf", "Hockey", "Tennis", "Soccer", "Bowling", "Target", "Piano", "Violin", "zweck"].contains(where: id.contains) { m.answer(id, keep: false) }
            for id in ids where m.marks[id] == nil && (id.contains("Flower") || id.contains("Bird") || id.contains("Parrot") || id.contains("Owl") || id.hashValue % 2 == 0) { m.answer(id, keep: true) }
            try? await Task.sleep(for: .seconds(3)); m.fillForYou(); m.forYouLimit = 0.6; await shot("03-for-you")
            m.section = .settings; await shot("04-settings"); w.setContentSize(.init(width: 1320, height: 2300)); await shot("05-settings-full"); w.setContentSize(.init(width: 1320, height: 860))
            tall = true; m.explaining = true; await shot("06-explanation") { w.attachedSheet }; m.explaining = false; tall = false; try? await Task.sleep(for: .seconds(1))
            m.clearTray(); m.section = .finding(.blurred); for id in (m.findings[.blurred] ?? []).prefix(4) where !m.isOut(id) { m.toggle(id) }; await shot("07-blurred")
            m.section = .series; if let g = m.series.first { m.putOut(m.surplus(g)) }; await shot("08-scenes")
            m.section = .duplicates; await shot("09-duplicates"); m.section = .purpose; await shot("10-reminder")
            if let o = m.purpose.occasions.first { m.showAlike([o.ids[0]], title: Motif.all.first { $0.id == o.motif }?.title ?? ""); await shot("11-alike") }
            m.section = .tray; await shot("12-tray"); await m.askDelete(); await shot("13-dialog") { w.attachedSheet }; m.confirming = false; try? await Task.sleep(for: .seconds(1))
            m.section = .overview; if let id = m.findings[.blurred]?.last { m.show(id, in: m.findings[.blurred]!) }; await shot("14-large"); m.loupeID = nil
            m.section = .search; await shot("15-search"); print("DONE", Bundle.main.preferredLocalizations); NSApp.terminate(nil); return
        }
        for (look, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: name)
            m.section = .overview; await shot("\(look)-1-overview")
            m.section = .finding(.blurred); await shot("\(look)-2-blurred")
            for id in (m.findings[.blurred] ?? []).prefix(4) where !m.isOut(id) { m.toggle(id) }
            await shot("\(look)-3-marked")
            if let g = m.series.first(where: { $0.ids.count > 3 }) {
                m.section = .series
                let first = m.keepers(g), extra = g.ids.filter { !first.contains($0) }.prefix(2)
                for id in extra { m.toggleKeep(id, in: g) }
                print("KEEP SEVERAL:", m.keepers(g) == first.union(extra), m.keepers(g).count)
                m.putOut(m.surplus(g))
                print("REST IN TRAY:", m.surplus(g).allSatisfy(m.isOut), "kept ones free:", !m.keepers(g).contains(where: m.isOut))
                m.toggleKeep(extra[0], in: g); print("UNSELECT:", !m.keepers(g).contains(extra[0])); m.toggleKeep(extra[0], in: g)
            }
            await shot("\(look)-4-scenes")
            m.section = .tray; await shot("\(look)-5-tray")
            await m.askDelete(); await shot("\(look)-6-dialog", { w.attachedSheet }); m.confirming = false
            m.section = .overview
            if let id = m.findings[.blurred]?.last { m.show(id, in: m.findings[.blurred]!) }
            await shot("\(look)-7-loupe"); m.loupeID = nil
            _ = await m.search("bird"); query = "bird"; m.section = .search; await shot("\(look)-8-search")
            m.loupeID = nil; m.section = .settings; await shot("\(look)-9-settings")
            m.clearTray()
        }
        if !m.purpose.occasions.isEmpty {
            NSApp.appearance = NSAppearance(named: .aqua); let o = m.purpose.occasions[0]
            for g in m.purpose.occasions { print("REMINDER:", g.motif, g.year ?? 0, g.ids.map { URL(fileURLWithPath: $0).lastPathComponent }) }
            print("HELD BACK:", m.purpose.held.map { URL(fileURLWithPath: $0).lastPathComponent }.sorted())
            m.section = .purpose; try? await Task.sleep(for: .seconds(1)); m.putOut(Array(o.ids.dropFirst())); m.keep(o.ids[0])
            print("LEARNED:", m.lessons.count, "kept of these", m.lessons.count { $0.keep }); await shot("light-10-reminder")
            m.refreshPurpose(); try? await Task.sleep(for: .seconds(1)); print("STAYS:", m.purpose.motif[o.ids[0]] != nil)
            m.showAlike([o.ids[0]], title: "Test"); await shot("light-11-more-like-this"); print("MORE LIKE THIS:", m.alike.ids.count)
            NSApp.appearance = NSAppearance(named: .darkAqua); m.section = .purpose; await shot("dark-10-reminder")
            print("KEPT ones gone after return:", m.purpose.motif[o.ids[0]] == nil, "tray still there:", o.ids.dropFirst().allSatisfy { m.purpose.motif[$0] != nil })
            m.purposeOptions.enabled.remove(o.motif); try? await Task.sleep(for: .seconds(1.5)); print("SUBJECT OFF:", !m.purpose.occasions.contains { $0.motif == o.motif }); m.purposeOptions = .init()
            m.undo(); m.undo(); print("UNDO:", m.lessons.count, m.out.count); try? await Task.sleep(for: .seconds(1))
            print("BACK AGAIN:", o.ids.allSatisfy { m.purpose.motif[$0] != nil }); NSApp.appearance = NSAppearance(named: .aqua)
        }
        // Learning: simulated preference "flowers and birds stay, balls and instruments go"
        do {
            NSApp.appearance = NSAppearance(named: .aqua); m.clearTray(); m.forgetLessons(); m.section = .forYou; await shot("light-12-for-you-start"); tall = true; m.explaining = true; await shot("light-26-explanation-empty") { w.attachedSheet }; m.explaining = false; tall = false; try? await Task.sleep(for: .seconds(1))
            print("QUESTIONS:", m.questions.count, "suggestions before learning:", m.forYou.count)
            func name(_ id: String) -> String { URL(fileURLWithPath: id).lastPathComponent }
            let play = ["ball", "Ball", "Golf", "Hockey", "Tennis", "Soccer", "Bowling", "Target", "Drum", "Guitar", "Piano", "Violin", "Turntable", "zweck"]
            func gone(_ id: String) -> Bool { play.contains { name(id).contains($0) } }
            let all = m.items.filter { $0.kind == .photo && m.marks[$0.id] == nil && ($0.metrics?.p99 ?? 0) > 0.2 }.map(\.id).sorted()
            let test = all.enumerated().filter { $0.offset % 4 == 0 }.map(\.element), learn = all.enumerated().filter { $0.offset % 4 != 0 }.map(\.element)
            for id in learn { m.answer(id, keep: !gone(id)) }
            try? await Task.sleep(for: .seconds(3)); m.fillForYou()
            print("LEARNED:", m.decidedOut, "remove", m.decidedKeep, "kept, quality", m.taste?.quality ?? -1, "useful", m.taste?.isUseful ?? false)
            let right = test.count { ((m.tasteValues[$0] ?? 0.5) > 0.5) == gone($0) }; print("UNKNOWN right:", right, "of", test.count)
            print("SUGGESTIONS:", m.forYou.count, "wrong of these:", m.forYou.filter { !gone($0) }.map(name)); m.forYouLimit = 0.6; await shot("light-12-for-you")
            NSApp.appearance = NSAppearance(named: .darkAqua); await shot("dark-12-for-you"); NSApp.appearance = NSAppearance(named: .aqua)
            let n = m.decisions.count; m.answer(m.questions[0], keep: true); print("NEW:", m.decisions.count == n + 1); m.undo(); print("TAKEN BACK:", m.decisions.count == n)
            m.section = .tray; let x = m.out[0], weight = m.decisions[x]?.weight; m.toggle(x); print("PUT BACK:", m.decisions[x] == nil); m.toggle(x); print("OUT AGAIN:", m.decisions[x]?.weight == weight)
            m.section = .settings; await shot("light-13-learning")
            m.explaining = true; await shot("light-24-explanation") { w.attachedSheet }; m.explaining = false; try? await Task.sleep(for: .seconds(1))
            tall = true; m.explaining = true; await shot("light-25-explanation-full") { w.attachedSheet }; NSApp.appearance = NSAppearance(named: .darkAqua); await shot("dark-25-explanation-full") { w.attachedSheet }
            NSApp.appearance = NSAppearance(named: .aqua); m.explaining = false; try? await Task.sleep(for: .seconds(1))
            if let t = m.taste { let e = m.tasteExamples(); print("EXPLANATION examples:", e.count, "sum is right:", e.allSatisfy { id in let i = m.byID[id]!, v = m.vector(id)!; let s = t.reasons(i, v).reduce(Float(0)) { $0 + $1.push }; return abs(1 / (1 + exp(-s)) - m.tasteValues[id]!) < 0.001 }, "tested:", t.tested.count) }
            m.clearTray(); for id in m.marks.keys { m.keep(id) }
            m.section = .series; let g = m.series[0], other = g.ids.first { $0 != g.best }!; m.toggleKeep(other, in: g); m.set(release: g.best, in: g)
            let before = m.decisions.count; m.putOut(m.surplus(g)); print("SCENE teaches:", m.preferences[g.id]?.count ?? 0, "weight", m.preferences[g.id]?.first?.weight ?? 0, "surplus is no decision:", m.decisions.count == before)
            m.undo(); print("SCENE back:", m.preferences[g.id] == nil)
            m.learning = false; try? await Task.sleep(for: .seconds(1)); print("OFF:", m.taste == nil, m.tasteValues.isEmpty); m.learning = true
            m.forgetLessons(); print("FORGOTTEN:", m.decisions.isEmpty, m.preferences.isEmpty, "marks stay:", !m.marks.isEmpty)
            m.clearTray(); for id in m.marks.keys { m.keep(id) }; m.section = .overview
        }
        // Operation: real mouse clicks into the window
        do {
            NSApp.appearance = NSAppearance(named: .aqua); m.clearTray(); for id in m.marks.keys where m.marks[id] == .keep { m.keep(id) }
            m.section = .month(m.months.max { $0.total < $1.total }!.month); try? await Task.sleep(for: .seconds(1))
            let ids = m.ids(in: m.months.max { $0.total < $1.total }!.month), first = ids[0]
            func click(_ x: CGFloat, _ y: CGFloat) async {   // y from the top
                let p = NSPoint(x: x, y: w.contentView!.superview!.bounds.height - y)
                for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { w.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }
                try? await Task.sleep(for: .seconds(0.6))
            }
            m.section = .series; try? await Task.sleep(for: .seconds(1)); await click(406, 66)
            func pop() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") } }
            print("INFO opens:", pop() != nil); await shot("light-29-info", pop); pop()?.close(); m.section = .month(m.months.max { $0.total < $1.total }!.month); try? await Task.sleep(for: .seconds(1))
            hover = first; await shot("light-14-tile")
            let edge = spots[first]!; print("AREA", edge)
            var steps: [AppModel.Mark?] = []; watch = { steps.append($0) }
            await click(edge.midX, edge.midY); print("CLICK on photo enlarges:", m.loupeID == first, "without a mark:", m.marks[first] == nil, steps.count); await shot("light-15-large"); m.loupeID = nil; try? await Task.sleep(for: .seconds(0.4))
            await click(edge.maxX - 7 - 3 - 28 - 2 - 14, edge.maxY - 7 - 3 - 14); print("CLICK Keep:", m.marks[first] == .keep, "steps:", steps.map { $0?.rawValue ?? "-" }, "large:", m.loupeID != nil); steps = []
            await click(edge.maxX - 11 - 3 - 14, edge.maxY - 11 - 3 - 14); print("CLICK Remove:", m.marks[first] == .out, "steps:", steps.map { $0?.rawValue ?? "-" }, "large:", m.loupeID != nil)
            watch = nil; hover = nil; m.keep(ids[1]); m.toggle(ids[2]); hover = ids[3]; await shot("light-16-states")
            NSApp.appearance = NSAppearance(named: .darkAqua); await shot("dark-16-states"); m.show(ids[1], in: ids); await shot("dark-15-large"); m.loupeID = nil; NSApp.appearance = NSAppearance(named: .aqua); hover = nil
            m.putOut(Array(ids[4...6])); m.suspectsUntil(.distantFuture); m.section = .tray; await shot("light-17-tray-review"); print("REVIEW:", m.suspects.count, "of", m.out.count); m.confirmSuspects(); print("REVIEWED:", m.suspects.isEmpty, m.out.count); UserDefaults.standard.removeObject(forKey: "vergroessertGeprueft")
            // Back: filter, nested "More like this" and large view
            let o = m.purpose.occasions[1]; m.section = .purpose; m.purposeOnly = o.motif; m.purposeAnchor = o.id; m.showAlike(o.ids, title: "A"); let a = m.alike.ids
            m.show(a[0], in: a); m.showAlike([a[0]], title: "B"); await shot("light-18-more-like-this"); m.goBack(); print("BACK 1:", m.section == .alike, m.alike.title == "A", m.alike.ids == a, m.loupeID == a[0]); m.loupeID = nil
            m.goBack(); print("BACK 2:", m.section == .purpose, m.purposeOnly == o.motif); try? await Task.sleep(for: .seconds(1)); m.purposeOnly = nil
            // iCloud: a photo with only a small preview on this Mac
            // Burst that is only partly in the tray
            do {
                let b = Array(ids[4...8]); m.clearTray(); for id in m.marks.keys { m.keep(id) }; m.fakeBurst(b); m.burstStates = ["testbed": BurstState(members: Set(b), leads: [b[0]], picked: false)]; m.putOut([b[0], b[1], b[2], ids[0]]); m.section = .tray
                print("BURST held back:", m.heldBack.count, "bursts:", m.heldBursts.map(\.ids.count)); await shot("light-22-burst-strip")
                m.toggle(ids[0]); m.keep(b[4]); await shot("light-23-bursts"); NSApp.appearance = NSAppearance(named: .darkAqua); await shot("dark-23-bursts"); NSApp.appearance = NSAppearance(named: .aqua)
                m.confirming = true; await shot("light-27-burst-dialog") { w.attachedSheet }; m.confirming = false; print("BURST deletable:", m.burstPlan.partial == [b[1], b[2]], "only key photo stays:", m.heldBack == [b[0]])
                m.burstStates["testbed"]!.picked = true; print("BURST with selection:", m.heldBack.count); await shot("light-28-burst-row"); m.burstStates = [:]; print("BURST unknown:", m.heldBack.count); m.burstStates = ["testbed": BurstState(members: Set(b), leads: [b[0]], picked: false)]
                m.putOut([b[3], b[4]]); print("BURST kept ones stay:", m.marks[b[4]] == .keep, "still held:", m.heldBack.count)
                m.keep(b[4]); m.putOut([b[4]]); print("BURST complete:", m.heldBack.count, "tray:", m.out.count)
                let base = m.sourceNow!; m.swap(source: CloudFake(base)); let n = m.items.count, had = m.deleted.count
                await m.deleteConfirmed(b); while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
                print("CHECK:", m.notice ?? "-", "items", n, "->", m.items.count, "tray:", m.out.count, "total +", m.deleted.count - had, "files there:", b.allSatisfy { FileManager.default.fileExists(atPath: $0) })
                m.swap(source: base); m.fakeBurst(nil); m.clearTray(); m.notice = nil
            }
            let real = m.sourceNow!, cloud = CloudFake(real); m.swap(source: cloud); let c = m.items.first { $0.width >= 700 && $0.kind == .photo && m.marks[$0.id] == nil }!.id
            m.show(c, in: [c]); try? await Task.sleep(for: .seconds(0.7)); await shot("light-19-cloud-loading"); try? await Task.sleep(for: .seconds(2.5)); await shot("light-20-cloud-ready")
            print("ICLOUD: requests with network", cloud.loaded, "mark:", m.marks[c] == nil); m.loupeID = nil
            cloud.offline = true; m.show(c, in: [c]); try? await Task.sleep(for: .seconds(3.5)); await shot("light-21-cloud-offline"); m.loupeID = nil; m.swap(source: real)
            m.clearTray(); for id in m.marks.keys { m.keep(id) }; m.section = .overview
        }
        let t0 = m.tuning, s0 = m.series.count; m.tuning.series = 0.95; m.tuning.gap = 30; try? await Task.sleep(for: .seconds(1.5))
        print("PARAMETERS act:", s0, "->", m.series.count); m.tuning = t0; try? await Task.sleep(for: .seconds(1.5)); print("back:", m.series.count)
        if env["LYSBORD_DATA"] != nil {   // only with its own data folder, never with the real model
            let b = m.activeModel, n = m.vectorCounts[b.kind] ?? 0, k = m.items.count
            await m.use(.large); print("CHANGE:", m.activeModel.title, "durchsuchbar", m.searchable, "items", m.items.count == k)
            await m.use(b); while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
            print("BACK:", m.activeModel.title, "durchsuchbar", m.searchable, "of", n)
            await m.removeModel(b); print("MODEL GONE:", m.installed[b.id] == nil, "vectors", m.vectorCounts[b.kind] ?? 0, "of", n, m.modelError ?? "")
            await shot("model-deleted")
            if env["LYSBORD_LIVE_DOWNLOAD"] != nil {
                m.install(b); try? await Task.sleep(for: .seconds(2)); await shot("model-loading")
                while m.installing != nil { try? await Task.sleep(for: .seconds(0.3)) }
                let r = await m.search("owl"); print("REINSTALLED:", m.installed[b.id] != nil, m.modelError ?? "", "search:", r.first ?? "-")
            }
        }
        do {   // "Find new" reports what was added
            m.scan(tell: true); while m.scanning { try? await Task.sleep(for: .seconds(0.1)) }; print("FIND without new:", m.notice ?? "-"); m.section = .overview; await shot("light-30-find")
            let root = env["LYSBORD_FOLDER"]!, a = m.items.first { $0.kind == .photo }!.id, b = root + "/new_photo.jpg", marks = m.marks.count
            if a.hasPrefix(root + "/"), FileManager.default.fileExists(atPath: root + "/.lysbord-test-folder") {
                try? FileManager.default.copyItem(atPath: a, toPath: b); m.scan(tell: true); while m.scanning { try? await Task.sleep(for: .seconds(0.1)) }
                print("FIND with new:", m.notice ?? "-", "there:", m.byID[b] != nil, "marks equal:", m.marks.count == marks); try? FileManager.default.removeItem(atPath: b); m.scan(); while m.scanning { try? await Task.sleep(for: .seconds(0.1)) }
            }
        }
        // Run the deletion once for real, only in the test folder.
        // Only the workbench creates the marker file. Without it, nothing is deleted.
        let root = env["LYSBORD_FOLDER"]!
        if FileManager.default.fileExists(atPath: root + "/.lysbord-test-folder"), let id = m.findings[.black]?.first, id.hasPrefix(root + "/") {
            m.keep(id); m.toggle(id); m.toggle(id); print("KEEP stays:", m.marks[id] == .keep); m.toggle(id); let n = m.items.count
            let d0 = m.byID[id]!.modified!
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: id)
            await m.deleteConfirmed([id]); print("REPLACED FILE stays:", FileManager.default.fileExists(atPath: id), m.notice ?? "-")
            while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
            print("MARK expired:", !m.isOut(id), "new date:", m.byID[id]!.modified! != d0)
            await m.deleteConfirmed([id]); print("WITHOUT MARK stays:", FileManager.default.fileExists(atPath: id))
            while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
            m.toggle(id)
            await m.deleteConfirmed([id])
            print("DELETE TEST", m.notice ?? "-", "file gone:", !FileManager.default.fileExists(atPath: id), "items:", n, "->", m.items.count, "tray:", m.out.count, "total:", m.deleted.count, m.deleted.bytes); await shot("bilanz")
            // If a marked photo disappears by itself, undo must not add it again.
            if let x = m.items.first(where: { $0.kind == .photo && m.marks[$0.id] == nil })?.id {
                m.toggle(x); let had = m.decisions[x] != nil; try? FileManager.default.removeItem(atPath: x)
                m.scan(); try? await Task.sleep(for: .seconds(0.5)); while m.scanning { try? await Task.sleep(for: .seconds(0.2)) }
                m.undo(); print("DISAPPEARED:", had, m.byID[x] == nil, "no mark after undo:", m.marks[x] == nil, "identifier:", x)
            }
        }
        NSApp.terminate(nil)
    }

    /// Checks with real files and the real key command that a decision never applies to a different photo.
    private static func safety(_ m: AppModel, _ root: String, _ shot: (String, () -> NSWindow?) async -> Void) async {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root + "/.lysbord-test-folder") else { print("NOT A TEST FOLDER"); return }
        func wait() async { try? await Task.sleep(for: .seconds(0.6)); while m.scanning { try? await Task.sleep(for: .seconds(0.1)) }; try? await Task.sleep(for: .seconds(0.6)) }
        func pressCmdR() async {
            NSApp.activate(); NSApp.windows.first { $0.isVisible }?.makeKeyAndOrderFront(nil); try? await Task.sleep(for: .seconds(0.4))
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "r", charactersIgnoringModifiers: "r", isARepeat: false, keyCode: 15)!
            print("Cmd+R accepted:", NSApp.mainMenu?.performKeyEquivalent(with: e) ?? false); await wait()
        }
        func marks() -> String { m.marks.sorted { $0.key < $1.key }.map { URL(fileURLWithPath: $0.key).lastPathComponent + "=" + $0.value.rawValue }.joined(separator: " ") }
        print("INVENTORY", m.items.count, "analyzed", m.items.count { $0.state == .analyzed }, "searchable", m.searchable, "marks", marks(), "decisions", m.decisions.count)
        for (round, sameDate) in [false, true].enumerated() {
            let id = root + (sameDate ? "/IMG_4711.jpg" : "/IMG_4596.jpg"), new = root + (sameDate ? "/IMG_4550.jpg" : "/IMG_4636.jpg")
            m.show(id, in: [id]); await shot("a\(round)-1-before", { nil })
            if !m.isOut(id) { m.toggle(id) }
            print("ROUND", sameDate ? "same date" : "new date", "in tray:", m.isOut(id)); await shot("a\(round)-2-marked", { nil })
            let date = try! fm.attributesOfItem(atPath: id)[.modificationDate] as! Date
            try! Data(contentsOf: URL(fileURLWithPath: new)).write(to: URL(fileURLWithPath: id))
            try! fm.setAttributes([.modificationDate: sameDate ? date : Date()], ofItemAtPath: id)
            // Delete before the app knows the new file
            await m.deleteConfirmed([id]); print("  Delete before finding: file still there:", fm.fileExists(atPath: id), m.notice ?? "-"); await wait()
            await pressCmdR()
            print("  mark gone:", m.marks[id] == nil, "undo brings it back:", { m.undo(); return m.marks[id] != nil }()); await shot("a\(round)-3-replaced", { nil })
            m.loupeID = nil
        }
        let id = root + "/IMG_4640.jpg", n = m.items.count
        if !m.isOut(id) { m.toggle(id) }; m.section = .tray; await m.askDelete(); await shot("b-1-dialog", { NSApp.windows.first { $0.isSheet && $0.isVisible } })
        await m.deleteConfirmed([id]); await wait()
        print("DELETE", m.notice ?? "-", "gone from the folder:", !fm.fileExists(atPath: id), "items", n, "->", m.items.count); await shot("b-2-after", { nil })
    }
}

/// Behaves like iCloud Photos with "Optimize Storage": only small on this Mac, large after a while.
final class CloudFake: PhotoSource, @unchecked Sendable {
    let base: any PhotoSource; var loaded = 0, videos = 0, offline = false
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
    func video(_ id: String, network: Bool) async -> LoadedVideo {
        if !network { return LoadedVideo(item: nil, inCloud: true) }
        videos += 1; try? await Task.sleep(for: .seconds(2.5))
        return offline ? LoadedVideo(item: nil, inCloud: true) : await base.video(id, network: true)
    }
    /// Claims success but leaves half of the photos. It touches nothing.
    func moveToTrash(_ ids: [String]) async throws -> TrashResult { TrashResult(gone: Set(ids.prefix(ids.count / 2))) }
    func bursts(_ keys: Set<String>) -> [String: BurstState] { base.bursts(keys) }
    func replaced(among items: [Item]) -> [String] { base.replaced(among: items) }
    func favorites(among ids: [String]) -> Set<String> { base.favorites(among: ids) }
}
#endif
