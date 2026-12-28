import Foundation

/// Eine Serienaufnahme, wie die Mediathek sie jetzt gerade kennt.
///
/// Am 2026-12-28 mit erzeugten Bildern unter iOS 26.3 im Simulator nachgemessen, Apple dokumentiert es nicht:
/// Löscht man das Titelbild (`representsBurst`), verschwindet die ganze Serie, auch wenn nur das Titelbild gemeint war.
/// Löscht man andere Bilder, verschwinden genau diese. Ein Favorit ändert das Titelbild nicht.
/// Unter macOS ist das nicht getestet. Deshalb löscht `PhotosLibrary` beim ersten Mal nur aus einer Serie und sieht nach.
public struct BurstState: Sendable, Equatable {
    public var members: Set<String>, leads: Set<String>
    /// In der Fotos-App wurde schon eine Auswahl getroffen. Wie sich Löschen dann verhält, ist nicht geprüft.
    public var picked: Bool
    public init(members: Set<String>, leads: Set<String>, picked: Bool) { self.members = members; self.leads = leads; self.picked = picked }
    /// Was sich löschen lässt, ohne dass ein nicht gewähltes Bild mit verschwindet
    public func deletable(_ chosen: Set<String>, partly: Bool = true) -> Set<String> {
        if members.isSubset(of: chosen) { return members }
        guard partly, !picked, leads.count == 1, leads.isSubset(of: members) else { return [] }
        return members.intersection(chosen).subtracting(leads)
    }
}

/// Zerlegt eine Löschung danach, ob Bilder aus derselben Serie übrig bleiben.
public struct BurstPlan: Sendable {
    /// Bilder, die nicht gelöscht werden dürfen
    public private(set) var blocked = Set<String>()
    /// Gewählte Bilder aus Serien, von denen etwas übrig bleibt
    public private(set) var partial = Set<String>()
    /// Bilder dieser Serien, die danach noch da sein müssen
    public private(set) var siblings = Set<String>()
    /// Die kleinste dieser Löschungen, als erster Versuch
    public private(set) var probe: [String] = []
    public init(_ ids: [String], burst: (String) -> String?, states: [String: BurstState], partly: Bool = true) {
        let chosen = Set(ids)
        for (key, mine) in Dictionary(grouping: ids.filter { burst($0) != nil }, by: { burst($0)! }).sorted(by: { $0.key < $1.key }) {
            guard let s = states[key] else { blocked.formUnion(mine); continue }
            let ok = s.deletable(chosen, partly: partly)
            blocked.formUnion(Set(mine).subtracting(ok))
            let go = mine.filter(ok.contains)
            guard !go.isEmpty, !s.members.isSubset(of: chosen) else { continue }
            partial.formUnion(go); siblings.formUnion(s.members.subtracting(go))
            if probe.isEmpty || go.count < probe.count { probe = go }
        }
    }
}

public struct TrashResult: Sendable {
    public var gone: Set<String>
    /// Nicht gewählte Bilder, die trotzdem verschwunden sind. Muss immer leer sein, sonst wird gewarnt.
    public var lost: Set<String>
    public init(gone: Set<String>, lost: Set<String> = []) { self.gone = gone; self.lost = lost }
}
