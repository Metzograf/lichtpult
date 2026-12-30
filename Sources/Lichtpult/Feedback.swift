import LichtpultKit
import SwiftUI

/// What the sheet is about: a free message, or a crash with its report.
struct FeedbackDraft: Identifiable { let id = UUID(); var crash: CrashReport? }

/// Prepares an email. The user sees all of it and sends it in their own mail app.
struct FeedbackSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let draft: FeedbackDraft
    @State private var text = ""
    @State private var details = true
    @State private var opened: Bool?
    @State private var copied = false
    @FocusState private var writing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(draft.crash == nil ? L("Send feedback") : L("Send crash report")).font(.title).padding(.bottom, 18)
            TextEditor(text: $text).font(.system(size: 14)).lineSpacing(3).scrollContentBackground(.hidden).focused($writing)
                .padding(.horizontal, 7).padding(.vertical, 10).frame(height: 130)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty { Text(prompt).font(.system(size: 14)).foregroundStyle(Ink.muted).padding(.horizontal, 12).padding(.vertical, 10).allowsHitTesting(false).accessibilityHidden(true) }
                }
                .background(Ink.pane, in: .rect(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(writing ? Ink.accent : Ink.line) }
                .accessibilityLabel(prompt)
            HStack(spacing: 4) {
                if draft.crash == nil { Toggle(L("Add technical details"), isOn: $details).toggleStyle(.checkbox).font(.row) } else { Text(L("Crash report")).font(.rowStrong) }
                InfoDot(L("This is everything that Lichtpult adds. Photos, file names and folders are not in it."))
            }.padding(.top, 14)
            if draft.crash != nil || details {
                ScrollView { Text(verbatim: facts).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.muted).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10) }
                    .frame(height: draft.crash == nil ? 66 : 150)
                    .background(Ink.sunken, in: .rect(cornerRadius: 8)).padding(.top, 6)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) { Text(L("To")); Text(verbatim: Mail.address).textSelection(.enabled) }.font(.rowStrong)
                Text(status).font(.note).foregroundStyle(opened == false ? Ink.grease : Ink.muted).fixedSize(horizontal: false, vertical: true)
            }.padding(.top, 18)
            HStack(spacing: 8) {
                Spacer()
                Button(copied ? L("Copied") : L("Copy text")) { copy() }.buttonStyle(PultButton())
                if opened == true { Button(L("Done")) { dismiss() }.buttonStyle(PultButton(role: .primary)).keyboardShortcut(.cancelAction) }
                else {
                    Button(L("Cancel")) { dismiss() }.buttonStyle(PultButton()).keyboardShortcut(.cancelAction)
                    Button(L("Open email")) { open() }.buttonStyle(PultButton(role: .primary)).keyboardShortcut(.return, modifiers: .command).disabled(empty)   // Return alone makes a new line.
                }
            }.padding(.top, 20)
        }
        .padding(28).frame(width: 580).background(Ink.table).foregroundStyle(Ink.text).tint(Ink.accent)
        .onAppear { writing = true }
        .onChange(of: text) { copied = false }.onChange(of: details) { copied = false }
    }

    private var prompt: String { draft.crash == nil ? L("What do you like? What is missing?") : L("What did you do just before? (optional)") }
    private var written: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var empty: Bool { draft.crash == nil && written.isEmpty }
    private var status: String {
        switch opened {
        case nil: L("You send the email yourself.")
        case true?: L("The email is in your mail app. If not, copy the text.")
        case false?: L("No mail app found. Copy the text instead.")
        }
    }
    private var facts: String { draft.crash?.text ?? model.technicalDetails }
    private var mail: Mail {
        Mail(subject: draft.crash.map { "Lichtpult \($0.version): crash" } ?? "Lichtpult \(AppModel.version): feedback",
             body: [written, draft.crash != nil || details ? facts : ""].filter { !$0.isEmpty }.joined(separator: "\n\n---\n") + "\n")
    }
    private func open() {
        guard let u = mail.url else { opened = false; return }
        #if TESTBED
        print("MAIL", u.absoluteString); opened = true   // Tests never open the mail app.
        #else
        opened = NSWorkspace.shared.open(u)
        #endif
    }
    private func copy() {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(mail.body, forType: .string); copied = true
    }
}

/// After a crash, asks one time and quietly. Nothing happens without a click.
struct CrashNote: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let c = model.crash {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("Lichtpult quit unexpectedly")).fixedSize(horizontal: false, vertical: true)
                    Button(L("View report")) { model.feedback = .init(crash: c); model.crash = nil }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                }
                Spacer(minLength: 0)
                Button { model.crash = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.muted).frame(width: 20, height: 20).contentShape(.rect) }
                    .buttonStyle(.plain).help(L("Close")).accessibilityLabel(L("Close"))
            }
            .font(.note).padding(.leading, 20).padding(.trailing, 14).padding(.vertical, 11)
            .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
        }
    }
}

extension AppModel {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    var technicalDetails: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return """
        Lichtpult \(Self.version) (\(build)), macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion), \(ThisMac.model)
        Language \(Bundle.main.preferredLocalizations.first ?? "?"), model \(activeModel.id)
        """
    }

    /// Looks for a new report of this app from macOS. Each crash comes up only one time, and older ones never.
    func lookForCrash() async {
        let key = "crashSeen", d = UserDefaults.standard
        guard let seen = d.object(forKey: key) as? Date, let id = Bundle.main.bundleIdentifier else { d.set(Date(), forKey: key); return }
        for wait in [0.0, 20] {   // After a quick restart, macOS can still be busy with the report.
            try? await Task.sleep(for: .seconds(wait))
            if let c = await Task.detached(operation: { CrashReport.latest(bundleID: id, after: seen) }).value { d.set(c.date, forKey: key); crash = c; return }
        }
    }
}
