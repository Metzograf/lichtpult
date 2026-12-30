import Foundation

/// A burst as the library knows it right now.
///
/// Measured on 2026-12-28 with generated photos in the iOS 26.3 simulator, Apple does not document it:
/// Deleting the key photo (`representsBurst`) removes the whole burst, even if only the key photo was meant.
/// Deleting other photos removes exactly those. A favorite does not change the key photo.
/// This is not tested on macOS. For this reason, `PhotosLibrary` first deletes from one burst only and then checks.
public struct BurstState: Sendable, Equatable {
    public var members: Set<String>, leads: Set<String>
    /// A selection was already made in the Photos app. How deletion behaves then is not tested.
    public var picked: Bool
    public init(members: Set<String>, leads: Set<String>, picked: Bool) { self.members = members; self.leads = leads; self.picked = picked }
    /// What can be deleted without also losing a photo that was not chosen
    public func deletable(_ chosen: Set<String>, partly: Bool = true) -> Set<String> {
        if members.isSubset(of: chosen) { return members }
        guard partly, !picked, leads.count == 1, leads.isSubset(of: members) else { return [] }
        return members.intersection(chosen).subtracting(leads)
    }
}

/// Splits a deletion by whether photos of the same burst remain.
public struct BurstPlan: Sendable {
    /// Photos that must not be deleted
    public private(set) var blocked = Set<String>()
    /// Chosen photos from bursts of which something remains
    public private(set) var partial = Set<String>()
    /// Photos of these bursts that must still exist afterwards
    public private(set) var siblings = Set<String>()
    /// The smallest of these deletions, as a first attempt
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
    /// Photos that disappeared although they were not chosen. Must always be empty, otherwise the app warns.
    public var lost: Set<String>
    public init(gone: Set<String>, lost: Set<String> = []) { self.gone = gone; self.lost = lost }
}
