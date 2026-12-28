import SwiftUI

@main
struct LichtpultApp: App {
    @State private var model = AppModel()
    var body: some Scene {
        Window("Lichtpult", id: "main") {
            RootView().environment(model).frame(minWidth: 1000, minHeight: 660)
                #if PRUEFSTAND
                .task { await Snapshots.runIfAsked(model) }
                #endif
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .appSettings) { Button("Einstellungen …") { model.loupeID = nil; model.section = .settings }.keyboardShortcut(",").disabled(model.phase != .ready) }
            CommandGroup(replacing: .undoRedo) { Button("Markierung rückgängig") { model.undo() }.keyboardShortcut("z").disabled(!model.canUndo) }
            CommandGroup(replacing: .newItem) {
                Button("Ordner öffnen …") { model.chooseFolder() }.keyboardShortcut("o")
                Button("Fotos-Mediathek öffnen") { Task { await model.openPhotos() } }
                Button("Erneut scannen") { model.scan() }.keyboardShortcut("r").disabled(model.scanning || model.source == nil)
            }
            CommandMenu("Gehe zu") {
                Button("Übersicht") { model.section = .overview }.keyboardShortcut("1")
                Button("Strecken") { model.section = .series }.keyboardShortcut("2")
                Button("Zweckfotos") { model.section = .purpose }.keyboardShortcut("4")
                Button("Für dich") { model.section = .forYou }.keyboardShortcut("5")
                Button("Suche") { model.section = .search }.keyboardShortcut("f")
                Button("Ablage") { model.section = .tray }.keyboardShortcut("3")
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
            } else { Welcome() }
        }
        .background(Ink.table.ignoresSafeArea())
        .foregroundStyle(Ink.text).tint(Ink.accent)
        .sheet(isPresented: $model.explaining) { HowItLearns() }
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
                if model.canUndo, n.contains("Ablage") { Button("Rückgängig") { model.undo() }.buttonStyle(.plain).font(.rowStrong).foregroundStyle(Ink.accent) }
            }
            .padding(.horizontal, 16).frame(height: 40)
            .background(Ink.pane, in: .rect(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.line) }
            .shadow(color: .black.opacity(0.14), radius: 16, y: 6).padding(.bottom, 20)
            .task(id: n) { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { model.notice = nil } }
        }
    }
}

struct Welcome: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            if model.phase == .denied {
                Text("Lichtpult darf deine Fotos nicht lesen").font(.display)
                Text("Schalte in den Systemeinstellungen unter „Datenschutz & Sicherheit“, „Fotos“ für Lichtpult den vollen Zugriff ein. Danach öffnest du die Mediathek hier noch einmal.")
                    .font(.system(size: 15)).foregroundStyle(Ink.muted).lineSpacing(4).padding(.top, 12)
                HStack {
                    Button("Systemeinstellungen öffnen") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!) }.buttonStyle(PultButton(role: .primary))
                    Button("Mediathek öffnen") { Task { await model.openPhotos() } }.buttonStyle(PultButton())
                }.padding(.top, 28)
            } else {
                Text("Leg deine Fotos aufs Lichtpult").font(.display)
                Text("Lichtpult sieht jedes Bild einmal an, findet verwackelte und schwarze Aufnahmen und legt ähnliche Bilder nebeneinander. Du entscheidest, was wegkommt.")
                    .font(.system(size: 15)).foregroundStyle(Ink.muted).lineSpacing(4).padding(.top, 12)
                HStack {
                    Button("Fotos-Mediathek öffnen") { Task { await model.openPhotos() } }.buttonStyle(PultButton(role: .primary)).keyboardShortcut(.defaultAction)
                    Button("Ordner wählen …") { model.chooseFolder() }.buttonStyle(PultButton())
                }.padding(.top, 28)
                VStack(alignment: .leading, spacing: 10) {
                    Label("Die Auswertung läuft auf diesem Mac. Kein Bild wird hochgeladen.", systemImage: "lock")
                    Label("Der Scan liest nur. Gelöscht wird erst, wenn du es bestätigst.", systemImage: "eye")
                    Toggle("Fehlende Vorschauen aus iCloud laden", isOn: $model.network).toggleStyle(.checkbox).padding(.top, 6)
                }.font(.row).foregroundStyle(Ink.muted).padding(.top, 36)
            }
        }
        .frame(width: 560, alignment: .leading).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
