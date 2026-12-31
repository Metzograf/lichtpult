import LysbordKit
import SwiftUI

/// Controls for the detection. Everything acts at once on the stored measurements, without a new scan.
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
                Text(L("Settings")).font(.title).padding(.top, 22).padding(.bottom, 20)

                block(L("Updates"), L("Version \(AppModel.version)"), info: L("Lysbord asks GitHub for the newest version at each start and once a day. GitHub sees your IP address. Lysbord installs only updates that are signed by the developer and checked by Apple.")) { UpdateSettings() }

                block(L("Model"), info: L("Lets you search in your own words and find similar photos. It runs only on this Mac. If you switch, only missing photos are calculated again. Your marks stay.")) {
                    VStack(spacing: 0) {
                        ForEach(EmbeddingModel.all) { m in
                            ModelRow(spec: m) { removing = m }
                            if m != EmbeddingModel.all.last { Rectangle().fill(Ink.line).frame(height: 1) }
                        }
                    }.padding(.vertical, -14)
                    if let e = model.modelError { Text(e).font(.row).foregroundStyle(Ink.grease).fixedSize(horizontal: false, vertical: true) }
                }

                block(L("Learning"), info: L("Lysbord stores numbers about the subject, measurements and the day of the photo, only on this Mac. If a photo is deleted, these stay without a link to the photo.")) { LearnSettings() }

                block(L("Blur"), Fmt.pictures(model.findings[.blurred]?.count ?? 0)) {
                    LessMore(value: $model.strictness, range: 0...1, width: nil)
                }

                block(L("Scenes"), Fmt.scenes(model.series.count), info: L("Shots belong together if they are similar and the pause between them is not too long.")) {
                    line(L("Longest pause")) {
                        Picker("", selection: $model.tuning.gap) {
                            ForEach([30.0, 60, 180, 600, 1800, 7200], id: \.self) { s in Text(Duration.seconds(s).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))).tag(s) }
                        }.labelsHidden().fixedSize().accessibilityLabel(L("Longest pause"))
                    }
                    LessMore(value: $model.tuning.series, range: 0.60...0.95, flipped: true, width: nil)
                }

                block(L("Duplicates"), Fmt.groups(model.duplicates.count), info: L("Compares the whole library, no matter when you took the photos.")) {
                    LessMore(value: $model.tuning.duplicates, range: 0.94...0.995, flipped: true, width: nil)
                }

                block(L("Reminder photos"), Fmt.pictures(model.purpose.motif.count), info: L("Subjects with a waiting time appear only when you hardly need them as proof anymore.")) {
                    LessMore(value: $model.purposeOptions.strictness, range: 0...1, width: nil)
                    MotifPicker()
                }

                block(L("Large videos"), Fmt.videos(model.findings[.bigVideo]?.count ?? 0)) {
                    line(L("From")) {
                        Picker("", selection: $model.tuning.bigVideo) {
                            ForEach([50, 100, 250, 500, 1000] as [Int64], id: \.self) { Text(Fmt.bytes($0 * 1_000_000)).tag($0 * 1_000_000) }
                        }.labelsHidden().fixedSize().accessibilityLabel(L("Show large videos from"))
                    }
                }

                block("iCloud", info: L("If this is off, the scan uses only previews that are already on this Mac.")) {
                    Toggle(L("Load missing previews from iCloud"), isOn: $model.network).toggleStyle(.checkbox).font(.row)
                }

                block(L("Data"), info: L("Your photos are never copied. Lysbord stores measurements, image vectors and your marks. Scenes and duplicates use vectors from Apple Vision (\(Fmt.n(model.visionCount)) × 768 values), calculated from previews of \(Fmt.n(Quality.workingEdge)) pixels.")) {
                    fact(L("Analyzed"), Fmt.n(model.items.count { $0.state == .analyzed }))
                    fact(L("Database"), Fmt.bytes(model.databaseBytes))
                    if model.deleted.count > 0 { fact(L("Deleted so far"), Fmt.bytes(model.deleted.bytes)) }
                    Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([AppModel.support]) }.buttonStyle(PultButton())
                }

                block(L("Feedback")) { Button(L("Send feedback …")) { model.feedback = .init() }.buttonStyle(PultButton()) }

                HStack {
                    Spacer()
                    Button(L("Reset sliders")) { model.tuning = .init(); model.strictness = 0.5; model.purposeOptions = .init() }
                        .buttonStyle(PultButton()).disabled(model.tuning == .init() && model.strictness == 0.5 && model.purposeOptions == .init())
                }.padding(.top, 20).overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
            }
            .frame(maxWidth: 860, alignment: .leading).padding(.horizontal, 32).padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { model.refreshModelFacts() }
        .confirmationDialog(L("Delete \(removing?.title ?? "")?"), isPresented: .init(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { m in
            Button(L("Delete model"), role: .destructive) { Task { await model.removeModel(m) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: { m in
            Text(Fmt.text(model.installed[m.id].map { L("Frees \(Fmt.bytes($0)).") } ?? "", L("To search, you will need to download it again. Your photos stay.")))
        }
    }

    private func block<C: View>(_ title: String, _ note: String = "", info: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) { Text(title).font(.system(size: 14, weight: .semibold)); if let info { InfoDot(info) } }.frame(height: 22)
                if !note.isEmpty { Text(note).font(.note).foregroundStyle(Ink.muted).lineSpacing(2).monospacedDigit().fixedSize(horizontal: false, vertical: true) }
            }.frame(width: 220, alignment: .leading)
            VStack(alignment: .leading, spacing: 14) { content() }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 22).overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
    }
    private func line<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View { HStack { Text(t).font(.row); Spacer(); c() } }
    private func fact(_ t: String, _ v: String) -> some View { HStack { Text(t); Spacer(); Text(v).foregroundStyle(Ink.muted).monospacedDigit() }.font(.row) }
}

private struct ModelRow: View {
    @Environment(AppModel.self) private var model
    let spec: EmbeddingModel; let remove: () -> Void
    var body: some View {
        let active = model.activeModel == spec, size = model.installed[spec.id], loading = model.installing == spec.id
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: active ? "largecircle.fill.circle" : "circle").font(.system(size: 14)).foregroundStyle(active ? Ink.accent : Ink.muted).padding(.top, 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) { Text(spec.title).font(.rowStrong); InfoDot(Fmt.text(L("Values per photo: \(Fmt.n(spec.dimensions)). Input: \(Fmt.n(spec.imageEdge)) × \(Fmt.n(spec.imageEdge)) pixels. Apache 2.0 license, from huggingface.co/\(spec.repo)."), status(size))) }.frame(height: 18)
                Text(spec.summary).font(.row).foregroundStyle(Ink.muted)
                if loading { ProgressView(value: model.modelProgress ?? 0) { Text((model.modelProgress ?? 0) < 0.999 ? L("\(Fmt.percent(Int((model.modelProgress ?? 0) * 100))) loaded") : L("Setting up and checking")).font(.note).monospacedDigit() }.padding(.top, 4) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if loading { Button(L("Cancel")) { model.cancelInstall() }.buttonStyle(PultButton()) }
                else if size != nil {
                    if active { Text(L("Active")).fixedSize().font(.rowStrong).foregroundStyle(Ink.accent).padding(.trailing, 4) }
                    else { Button(L("Use")) { Task { await model.use(spec) } }.buttonStyle(PultButton(role: .primary)) }
                    Button(L("Reinstall")) { model.install(spec) }.buttonStyle(PultButton()).help(L("Downloads \(Fmt.bytes(spec.bytes)) again. The current model stays in use until everything is checked."))
                    Button(L("Delete …"), action: remove).buttonStyle(PultButton())
                } else {
                    Button(L("Download (\(Fmt.bytes(spec.bytes)))")) { model.install(spec) }.buttonStyle(PultButton(role: active ? .primary : .plain))
                }
            }.disabled(!loading && (model.installing != nil || model.switching))
        }.padding(.vertical, 14)
    }
    private func status(_ size: Int64?) -> String {
        let n = model.vectorCounts[spec.kind] ?? 0
        return Fmt.text(size.map { L("Installed, uses \(Fmt.bytes($0)).") } ?? L("Not installed."), n == 0 ? L("No vectors yet.") : L("Stored vectors: \(Fmt.n(n))."))
    }
}
