import LichtpultKit
import SwiftUI

struct Sidebar: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Lichtpult").font(.system(size: 15, weight: .bold).width(.expanded))
                Spacer()
                Button { model.section = .settings } label: {
                    Image(systemName: "gearshape").font(.system(size: 13.5)).foregroundStyle(model.section == .settings ? Ink.accent : Ink.muted)
                        .frame(width: 28, height: 28).background(model.section == .settings ? Ink.accent.opacity(0.11) : .clear, in: .rect(cornerRadius: 6)).contentShape(.rect)
                }.buttonStyle(.plain).help("Einstellungen (⌘,)").accessibilityLabel("Einstellungen")
            }.padding(.leading, 20).padding(.trailing, 12).padding(.top, 8).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    row(.overview, "Übersicht", "square.grid.3x3", nil)
                    row(.search, "Suche", "magnifyingglass", nil)
                    row(.forYou, "Für dich", "person", model.taste?.isUseful == true ? model.forYou.count : nil)
                    head("Misslungen")
                    ForEach(Finding.allCases.filter(\.isDefect)) { f in row(.finding(f), f == .blurred ? "Verwackelt, unscharf" : f.title, f.icon, model.findings[f]?.count ?? 0) }
                    head("Mehrfach fotografiert")
                    row(.series, "Strecken", "square.stack.3d.down.right", model.series.count)
                    row(.duplicates, "Duplikate", "square.on.square", model.duplicates.count)
                    head("Nur zum Merken")
                    row(.purpose, "Zweckfotos", "pin", model.purpose.motif.count)
                    ForEach([Finding.document, .screenshot]) { f in row(.finding(f), f.title, f.icon, model.findings[f]?.count ?? 0) }
                    head("Braucht viel Platz")
                    ForEach([Finding.bigVideo]) { f in row(.finding(f), f.title, f.icon, model.findings[f]?.count ?? 0) }
                }.padding(.horizontal, 10)
            }.scrollIndicators(.never)
            ScanStatus()
            TrayRow()
        }
        .background(Ink.pane.ignoresSafeArea())
    }
    private func head(_ t: String) -> some View { Text(t).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.muted).padding(.leading, 10).padding(.top, 18).padding(.bottom, 5) }
    private func row(_ s: Section, _ t: String, _ icon: String, _ n: Int?) -> some View { SideRow(section: s, title: t, icon: icon, count: n) }
}

private struct SideRow: View {
    @Environment(AppModel.self) private var model
    let section: Section; let title: String; let icon: String; let count: Int?
    @State private var hover = false
    var body: some View {
        let on = model.section == section
        Button { model.section = section } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 12.5)).frame(width: 18).foregroundStyle(on ? Ink.accent : Ink.muted)
                Text(title).font(on ? .rowStrong : .row).lineLimit(1)
                Spacer(minLength: 4)
                if let count { Text(Fmt.n(count)).font(.note).monospacedDigit().foregroundStyle(Ink.muted).opacity(count == 0 ? 0.55 : 1).contentTransition(.numericText()) }
            }
            .padding(.horizontal, 10).frame(height: 29)
            .background(on ? Ink.accent.opacity(0.11) : hover ? Ink.sunken.opacity(0.7) : .clear, in: .rect(cornerRadius: 6)).contentShape(.rect)
        }.buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct ScanStatus: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let p = model.progress
        VStack(alignment: .leading, spacing: 7) {
            if model.scanning {
                HStack {
                    Text(p.total == 0 ? "Bilder werden gezählt" : "\(Fmt.n(p.done)) von \(Fmt.n(p.total))").monospacedDigit()
                    Spacer()
                    Button("Anhalten") { model.pause() }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) { Capsule().fill(Ink.sunken); Capsule().fill(Ink.accent).frame(width: g.size.width * (p.total > 0 ? Double(p.done) / Double(p.total) : 0)) }
                }.frame(height: 4).animation(.linear(duration: 0.4), value: p.done)
                if let r = p.remaining { Text("Noch \(Fmt.span(r))").foregroundStyle(Ink.muted) }
            } else {
                HStack {
                    Text(model.scanError == nil ? "\(Fmt.n(model.items.count)) Objekte" : "Scan abgebrochen").monospacedDigit()
                    Spacer()
                    Button(p.done < p.total ? "Fortsetzen" : "Neue suchen") { model.scan(tell: true) }.buttonStyle(.plain).foregroundStyle(Ink.accent).help("Sucht neue Bilder in deiner Mediathek. Gelöscht wird dabei nichts.")
                }
                if let e = model.scanError { Text(e).foregroundStyle(Ink.grease).fixedSize(horizontal: false, vertical: true) }
                let missing = model.source?.isPhotosLibrary == true ? model.items.count { $0.needsBetterPreview } : 0
                if missing > 0 {
                    Button("\(Fmt.n(missing)) aus iCloud nachladen") { model.network = true; model.scan() }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                }
            }
        }
        .font(.note).padding(.horizontal, 20).padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
    }
}

private struct TrayRow: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let n = model.out.count, on = model.section == .tray
        Button { model.section = .tray } label: {
            HStack(spacing: 10) {
                Image(systemName: n == 0 ? "tray" : "tray.full").font(.system(size: 15)).foregroundStyle(n == 0 ? Ink.muted : Ink.grease)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Ablage").font(.rowStrong)
                    Text(n == 0 ? "Leer" : "\(Fmt.pictures(n)), \(Fmt.bytes(model.outBytes))").font(.note).foregroundStyle(Ink.muted).monospacedDigit().contentTransition(.numericText())
                    if model.deleted.count > 0 { Text("Bisher \(Fmt.bytes(model.deleted.bytes)) gelöscht").font(.system(size: 11)).foregroundStyle(Ink.muted).monospacedDigit().contentTransition(.numericText()).padding(.top, 2) }
                }
                Spacer()
            }.padding(.horizontal, 20).frame(height: model.deleted.count > 0 ? 74 : 58).background(on ? Ink.accent.opacity(0.11) : .clear).contentShape(.rect)
        }.buttonStyle(.plain).animation(.snappy, value: n)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
    }
}
