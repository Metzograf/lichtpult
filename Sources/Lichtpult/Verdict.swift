import LichtpultKit
import SwiftUI

/// Was mit einem Bild passieren soll. Überall gleich gezeichnet: Weg tritt zurück, Behalten bekommt einen grünen Rahmen.
enum Verdict: Equatable {
    case open, keep, suggested, out
    var spoken: String { switch self { case .open: "noch offen"; case .keep: "bleibt"; case .suggested: "bleibt, Vorschlag"; case .out: "kommt weg" } }
    var color: Color { self == .out ? Ink.grease : Ink.keep }
}

/// Ein Bild auf dem Kontaktbogen. Klick öffnet es groß, entschieden wird nur über die beiden Knöpfe oder X und K.
struct Frame: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    let id: String; let list: [String]
    var focused = false; var caption: String?
    /// In einer Strecke gibt die Gruppe vor, was bleibt.
    var verdict: Verdict?
    /// In der Ablage sind alle Bilder „weg“. Dort zählt gute Sicht, und statt „Weg“ gibt es „Zurücklegen“.
    var inTray = false
    var onKeep: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    @State private var hover = false

    var body: some View {
        let v = verdict ?? model.verdict(id), item = model.byID[id], look = inTray ? .open : v
        #if PRUEFSTAND
        let near = hover || (Snapshots.tick.n >= 0 && Snapshots.hover == id)
        #else
        let near = hover
        #endif
        Button { model.show(id, in: list) } label: { picture(look, near, item?.favorite == true).contentShape(.rect) }.buttonStyle(.plain)
        .overlay { if focused { RoundedRectangle(cornerRadius: 11).strokeBorder(Ink.accent, lineWidth: 2.5).padding(-4) } }
        // Die Knöpfe liegen über der Klickfläche des Bildes. Ein Klick auf sie erreicht das Bild nie.
        .overlay(alignment: .bottomTrailing) {
            VerdictPill(verdict: look, open: near, inTray: inTray, keep: { decideKeep() }, out: { model.toggle(id) }).padding(look == .open ? 7 : 11)
        }
        .onHover { hover = $0; onHover?($0) }
        #if PRUEFSTAND
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Snapshots.spots[id] = $0 }
        #endif
        .animation(calm ? nil : .snappy(duration: 0.22), value: look).animation(calm ? nil : .easeOut(duration: 0.14), value: near)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name(item))
        .accessibilityValue(v.spoken)
        .accessibilityAction(named: "Groß ansehen") { model.show(id, in: list) }
        .accessibilityAction(named: "Behalten") { decideKeep() }
        .accessibilityAction(named: v == .out ? "Zurücklegen" : "Weg") { model.toggle(id) }
    }

    private func decideKeep() { if let onKeep { onKeep() } else { model.keep(id) } }
    private func name(_ i: Item?) -> String { (i?.kind == .video ? "Video vom " : "Bild vom ") + Fmt.day(i?.created) }

    private func picture(_ look: Verdict, _ near: Bool, _ favorite: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(Ink.grease.opacity(look == .out ? 0.10 : 0))
            Thumb(id: id)
                .saturation(look == .out && !near ? 0 : 1).opacity(look == .out && !near ? 0.42 : 1)
                .overlay(alignment: .bottomLeading) {
                    if let c = caption { Text(c).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3).background(.black.opacity(0.62), in: .rect(cornerRadius: 5)).padding(7) }
                }
                .overlay(alignment: .topLeading) { if favorite { Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(.white).shadow(radius: 2).padding(8).help("Favorit") } }
                .clipShape(.rect(cornerRadius: look == .open ? 6 : 5))
                .padding(look == .open ? 0 : look == .out ? 9 : 5)
            RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.keep, style: .init(lineWidth: 2.5, dash: look == .suggested ? [5, 4] : []))
                .opacity(look == .keep || look == .suggested ? 1 : 0)
        }
    }
}

/// In Ruhe nur das Zeichen der Entscheidung, unter der Maus beide Möglichkeiten.
private struct VerdictPill: View {
    let verdict: Verdict; let open: Bool; let inTray: Bool; let keep: () -> Void; let out: () -> Void
    var body: some View {
        HStack(spacing: 2) {
            if open || verdict == .keep || verdict == .suggested {
                dot("checkmark", on: verdict == .keep, hint: verdict == .suggested, Ink.keep, verdict == .keep ? "Bleibt. Klick hebt das auf (K)" : verdict == .suggested ? "Vorschlag. Klick legt fest, dass es bleibt (K)" : "Behalten (K)", keep)
            }
            if open || verdict == .out {
                if inTray { dot("arrow.uturn.backward", on: false, Ink.accent, "Zurücklegen (X)", out) }
                else { dot("xmark", on: verdict == .out, Ink.grease, verdict == .out ? "Kommt weg. Klick holt es zurück (X)" : "Weg, in die Ablage (X)", out) }
            }
        }
        .padding(open ? 3 : 0)
        .background { if open { Capsule().fill(Ink.pane).overlay { Capsule().strokeBorder(Ink.line) }.shadow(color: .black.opacity(0.28), radius: 7, y: 2) } }
    }
    private func dot(_ icon: String, on: Bool, hint: Bool = false, _ c: Color, _ help: String, _ act: @escaping () -> Void) -> some View {
        Dot(icon: icon, on: on, hint: hint, color: c, act: act).help(help).accessibilityLabel(help)
    }
    private struct Dot: View {
        let icon: String; let on: Bool; let hint: Bool; let color: Color; let act: () -> Void
        @State private var hover = false
        var body: some View {
            Button(action: act) {
                Image(systemName: icon).font(.system(size: 12, weight: .bold)).foregroundStyle(on || hover ? Ink.pane : color)
                    .frame(width: 28, height: 28)
                    .background(on || hover ? color : hint ? Ink.pane : .clear, in: .circle).contentShape(.circle)
            }.buttonStyle(.plain).onHover { hover = $0 }
        }
    }
}

/// Die Entscheidung in der Großansicht: zwei gleich große Felder, das gewählte ist gefüllt.
struct VerdictPicker: View {
    let verdict: Verdict; let keep: () -> Void; let out: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 4) {
                half("Behalten", "checkmark", "K", verdict == .keep, Ink.keep, keep)
                half("Weg", "xmark", "X", verdict == .out, Ink.grease, out)
            }
            .padding(4).background(Ink.sunken, in: .rect(cornerRadius: 11))
            Text(verdict == .out ? "Liegt in der Ablage. Gelöscht wird erst dort." : verdict == .keep ? "Bleibt. Sammelaktionen überspringen es." : "Noch nicht entschieden.")
                .font(.note).foregroundStyle(Ink.muted)
        }.animation(calm ? nil : .snappy(duration: 0.2), value: verdict)
    }
    private func half(_ t: String, _ icon: String, _ key: String, _ on: Bool, _ c: Color, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 11.5, weight: .bold)).foregroundStyle(on ? Ink.pane : c)
                Text(t).font(.system(size: 13, weight: .semibold))
                Text(key).font(.system(size: 11, weight: .medium)).opacity(0.55)
            }
            .foregroundStyle(on ? Ink.pane : Ink.text).frame(maxWidth: .infinity).frame(height: 36)
            .background(on ? c : Ink.pane, in: .rect(cornerRadius: 8)).contentShape(.rect)
        }.buttonStyle(.plain).help(on ? "Klick hebt die Entscheidung auf" : t == "Weg" ? "In die Ablage legen" : "Behalten und vor Sammelaktionen schützen").accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Kleines Zeichen für Bilder, die nur nebenbei gezeigt werden.
struct VerdictDot: View {
    let verdict: Verdict
    var body: some View {
        if verdict == .out || verdict == .keep {
            Image(systemName: verdict == .out ? "xmark" : "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(Ink.pane)
                .frame(width: 16, height: 16).background(verdict.color, in: .circle).padding(4)
        }
    }
}
