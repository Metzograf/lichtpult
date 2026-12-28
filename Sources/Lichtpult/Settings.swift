import LichtpultKit
import SwiftUI

/// Stellschrauben der Erkennung. Alles wirkt sofort auf die gespeicherten Messwerte, ohne neuen Scan.
struct Tuning: Equatable, Codable {
    var gap: Double = 180
    var series: Double = 0.80
    var duplicates: Double = 0.97
    var bigVideo: Int64 = 100_000_000

    var options: Grouping.Options {
        var o = Grouping.Options(); o.gap = gap; o.seriesSimilarity = Float(series); o.duplicateSimilarity = Float(duplicates); return o
    }
    static var saved: Tuning { UserDefaults.standard.data(forKey: "erkennung").flatMap { try? JSONDecoder().decode(Tuning.self, from: $0) } ?? .init() }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "erkennung") }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var removing: EmbeddingModel?
    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Einstellungen").font(.title).padding(.top, 22).padding(.bottom, 20)

                block("Modell", "Macht aus jedem Bild einen Vektor, für die Suche in eigenen Worten und für ähnliche Bilder. Es rechnet nur auf diesem Mac.") {
                    VStack(spacing: 0) {
                        ForEach(EmbeddingModel.all) { m in
                            ModelRow(spec: m) { removing = m }
                            if m != EmbeddingModel.all.last { Rectangle().fill(Ink.line).frame(height: 1) }
                        }
                    }.padding(.vertical, -14)
                    if let e = model.modelError { Text(e).font(.row).foregroundStyle(Ink.grease).fixedSize(horizontal: false, vertical: true) }
                    Text("Jedes Modell behält seine eigenen Vektoren. Beim Wechsel werden nur die fehlenden berechnet, Messwerte und Markierungen bleiben.").font(.note).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                }

                block("Unschärfe", "\(Fmt.pictures(model.findings[.blurred]?.count ?? 0)) gelten gerade als verwackelt oder unscharf.") {
                    slider("Strenge", $model.strictness, 0...1, "Nur klare Fälle", "Auch Grenzfälle")
                }

                block("Strecken", "\(Fmt.n(model.series.count)) Strecken mit \(Fmt.pictures(model.series.reduce(0) { $0 + $1.ids.count })).") {
                    line("Höchster Abstand zwischen zwei Aufnahmen") {
                        Picker("", selection: $model.tuning.gap) {
                            Text("30 Sekunden").tag(30.0); Text("1 Minute").tag(60.0); Text("3 Minuten").tag(180.0)
                            Text("10 Minuten").tag(600.0); Text("30 Minuten").tag(1800.0); Text("2 Stunden").tag(7200.0)
                        }.labelsHidden().fixedSize().accessibilityLabel("Höchster Abstand zwischen zwei Aufnahmen")
                    }
                    slider("Ähnlichkeit", $model.tuning.series, 0.60...0.95, "Ungefähr gleich", "Fast identisch")
                }

                block("Duplikate", "\(Fmt.n(model.duplicates.count)) Gruppen. Verglichen wird über die ganze Mediathek, egal wann aufgenommen.") {
                    slider("Ähnlichkeit", $model.tuning.duplicates, 0.94...0.995, "Sehr ähnlich", "Praktisch gleich")
                }

                block("Zweckfotos", "\(Fmt.pictures(model.purpose.motif.count)) sind gerade vorgeschlagen. Motive mit einer Frist erscheinen erst, wenn sie als Nachweis kaum noch gebraucht werden.") {
                    slider("Strenge", $model.purposeOptions.strictness, 0...1, "Nur klare Fälle", "Auch Grenzfälle")
                    MotifPicker()
                    HStack {
                        Text(model.lessons.isEmpty ? "Noch nichts gelernt. Was du bei Zweckfotos behältst oder ablegst, verbessert die nächsten Vorschläge." : "Gelernt aus \(Fmt.n(model.lessons.count)) \(model.lessons.count == 1 ? "Entscheidung" : "Entscheidungen"). Gespeichert sind nur Vektoren, auch von gelöschten Bildern.").font(.note).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Gelerntes vergessen") { model.forgetLessons() }.buttonStyle(PultButton()).disabled(model.lessons.isEmpty)
                    }
                }

                block("Große Videos", "\(Fmt.n(model.findings[.bigVideo]?.count ?? 0)) Videos liegen darüber.") {
                    line("Anzeigen ab") {
                        Picker("", selection: $model.tuning.bigVideo) {
                            ForEach([50, 100, 250, 500, 1000] as [Int64], id: \.self) { Text(Fmt.bytes($0 * 1_000_000)).tag($0 * 1_000_000) }
                        }.labelsHidden().fixedSize().accessibilityLabel("Große Videos anzeigen ab")
                    }
                }

                block("iCloud", "Ohne Haken nutzt der Scan nur Vorschauen, die schon auf dem Mac liegen.") {
                    Toggle("Fehlende Vorschauen aus iCloud laden", isOn: $model.network).toggleStyle(.checkbox).font(.row)
                }

                block("Daten", "Bilder werden nie kopiert. Gespeichert sind nur Messwerte, Vektoren und deine Markierungen.") {
                    fact("Ausgewertete Objekte", Fmt.n(model.items.count { $0.state == .analyzed }))
                    fact("Bildvektoren für Strecken und Duplikate", "\(Fmt.n(model.visionCount)), je 768 Werte, Apple Vision")
                    fact("Vorschau für die Auswertung", "\(Quality.workingEdge) Pixel lange Kante")
                    fact("Datenbank", Fmt.bytes(model.databaseBytes))
                    if model.deleted.count > 0 { fact("Bisher gelöscht", "\(Fmt.n(model.deleted.count)) Objekte, \(Fmt.bytes(model.deleted.bytes))") }
                    Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([AppModel.support]) }.buttonStyle(PultButton())
                }

                HStack {
                    Spacer()
                    Button("Erkennung auf Standard zurücksetzen") { model.tuning = .init(); model.strictness = 0.5; model.purposeOptions = .init() }
                        .buttonStyle(PultButton()).disabled(model.tuning == .init() && model.strictness == 0.5 && model.purposeOptions == .init())
                }.padding(.top, 20).overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
            }
            .frame(maxWidth: 860, alignment: .leading).padding(.horizontal, 32).padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { model.refreshModelFacts() }
        .confirmationDialog("\(removing?.title ?? "Modell") löschen?", isPresented: .init(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { m in
            Button("Modell löschen", role: .destructive) { Task { await model.removeModel(m) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { m in
            Text("Die Modelldateien verschwinden von diesem Mac\(model.installed[m.id].map { " und machen \(Fmt.bytes($0)) frei" } ?? ""). Deine Bilder, Auswertungen und die schon berechneten Vektoren bleiben. Für die Suche musst du das Modell dann neu laden.")
        }
    }

    private func block<C: View>(_ title: String, _ note: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(note).font(.note).foregroundStyle(Ink.muted).lineSpacing(2).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }.frame(width: 220, alignment: .leading)
            VStack(alignment: .leading, spacing: 14) { content() }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 22).overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
    }
    private func line<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View { HStack { Text(t).font(.row); Spacer(); c() } }
    private func fact(_ t: String, _ v: String) -> some View { HStack { Text(t); Spacer(); Text(v).foregroundStyle(Ink.muted).monospacedDigit() }.font(.row) }
    private func slider(_ t: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ low: String, _ high: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(t); Spacer(); Text("\(Int((v.wrappedValue * 100).rounded())) %").foregroundStyle(Ink.muted).monospacedDigit() }.font(.row)
            Slider(value: v, in: r).labelsHidden().accessibilityLabel(t)
            HStack { Text(low); Spacer(); Text(high) }.font(.note).foregroundStyle(Ink.muted)
        }
    }
}

private struct ModelRow: View {
    @Environment(AppModel.self) private var model
    let spec: EmbeddingModel; let remove: () -> Void
    var body: some View {
        let active = model.activeModel == spec, size = model.installed[spec.id], loading = model.installing == spec.id
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: active ? "largecircle.fill.circle" : "circle").font(.system(size: 14)).foregroundStyle(active ? Ink.accent : Ink.muted).padding(.top, 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(spec.title).font(.rowStrong)
                Text(spec.summary).font(.row).foregroundStyle(Ink.muted)
                Text("\(Fmt.n(spec.dimensions)) Werte je Bild, sieht \(spec.imageEdge) × \(spec.imageEdge) Pixel, Apache 2.0. ").font(.note).foregroundStyle(Ink.muted).monospacedDigit()
                    + Text("[Quelle](https://huggingface.co/\(spec.repo))").font(.note)
                Text(status(size)).font(.note).foregroundStyle(Ink.muted).monospacedDigit()
                if loading { ProgressView(value: model.modelProgress ?? 0) { Text((model.modelProgress ?? 0) < 0.999 ? "\(Int((model.modelProgress ?? 0) * 100)) % geladen" : "Wird eingerichtet und geprüft").font(.note).monospacedDigit() }.padding(.top, 4) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if loading { Button("Abbrechen") { model.cancelInstall() }.buttonStyle(PultButton()) }
                else if size != nil {
                    if active { Text("Aktiv").font(.rowStrong).foregroundStyle(Ink.accent).padding(.trailing, 4) }
                    else { Button("Verwenden") { Task { await model.use(spec) } }.buttonStyle(PultButton(role: .primary)) }
                    Button("Neu installieren") { model.install(spec) }.buttonStyle(PultButton()).help("Lädt \(Fmt.bytes(spec.bytes)) neu. Bis alles geprüft ist, bleibt das vorhandene Modell im Einsatz.")
                    Button("Löschen …", action: remove).buttonStyle(PultButton())
                } else {
                    Button("Laden, \(Fmt.bytes(spec.bytes))") { model.install(spec) }.buttonStyle(PultButton(role: active ? .primary : .plain))
                }
            }.disabled(!loading && (model.installing != nil || model.switching))
        }.padding(.vertical, 14)
    }
    private func status(_ size: Int64?) -> String {
        let n = model.vectorCounts[spec.kind] ?? 0
        return (size.map { "Installiert, belegt \(Fmt.bytes($0)). " } ?? "Nicht installiert. ") + (n == 0 ? "Noch keine Vektoren." : "\(Fmt.n(n)) Vektoren gespeichert.")
    }
}
