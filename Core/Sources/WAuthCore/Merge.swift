import Foundation

/// The one merge engine. `sync` combines two copies of the same list; `add` brings codes in from a backup,
/// a transfer or another app without ever changing or removing one already on the device.
public enum Merge {
    public static let trashDays = 30

    /// Combines two copies of one list. The result is the same whichever side is given first.
    public static func sync(_ a: [Entry], _ b: [Entry]) -> [Entry] {
        var byID: [UUID: Entry] = [:]
        for entry in a + b {
            if let other = byID[entry.id] { byID[entry.id] = winner(other, entry) } else { byID[entry.id] = entry }
        }
        return byID.values.sorted(by: order)
    }

    /// Higher revision, then later change, then install ID. The last step only matters for records made in the same
    /// millisecond, and compares the whole record so both sides still agree.
    static func winner(_ a: Entry, _ b: Entry) -> Entry {
        if a.revision != b.revision { return a.revision > b.revision ? a : b }
        if a.modified != b.modified { return a.modified > b.modified ? a : b }
        if a.origin != b.origin { return a.origin.uuidString > b.origin.uuidString ? a : b }
        let left = (try? canonicalJSON(a)) ?? Data(), right = (try? canonicalJSON(b)) ?? Data()
        return left.lexicographicallyPrecedes(right) ? b : a
    }

    /// The user's own order: position, then when it was added.
    public static func order(_ a: Entry, _ b: Entry) -> Bool {
        if a.position != b.position { return a.position < b.position }
        if a.created != b.created { return a.created < b.created }
        return a.id.uuidString < b.id.uuidString
    }

    /// A drag in a list that shows pinned codes first. `destination` counts as SwiftUI's `onMove` does. A code
    /// can't leave its own group, pinned or not, and only the moved code gets a new position.
    public static func move(_ list: [Entry], from source: Int, to destination: Int) -> (id: UUID, position: Double)? {
        guard list.indices.contains(source) else { return nil }
        let moved = list[source]
        let group = list.filter { $0.pinned == moved.pinned }
        let start = moved.pinned ? 0 : list.filter(\.pinned).count
        let from = source - start
        let to = min(max(destination - start, 0), group.count)
        // Dropping a code just before or just after itself changes nothing.
        guard to != from, to != from + 1 else { return nil }
        let before = to > 0 ? group[to - 1].position : nil
        let after = to < group.count ? group[to].position : nil
        switch (before, after) {
        case let (b?, a?): return (moved.id, (a + b) / 2)
        case let (b?, nil): return (moved.id, b + 1)
        case let (nil, a?): return (moved.id, a - 1)
        default: return nil
        }
    }

    public struct Addition: Sendable {
        /// The whole list after adding.
        public var records: [Entry]
        public var added: [Entry]
        public var alreadyHere: [Entry]
    }

    public static func add(_ incoming: [Entry], to existing: [Entry], install: UUID, now: Date = Date()) -> Addition {
        var records = existing
        var added: [Entry] = [], alreadyHere: [Entry] = []
        var next = (existing.map(\.position).max() ?? 0) + 1

        func index(of id: UUID) -> Int? { records.firstIndex { $0.id == id } }

        for var entry in incoming.sorted(by: order) {
            if !entry.isLive {
                // Trash and deletion records travel with a restore, but never touch an ID that is already here.
                if index(of: entry.id) == nil { records.append(entry) }
                continue
            }
            if let same = records.first(where: { $0.isLive && $0.codeIdentity == entry.codeIdentity }) {
                alreadyHere.append(same)
                continue
            }
            if let i = records.firstIndex(where: { !$0.purged && $0.trashed != nil && $0.codeIdentity == entry.codeIdentity }) {
                records[i].trashed = nil
                records[i].touch(by: install, now: now)
                added.append(records[i])
                continue
            }
            entry.position = next
            next += 1
            if let i = index(of: entry.id) {
                if records[i].isLive {
                    // Same ID but different codes: keep both.
                    entry.id = UUID()
                    records.append(entry)
                } else {
                    // Deleted here earlier. Bringing it in again is a new change that outranks the deletion.
                    entry.revision = records[i].revision
                    entry.touch(by: install, now: now)
                    records[i] = entry
                }
            } else {
                records.append(entry)
            }
            added.append(entry)
        }
        return Addition(records: records, added: added, alreadyHere: alreadyHere)
    }

    /// Deletes for good what has been in Trash for 30 days.
    public static func expireTrash(_ records: [Entry], install: UUID, now: Date = Date()) -> [Entry] {
        records.map { entry in
            guard !entry.purged, let trashed = entry.trashed, daysLeft(trashed: trashed, now: now) <= 0 else { return entry }
            var copy = entry
            copy.purge(by: install, now: now)
            return copy
        }
    }

    public static func daysLeft(trashed: Int64, now: Date = Date()) -> Int {
        let elapsed = now.timeIntervalSince(Date(milliseconds: trashed))
        return trashDays - Int(max(0, elapsed) / 86_400)
    }
}
