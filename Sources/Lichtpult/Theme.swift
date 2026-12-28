import LichtpultKit
import SwiftUI

/// Vorbild ist das Leuchtpult im Fotolabor: kühle, helle Fläche und Kontaktbögen.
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
    static let grease = dyn(0xD93025, 0xFF6A5C)   // weg
    static let keep = dyn(0x1A8754, 0x4FCB8D)     // behalten
}

extension Font {
    static let display = Font.system(size: 30, weight: .semibold).width(.expanded)
    static let title = Font.system(size: 20, weight: .semibold).width(.expanded)
    static let row = Font.system(size: 13)
    static let rowStrong = Font.system(size: 13, weight: .semibold)
    static let note = Font.system(size: 11.5)
}

enum Fmt {
    static func bytes(_ b: Int64) -> String { b.formatted(.byteCount(style: .file, spellsOutZero: false)) }
    static func n(_ i: Int) -> String { i.formatted() }
    static func percent(_ i: Int) -> String { (Double(i) / 100).formatted(.percent.precision(.fractionLength(0))) }
    static func pictures(_ i: Int) -> String { L("\(i) photos") }
    static func videos(_ i: Int) -> String { L("\(i) videos") }
    static func objects(_ i: Int) -> String { L("\(i) items") }
    static func scenes(_ i: Int) -> String { L("\(i) scenes") }
    static func groups(_ i: Int) -> String { L("\(i) groups") }
    static func shots(_ i: Int) -> String { L("\(i) shots") }
    static func month(_ d: Date) -> String { d.formatted(.dateTime.month(.wide).year()) }
    static func day(_ d: Date?) -> String { d?.formatted(.dateTime.weekday(.abbreviated).day().month(.wide).year()) ?? L("No date") }
    static func time(_ d: Date?) -> String { d?.formatted(.dateTime.hour().minute()) ?? "" }
    /// Tag und Uhrzeit, bei mehreren Bildern vom ersten bis zum letzten.
    static func when(_ a: Date?, _ b: Date?) -> String {
        guard let a, let b else { return L("No date") }
        if !Calendar.current.isDate(a, inSameDayAs: b) { return L("\(day(a)) to \(day(b))") }
        return list(day(a), time(a) == time(b) ? time(a) : L("\(time(a)) to \(time(b))"))
    }
    static func left(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        return s < 60 ? L("Less than 1 min left") : m < 60 ? L("About \(m) min left") : L("About \(m / 60) h \(m % 60) min left")
    }
    static func duration(_ s: Double) -> String { Duration.seconds(s).formatted(.time(pattern: .minuteSecond)) }

    private static let language = Bundle.main.preferredLocalizations.first ?? "en"
    /// Angaben nebeneinander, mit dem Komma der jeweiligen Sprache.
    static func list(_ parts: String...) -> String { list(parts) }
    static func list(_ parts: [String]) -> String { parts.filter { !$0.isEmpty }.joined(separator: language.hasPrefix("zh") ? "，" : language == "ja" ? "、" : ", ") }
    /// Ganze Sätze hintereinander. Chinesisch und Japanisch setzen dazwischen kein Leerzeichen.
    static func text(_ parts: String...) -> String { parts.filter { !$0.isEmpty }.joined(separator: language.hasPrefix("zh") || language == "ja" ? "" : " ") }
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
            c.label.font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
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
