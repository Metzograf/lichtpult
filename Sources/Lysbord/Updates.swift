import LysbordKit
import SwiftUI

/// Looks for a new version at each start and once a day, and installs it when the user asks for it.
@MainActor @Observable
final class Updates {
    enum Step: Equatable { case idle, checking, loading(Double), restarting, failed(String) }
    private(set) var step = Step.idle
    /// Versions newer than this one, the newest first
    private(set) var newer: [Release] = []
    private(set) var checked = UserDefaults.standard.object(forKey: "updateChecked") as? Date
    var automatic = UserDefaults.standard.object(forKey: "updateAutomatic") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "updateAutomatic"); if automatic, !oldValue { Task { await check(quiet: true) } } }
    }
    var history = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var task: Task<Void, Never>?

    static let current = Version(AppModel.version) ?? Version("0.0")!
    /// The changelog inside the app, with the newer versions on top
    var changes: [Changes] {
        let own = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map(Changes.all) ?? []
        return newer.map(\.changes) + own.filter { c in !newer.contains { $0.version == c.version } }
    }
    var working: Bool { switch step { case .idle, .failed: false; default: true } }
    let canInstall = Update.canReplace(Bundle.main.bundleURL)

    /// Runs as long as the window is open.
    func watch() async {
        #if TESTBED
        guard ProcessInfo.processInfo.environment["LYSBORD_FEED"] != nil else { return }   // Tests stay offline.
        #endif
        while !Task.isCancelled {
            if automatic, !started || Date().timeIntervalSince(checked ?? .distantPast) > 86_400 { started = true; await check(quiet: true) }
            try? await Task.sleep(for: .seconds(3600))
        }
    }

    /// A quiet check says nothing if it fails. The next one comes in an hour at the latest.
    func check(quiet: Bool = false) async {
        guard !working else { return }
        let before = step
        step = .checking
        do {
            newer = try await Update.newer(than: Self.current)
            checked = Date(); UserDefaults.standard.set(checked, forKey: "updateChecked"); step = .idle
        } catch { step = quiet ? before : .failed(error.localizedDescription) }
    }

    func install(_ model: AppModel) {
        guard let r = newer.first, !working else { return }
        step = .loading(0)
        task = Task {
            defer { task = nil }
            do {
                let app = Bundle.main.bundleURL
                try await Update.install(r, over: app) { [weak self] p in Task { @MainActor in if case .loading = self?.step { self?.step = p < 1 ? .loading(p) : .restarting } } }
                step = .restarting
                while model.deleting || model.confirming || model.installing != nil { try? await Task.sleep(for: .seconds(0.5)) }   // never in the middle of a deletion
                model.pause()
                try Update.openAfterQuit(app)
                NSApp.terminate(nil)
            } catch { step = Task.isCancelled ? .idle : .failed(error.localizedDescription) }
        }
    }
    func cancel() { task?.cancel() }

    /// After an update, says so one time.
    func welcome(_ model: AppModel) {
        let d = UserDefaults.standard, last = d.string(forKey: "lastVersion").flatMap { Version($0) }
        d.set(Self.current.description, forKey: "lastVersion")
        if let last, last < Self.current { model.notice = L("Lysbord is now version \(Self.current.description)") }
    }

    #if TESTBED
    func show(_ s: Step) { step = s }
    #endif
}

struct UpdateSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var updates = model.updates
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(status).font(updates.newer.isEmpty ? .row : .rowStrong).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            switch updates.step {
            case .loading: Button(L("Cancel")) { updates.cancel() }.buttonStyle(PultButton())
            case .restarting: EmptyView()
            default:
                Button(L("Changelog")) { updates.history = true }.buttonStyle(PultButton())
                if updates.newer.isEmpty { Button(L("Check now")) { Task { await updates.check() } }.buttonStyle(PultButton()).disabled(updates.working) }
                else if updates.canInstall { Button(L("Update and restart")) { updates.install(model) }.buttonStyle(PultButton(role: .primary)).disabled(updates.working) }
                else { Button(L("Open download page")) { NSWorkspace.shared.open(Update.page) }.buttonStyle(PultButton(role: .primary)) }
            }
        }.frame(minHeight: 30)
        if case .loading(let p) = updates.step { ProgressView(value: p) }
        if case .failed(let e) = updates.step { Text(e).font(.row).foregroundStyle(Ink.grease).fixedSize(horizontal: false, vertical: true) }
        if let new = updates.newer.first, !new.changes.points.isEmpty { Points(new.changes.points) }
        Toggle(L("Check automatically"), isOn: $updates.automatic).toggleStyle(.checkbox).font(.row)
            .sheet(isPresented: $updates.history) { ChangelogSheet() }
    }
    private var status: String {
        let u = model.updates
        switch u.step {
        case .checking: return L("Checking …")
        case .loading(let p): return L("\(Fmt.percent(Int(p * 100))) loaded")
        case .restarting: return L("Installing, Lysbord restarts")
        default: break
        }
        if let v = u.newer.first?.version { return L("Version \(v.description) is available") }
        guard let d = u.checked else { return L("Not checked yet") }
        return L("Up to date, checked \(d.formatted(.relative(presentation: .named)))")
    }
}

/// Changes as a plain list
private struct Points: View {
    let points: [String]
    init(_ p: [String]) { points = p }
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Circle().fill(Ink.muted).frame(width: 4, height: 4).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }.accessibilityHidden(true)
                    Text((try? AttributedString(markdown: p, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(p))
                        .font(.row).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.frame(maxWidth: 520, alignment: .leading).textSelection(.enabled)
    }
}

struct ChangelogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("Changelog")).font(.title)
                Spacer()
                Button(L("Done")) { dismiss() }.buttonStyle(PultButton()).keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 28).padding(.vertical, 20)
            Rectangle().fill(Ink.line).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(model.updates.changes.filter { !$0.points.isEmpty }) { c in
                        VStack(alignment: .leading, spacing: 11) {
                            HStack(spacing: 8) {
                                Text(verbatim: c.version.description).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                                if c.version == Updates.current { Text(L("Installed")).font(.note).foregroundStyle(Ink.muted) }
                                else if c.version > Updates.current { Text(L("New")).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.accent) }
                            }
                            Points(c.points)
                        }
                    }
                }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 600, height: 560).background(Ink.table).foregroundStyle(Ink.text).tint(Ink.accent)
    }
}
