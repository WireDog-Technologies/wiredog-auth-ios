import XCTest
@testable import WAuthCore

final class MergeTests: XCTestCase {
    private let phone = UUID(), tablet = UUID()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func entry(_ name: String, position: Double) -> Entry {
        Entry(issuer: name, account: "", secret: Data("made-up-\(name)".utf8), position: position, now: start, origin: phone)
    }

    /// Two installs change one list apart and end up identical.
    func testTwoInstallsConverge() {
        let shared = [entry("A", position: 1), entry("B", position: 2), entry("C", position: 3)]
        var a = shared, b = shared

        a[0].issuer = "A renamed"; a[0].touch(by: phone, now: start.addingTimeInterval(10))
        a[1].trashed = start.milliseconds; a[1].touch(by: phone, now: start.addingTimeInterval(11))
        a.append(entry("D", position: 4))

        b[2].position = 0.5; b[2].touch(by: tablet, now: start.addingTimeInterval(12))
        b[1].purge(by: tablet, now: start.addingTimeInterval(13))
        b[1].touch(by: tablet, now: start.addingTimeInterval(14))
        b.append(entry("E", position: 5))

        let merged = Merge.sync(a, b)
        XCTAssertEqual(merged, Merge.sync(b, a))
        XCTAssertEqual(merged, Merge.sync(merged, a))
        XCTAssertEqual(merged.count, 5)
        XCTAssertEqual(merged.filter(\.isLive).map(\.issuer), ["C", "A renamed", "D", "E"])
        XCTAssertTrue(merged.first { $0.id == shared[1].id }!.purged, "a deleted code must not come back")
    }

    func testAddingNeverChangesWhatIsHere() {
        var mine = entry("A", position: 1)
        mine.note = "mine"
        var theirs = mine
        theirs.note = "theirs"
        theirs.revision = 9
        let result = Merge.add([theirs, entry("B", position: 2)], to: [mine], install: tablet, now: start)
        XCTAssertEqual(result.added.map(\.issuer), ["B"])
        XCTAssertEqual(result.alreadyHere.count, 1)
        XCTAssertEqual(result.records.first, mine)
    }

    func testAddingBringsBackWhatWasDeleted() {
        let original = entry("A", position: 1)
        var trashed = original
        trashed.trashed = start.milliseconds
        var purged = original
        purged.purge(by: phone, now: start)
        for gone in [trashed, purged] {
            let result = Merge.add([original], to: [gone], install: phone, now: start)
            XCTAssertEqual(result.records.filter(\.isLive).count, 1)
            XCTAssertEqual(result.records.count, 1)
            XCTAssertGreaterThan(result.records[0].revision, gone.revision)
        }
    }

    func testTrashExpires() {
        var old = entry("A", position: 1)
        old.trashed = start.milliseconds
        XCTAssertFalse(Merge.expireTrash([old], install: phone, now: start.addingTimeInterval(29 * 86_400))[0].purged)
        let after = Merge.expireTrash([old], install: phone, now: start.addingTimeInterval(30 * 86_400))[0]
        XCTAssertTrue(after.purged)
        XCTAssertTrue(after.secret.isEmpty)
    }

    /// Dragging in a list that shows pinned codes first.
    func testMoveKeepsPinnedOnTop() {
        func entry(_ name: String, _ position: Double, pinned: Bool = false) -> Entry {
            Entry(issuer: name, account: "", secret: Data([1]), pinned: pinned, position: position)
        }
        var list = [entry("A", 5, pinned: true), entry("B", 9, pinned: true),
                    entry("C", 1), entry("D", 2), entry("E", 3)]
        func drag(_ from: Int, _ to: Int) -> [String] {
            var copy = list
            if let move = Merge.move(copy, from: from, to: to), let i = copy.firstIndex(where: { $0.id == move.id }) {
                copy[i].position = move.position
            }
            return (copy.filter(\.pinned).sorted(by: Merge.order) + copy.filter { !$0.pinned }.sorted(by: Merge.order))
                .map(\.issuer)
        }
        XCTAssertEqual(drag(4, 2), ["A", "B", "E", "C", "D"])
        XCTAssertEqual(drag(2, 5), ["A", "B", "D", "E", "C"])
        XCTAssertEqual(drag(2, 4), ["A", "B", "D", "C", "E"])
        XCTAssertEqual(drag(1, 0), ["B", "A", "C", "D", "E"])
        // Dropped outside its group: it stops at the group's edge.
        XCTAssertEqual(drag(4, 0), ["A", "B", "E", "C", "D"])
        XCTAssertEqual(drag(0, 5), ["B", "A", "C", "D", "E"])
        // Dropped where it was.
        XCTAssertNil(Merge.move(list, from: 2, to: 2))
        XCTAssertNil(Merge.move(list, from: 2, to: 3))
        XCTAssertNil(Merge.move(list, from: 4, to: 5))
        XCTAssertNil(Merge.move(list, from: 9, to: 0))
        list = [entry("Only", 1)]
        XCTAssertNil(Merge.move(list, from: 0, to: 1))
    }
}
