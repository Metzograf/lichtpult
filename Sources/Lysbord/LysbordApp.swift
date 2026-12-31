import LysbordKit
import SwiftUI

@main
struct LysbordApp: App {
    @State private var model: AppModel
    init() {
        Self.adoptOldName()   // before the model reads the settings
        _model = State(initialValue: AppModel())
    }
    var body: some Scene {
        Window("Lysbord", id: "main") {
            RootView().environment(model).frame(minWidth: 1000, minHeight: 660)
                #if TESTBED
                .task { await Snapshots.runIfAsked(model) }
                #endif
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .appSettings) { Button(L("Settings …")) { model.loupeID = nil; model.section = .settings }.keyboardShortcut(",").disabled(model.phase != .ready) }
            CommandGroup(after: .appInfo) { Button(L("Check for Updates …")) { model.loupeID = nil; model.section = .settings; Task { await model.updates.check() } }.disabled(model.phase != .ready) }
            CommandGroup(replacing: .undoRedo) { Button(L("Undo Mark")) { model.undo() }.keyboardShortcut("z").disabled(!model.canUndo) }
            CommandGroup(replacing: .newItem) {
                Button(L("Open Folder …")) { model.chooseFolder() }.keyboardShortcut("o")
                Button(L("Open Photos library")) { Task { await model.openPhotos() } }
                Button(L("Find New Photos")) { model.scan(tell: true) }.keyboardShortcut("r").disabled(model.scanning || model.source == nil)
            }
            CommandGroup(replacing: .help) { Button(L("Send Feedback …")) { model.feedback = .init() } }
            CommandMenu(L("Go")) {
                Button(L("Overview")) { model.section = .overview }.keyboardShortcut("1")
                Button(L("Scenes")) { model.section = .series }.keyboardShortcut("2")
                Button(L("Reminder photos")) { model.section = .purpose }.keyboardShortcut("4")
                Button(L("For you")) { model.section = .forYou }.keyboardShortcut("5")
                Button(L("Search")) { model.section = .search }.keyboardShortcut("f")
                Button(L("Tray")) { model.section = .tray }.keyboardShortcut("3")
            }
        }
    }
}

extension LysbordApp {
    /// Takes over data and settings from the time when the app was called Lichtpult.
    @MainActor private static func adoptOldName() {
        #if TESTBED
        guard ProcessInfo.processInfo.environment["LYSBORD_DATA"] != nil else { return }   // Tests never touch the real data
        #endif
        guard OldName.isWaiting(AppModel.support), let id = Bundle.main.bundleIdentifier else { return }
        let old = OldName.bundleID(for: id)
        // The old app must not write to a database that moves away.
        while NSRunningApplication.runningApplications(withBundleIdentifier: old).contains(where: { !$0.isTerminated }) {
            guard ask(L("Quit Lichtpult first"), L("Lichtpult is now called Lysbord. Your photos, marks and settings stay as they are.")) else { exit(0) }
        }
        while true {
            do { try OldName.adopt(into: AppModel.support, settings: UserDefaults.standard.persistentDomain(forName: old) ?? [:], defaults: .standard); return }
            catch { guard ask(L("Lysbord cannot take over the data of Lichtpult"), error.localizedDescription) else { exit(0) } }
        }
    }
    @MainActor private static func ask(_ title: String, _ text: String) -> Bool {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.regular); NSApp.activate()
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        a.addButton(withTitle: L("Try again")); a.addButton(withTitle: L("Quit"))
        return a.runModal() == .alertFirstButtonReturn
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        Group {
            if model.phase == .ready {
                HStack(spacing: 0) {
                    Sidebar().frame(width: 248)
                    Rectangle().fill(Ink.line).frame(width: 1).ignoresSafeArea()
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .overlay { if model.loupeID != nil { LoupeView() } }
                .overlay(alignment: .bottom) { Toast() }
            } else { Onboarding() }
        }
        .background(Ink.table.ignoresSafeArea())
        .foregroundStyle(Ink.text).tint(Ink.accent)
        .sheet(isPresented: $model.explaining) { HowItLearns() }
        .sheet(item: $model.feedback) { FeedbackSheet(draft: $0) }
        .task { await model.lookForCrash() }
        .task { model.updates.welcome(model); await model.updates.watch() }
        .sheet(isPresented: $model.confirming) { let held = model.heldBack, skip = Set(held)
            ConfirmDelete(ids: model.out.filter { !skip.contains($0) }, held: held.count, plan: model.burstPlan) }
    }
    @ViewBuilder private var content: some View {
        switch model.section {
        case .overview: Overview()
        case .finding(let f): FindingView(finding: f).id(f)
        case .series: GroupsView(kind: .series).id("s")
        case .duplicates: GroupsView(kind: .duplicates).id("d")
        case .search: SearchView()
        case .month(let d): MonthView(month: d).id(d)
        case .tray: TrayView()
        case .settings: SettingsView()
        case .purpose: PurposeView()
        case .alike: AlikeView()
        case .forYou: ForYouView()
        }
    }
}

struct Toast: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let n = model.notice {
            HStack(spacing: 14) {
                Text(n).font(.row)
                if model.canUndo, model.noticeUndoes { Button(L("Undo")) { model.undo() }.buttonStyle(.plain).font(.rowStrong).foregroundStyle(Ink.accent) }
            }
            .padding(.horizontal, 16).frame(height: 40)
            .background(Ink.pane, in: .rect(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.line) }
            .shadow(color: .black.opacity(0.14), radius: 16, y: 6).padding(.bottom, 20)
            .task(id: n) { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { model.notice = nil } }
        }
    }
}
