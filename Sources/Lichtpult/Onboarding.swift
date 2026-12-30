import LichtpultKit
import SwiftUI

/// The first start in three steps: allow access to Photos, choose an image model, start.
/// If the app is already set up, only the first step appears, and only while no source is open.
struct Onboarding: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var step = 0
    @State private var folder: URL?
    @State private var choice: EmbeddingModel? = .base
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SampleStrip(step: model.phase == .denied ? 0 : step).padding(.bottom, 48)
            VStack(alignment: .leading, spacing: 0) {
                if model.phase == .denied { denied } else { switch step { case 0: access; case 1: models; default: ready } }
            }
            .frame(height: 300, alignment: .top)
            .id(model.phase == .denied ? -1 : step).transition(.opacity)
        }
        .frame(width: 560, alignment: .leading).frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Back from System Settings: continues by itself as soon as access is allowed.
            if model.phase == .denied, model.photosAllowed { next() }
        }
        #if TESTBED
        .onChange(of: Snapshots.tick.n) { if let s = Snapshots.onboarding { step = s } }
        #endif
    }

    // MARK: Steps

    @ViewBuilder private var access: some View {
        head(L("Put your photos on the light table"), L("It finds what can go. You decide."))
        Label(L("Everything stays on this Mac"), systemImage: "lock").font(.row).foregroundStyle(Ink.muted).padding(.top, 24)
        actions(L("Allow access to Photos")) { Task { if await model.askForPhotos() { folder = nil; next() } } } second: {
            Button(L("Choose folder …")) { if let u = model.pickFolder() { folder = u; next() } }.buttonStyle(PultButton())
        }
    }

    @ViewBuilder private var denied: some View {
        head(L("Lichtpult cannot read your photos"), L("In System Settings, allow full access under “Photos”."))
        actions(L("Open System Settings")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!) } second: {
            Button(L("Choose folder …")) { if let u = model.pickFolder() { folder = u; next() } }.buttonStyle(PultButton())
        }
    }

    @ViewBuilder private var models: some View {
        head(L("Choose an image model"), L("For search, reminder photos and suggestions that learn from you."))
        VStack(spacing: 0) {
            ForEach(EmbeddingModel.all) { m in
                option(m, m.title, m.summary, model.installed[m.id] == nil ? Fmt.bytes(m.bytes) : L("Installed"), recommended: m == .base)
                Rectangle().fill(Ink.line).frame(height: 1)
            }
            option(nil, L("No model"), L("You can add one later in Settings."), "")
        }.padding(.top, 14)
        actions(L("Continue")) { go(2) }
    }

    @ViewBuilder private var ready: some View {
        @Bindable var model = model
        head(L("Ready to start"), L("Only what you confirm is deleted"))
        VStack(alignment: .leading, spacing: 12) {
            if let choice, model.installed[choice.id] == nil {
                Label(L("\(choice.title) loads in the background (\(Fmt.bytes(choice.bytes)))"), systemImage: "arrow.down.circle").foregroundStyle(Ink.muted)
            }
            if folder == nil {
                HStack(spacing: 4) {
                    Toggle(L("Load missing previews from iCloud"), isOn: $model.network).toggleStyle(.checkbox)
                    InfoDot(L("If this is off, the scan uses only previews that are already on this Mac."))
                }
            }
        }.font(.row).padding(.top, 24)
        actions(L("Start scan")) { model.begin(folder: folder, with: choice) }
    }

    // MARK: Building blocks

    private func head(_ t: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t).font(.display).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(s).font(.system(size: 15)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func actions<S: View>(_ t: String, _ run: @escaping () -> Void, @ViewBuilder second: () -> S = { EmptyView() }) -> some View {
        HStack(spacing: 8) {
            Button(t, action: run).buttonStyle(PultButton(role: .primary)).keyboardShortcut(.defaultAction)
            second()
            if step > 0, model.phase != .denied { Button(L("Back")) { go(step - 1) }.buttonStyle(PultButton()).keyboardShortcut(.cancelAction) }
        }.padding(.top, 28)
    }
    private func option(_ m: EmbeddingModel?, _ title: String, _ note: String, _ size: String, recommended: Bool = false) -> some View {
        Button { choice = m } label: {
            HStack(spacing: 12) {
                Image(systemName: choice == m ? "largecircle.fill.circle" : "circle").font(.system(size: 14)).foregroundStyle(choice == m ? Ink.accent : Ink.muted)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) { Text(title).font(.rowStrong); if recommended { Text(L("Recommended")).font(.note).foregroundStyle(Ink.accent) } }
                    Text(note).font(.note).foregroundStyle(Ink.muted)
                }
                Spacer()
                Text(size).font(.note).foregroundStyle(Ink.muted).monospacedDigit()
            }.frame(height: 50).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(choice == m ? .isSelected : [])
    }

    /// After access is allowed. The second time there is nothing left to decide.
    private func next() {
        model.refreshModelFacts()
        if model.wasSetUp { model.begin(folder: folder, with: model.activeModel, download: false) } else { model.phase = .welcome; go(1) }
    }
    private func go(_ s: Int) { withAnimation(calm ? nil : .easeInOut(duration: 0.25)) { step = s } }
}

/// Five drawn photos on the light table. They show without words what the step means:
/// sort out, find, put away.
private struct SampleStrip: View {
    let step: Int
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var drawn = 0
    private static let rejects = [1, 2, 3]   // almost a duplicate, blurred, black
    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<5, id: \.self) { i in
                let out = Self.rejects.contains(i), found = step == 1 && i == 4
                SamplePhoto(kind: i).frame(width: 104, height: 78).clipShape(.rect(cornerRadius: 3))
                    .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Ink.text.opacity(0.12)) }
                    .overlay { if out { GreaseCross(progress: step != 1 && drawn > i - 1 ? 1 : 0).stroke(Ink.grease, style: .init(lineWidth: 4, lineCap: .round)).padding(16) } }
                    .overlay { if found { RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.accent, lineWidth: 3).padding(-6) } }
                    .overlay(alignment: .bottomTrailing) { if found { Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .bold)).foregroundStyle(Ink.pane).frame(width: 26, height: 26).background(Ink.accent, in: .circle).offset(x: 12, y: 12) } }
                    .opacity(step == 1 && !found ? 0.35 : step == 2 && out ? 0.4 : 1)
                    .offset(y: step == 2 && out ? 14 : 0)
            }
        }
        .animation(calm ? nil : .snappy(duration: 0.4), value: step).accessibilityHidden(true)
        .task {
            if calm { drawn = 3; return }
            try? await Task.sleep(for: .seconds(0.7))
            for n in 1...3 { withAnimation(.easeOut(duration: 0.28)) { drawn = n }; try? await Task.sleep(for: .seconds(0.32)) }
        }
    }
}

/// Two strokes of the grease pencil, one after the other.
private struct GreaseCross: Shape {
    var progress: Double
    var animatableData: Double { get { progress } set { progress = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path(); guard progress > 0 else { return p }
        func line(_ a: CGPoint, _ b: CGPoint, _ t: Double) { guard t > 0 else { return }; p.move(to: a); p.addLine(to: .init(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) }
        line(.init(x: r.minX + 8, y: r.minY), .init(x: r.maxX - 6, y: r.maxY), min(1, progress * 2))
        line(.init(x: r.maxX - 9, y: r.minY + 1), .init(x: r.minX + 6, y: r.maxY - 1), progress * 2 - 1)
        return p
    }
}

private struct SamplePhoto: View {
    let kind: Int
    var body: some View {
        if kind == 3 { Color.black } else if kind == 4 { sea } else { hills(shift: kind == 1 ? 7 : 0, blur: kind == 2 ? 5 : 0) }
    }
    private func hills(shift: CGFloat, blur: CGFloat) -> some View {
        Canvas { c, s in
            if blur > 0 { c.addFilter(.blur(radius: blur)) }
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(.init(colors: [Color(red: 0.60, green: 0.75, blue: 0.95), Color(red: 0.90, green: 0.94, blue: 0.98)]), startPoint: .zero, endPoint: .init(x: 0, y: s.height)))
            c.fill(Path(ellipseIn: CGRect(x: 72 - shift, y: 12, width: 14, height: 14)), with: .color(.white))
            func ridge(_ pts: [(CGFloat, CGFloat)], _ color: Color) {
                var p = Path(); p.move(to: .init(x: -20, y: s.height)); for q in pts { p.addLine(to: .init(x: q.0 - shift, y: q.1)) }; p.addLine(to: .init(x: s.width + 20, y: s.height)); p.closeSubpath(); c.fill(p, with: .color(color))
            }
            ridge([(-12, 58), (18, 30), (34, 46), (58, 22), (90, 52), (130, 40)], Color(red: 0.42, green: 0.53, blue: 0.70))
            ridge([(-12, 66), (30, 50), (62, 64), (100, 48), (130, 60)], Color(red: 0.20, green: 0.33, blue: 0.42))
        }
    }
    private var sea: some View {
        Canvas { c, s in
            c.fill(Path(CGRect(x: 0, y: 0, width: s.width, height: 50)), with: .linearGradient(.init(colors: [Color(red: 0.98, green: 0.72, blue: 0.52), Color(red: 1, green: 0.88, blue: 0.70)]), startPoint: .zero, endPoint: .init(x: 0, y: 50)))
            c.fill(Path(ellipseIn: CGRect(x: 38, y: 34, width: 28, height: 28)), with: .color(Color(red: 1, green: 0.96, blue: 0.85)))
            c.fill(Path(CGRect(x: 0, y: 50, width: s.width, height: s.height - 50)), with: .color(Color(red: 0.24, green: 0.42, blue: 0.56)))
            for (y, w) in [(55.0, 26.0), (61, 18), (67, 11)] { c.fill(Path(roundedRect: CGRect(x: 52 - w / 2, y: y, width: w, height: 2), cornerRadius: 1), with: .color(Color(red: 1, green: 0.88, blue: 0.70))) }
        }
    }
}
