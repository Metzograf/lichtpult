import LichtpultKit
import SwiftUI

@main
struct LichtpultApp: App {
    @State private var model = AppModel()
    var body: some Scene {
        Window("Lichtpult", id: "main") {
            RootView().environment(model).frame(minWidth: 1000, minHeight: 660)
                #if TESTBED
                .task { await Snapshots.runIfAsked(model) }
                #endif
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .appSettings) { Button(L("Settings …")) { model.loupeID = nil; model.section = .settings }.keyboardShortcut(",").disabled(model.phase != .ready) }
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
