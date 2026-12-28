import SwiftUI

/// Vorbild ist das Leuchtpult im Fotolabor: kühle, helle Fläche, Kontaktbögen, Fettstift.
enum Ink {
    private static func dyn(_ l: UInt32, _ d: UInt32) -> Color {
        func c(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(d) : c(l) })
    }
    static let table = dyn(0xF5F8FB, 0x10151C)    // Leuchtfläche
    static let pane = dyn(0xFFFFFF, 0x19202A)
    static let sunken = dyn(0xE9EEF4, 0x0B0F15)
    static let text = dyn(0x15202F, 0xEDF2F7)
    static let muted = dyn(0x566477, 0x98A6B7)
    static let line = dyn(0xDBE2EA, 0x2A3441)
    static let accent = dyn(0x2F55D4, 0x8AA4FF)
    static let grease = dyn(0xD93025, 0xFF6A5C)   // roter Fettstift: weg
    static let ochre = dyn(0xE0A100, 0xFFCB3D)    // gelber Fettstift: behalten
}

extension Font {
    static let display = Font.system(size: 30, weight: .semibold).width(.expanded)
    static let title = Font.system(size: 20, weight: .semibold).width(.expanded)
    static let row = Font.system(size: 13)
    static let rowStrong = Font.system(size: 13, weight: .semibold)
    static let note = Font.system(size: 11.5)
}

enum Fmt {
    static func bytes(_ b: Int64) -> String { b.formatted(.byteCount(style: .file)) }
    static func n(_ i: Int) -> String { i.formatted() }
    static func pictures(_ i: Int) -> String { i == 1 ? "1 Bild" : "\(n(i)) Bilder" }
    static let de = Locale(identifier: "de_DE")
    static func day(_ d: Date?) -> String { d?.formatted(.dateTime.weekday(.abbreviated).day().month(.wide).year().locale(de)) ?? "Ohne Datum" }
    static func time(_ d: Date?) -> String { d?.formatted(.dateTime.hour().minute().locale(de)) ?? "" }
    static func span(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        return s < 60 ? "weniger als 1 Minute" : m < 60 ? "etwa \(m) Min." : "etwa " + "\(m / 60) Std. \(m % 60) Min."
    }
    static func duration(_ s: Double) -> String { Duration.seconds(s).formatted(.time(pattern: .minuteSecond)) }
}

// MARK: Fettstift

private struct Wobble {
    var s: UInt64
    init(_ id: String) { s = id.utf8.reduce(1469598103934665603) { ($0 ^ UInt64($1)) &* 1099511628211 } }
    mutating func next(_ r: CGFloat) -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return (CGFloat(s >> 40) / CGFloat(1 << 24) - 0.5) * 2 * r }
}

/// Handgezogenes Kreuz. Die Form hängt am Bild, damit jedes Kreuz anders, aber immer gleich aussieht.
struct GreaseCross: Shape {
    var seed: String
    func path(in r: CGRect) -> Path {
        var w = Wobble(seed); var p = Path()
        let i = r.insetBy(dx: r.width * 0.14, dy: r.height * 0.14), j = min(r.width, r.height) * 0.05
        for (a, b) in [(CGPoint(x: i.minX, y: i.minY), CGPoint(x: i.maxX, y: i.maxY)), (CGPoint(x: i.maxX, y: i.minY), CGPoint(x: i.minX, y: i.maxY))] {
            p.move(to: CGPoint(x: a.x + w.next(j), y: a.y + w.next(j)))
            p.addQuadCurve(to: CGPoint(x: b.x + w.next(j), y: b.y + w.next(j)), control: CGPoint(x: r.midX + w.next(j * 2), y: r.midY + w.next(j * 2)))
        }
        return p
    }
}

/// Der Kringel um das Bild, das bleibt.
struct GreaseRing: Shape {
    var seed: String
    func path(in r: CGRect) -> Path {
        var w = Wobble(seed); var p = Path()
        let j = min(r.width, r.height) * 0.018, steps = 26
        var pts: [CGPoint] = []
        for k in 0...(steps + 2) {
            let a = Double(k) / Double(steps) * 2 * .pi - 2.2, e = 0.5   // Superellipse, folgt dem Rahmen
            let c = cos(a), s = sin(a), drift = CGFloat(k) * 0.12
            pts.append(CGPoint(x: r.midX + (r.width / 2 - drift) * CGFloat(copysign(pow(abs(c), e), c)) + w.next(j),
                               y: r.midY + (r.height / 2 - drift) * CGFloat(copysign(pow(abs(s), e), s)) + w.next(j)))
        }
        p.move(to: pts[0])
        for k in 1..<pts.count - 1 { p.addQuadCurve(to: CGPoint(x: (pts[k].x + pts[k + 1].x) / 2, y: (pts[k].y + pts[k + 1].y) / 2), control: pts[k]) }
        return p
    }
}

struct Drawn<S: Shape>: View {
    var shape: S; var on: Bool; var color: Color; var width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        shape.trim(from: 0, to: on ? 1 : 0)
            .stroke(color, style: .init(lineWidth: width, lineCap: .round, lineJoin: .round))
            .opacity(on ? 0.94 : 0)
            .animation(calm ? nil : on ? .easeOut(duration: 0.24) : .easeIn(duration: 0.1), value: on)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: Knöpfe

struct PultButton: ButtonStyle {
    enum Role { case primary, plain, danger }
    var role: Role = .plain
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, role: role, enabled: enabled) }
    private struct Face: View {
        let c: ButtonStyleConfiguration; let role: Role; let enabled: Bool
        @State private var hover = false
        var body: some View {
            c.label.font(.system(size: 13, weight: .medium)).lineLimit(1)
                .foregroundStyle(role == .plain ? Ink.text : (role == .primary ? Ink.pane : Ink.pane))
                .padding(.horizontal, 12).frame(height: 30)
                .background(fill, in: .rect(cornerRadius: 7))
                .overlay { if role == .plain { RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.line) } }
                .brightness(c.isPressed ? -0.08 : hover && role != .plain ? 0.05 : 0)
                .opacity(enabled ? 1 : 0.45).onHover { hover = $0 }.contentShape(.rect)
        }
        var fill: Color { switch role { case .primary: Ink.accent; case .danger: Ink.grease; case .plain: hover ? Ink.sunken : Ink.pane } }
    }
}
