import XCTest
@testable import WAuthCore

final class ReviewGateTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var suite = "", defaults: UserDefaults!

    override func setUp() {
        suite = "review-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func day(_ n: Double) -> Date { start.addingTimeInterval(n * 86_400) }

    private func used(days: Int) -> ReviewGate {
        var gate = ReviewGate(defaults: defaults)
        for n in 0..<days { gate.noteUse(day(Double(n))) }
        return gate
    }

    func testNeedsAMonthAndTenDaysOfUse() {
        XCTAssertFalse(ReviewGate(defaults: defaults).shouldAsk(start, version: "1.0"))
        var gate = used(days: 9)
        for _ in 0..<50 { gate.noteUse(day(8)) }
        XCTAssertFalse(gate.shouldAsk(day(40), version: "1.0"), "Many times on one day is one day")
        gate.noteUse(day(20))
        XCTAssertFalse(gate.shouldAsk(day(29), version: "1.0"), "Never in the first month")
        XCTAssertTrue(gate.shouldAsk(day(30), version: "1.0"))
    }

    func testNotRightAfterAProblem() {
        var gate = used(days: 31)
        gate.noteProblem(day(31))
        XCTAssertFalse(gate.shouldAsk(day(31.5), version: "1.0"))
        XCTAssertTrue(gate.shouldAsk(day(32), version: "1.0"))
    }

    func testOncePerVersionAndFourMonthsApart() {
        var gate = used(days: 31)
        gate.noteAsked(day(31), version: "1.0")
        XCTAssertFalse(gate.shouldAsk(day(400), version: "1.0"))
        XCTAssertFalse(gate.shouldAsk(day(150), version: "1.1"))
        XCTAssertTrue(gate.shouldAsk(day(151), version: "1.1"))
    }

    func testKeptAcrossLaunchesAndForgottenByAnErase() {
        XCTAssertTrue(used(days: 31).state == ReviewGate(defaults: defaults).state)
        var gate = ReviewGate(defaults: defaults)
        XCTAssertEqual(gate.state.days.count, ReviewGate.minDays)
        gate.reset()
        XCTAssertEqual(ReviewGate(defaults: defaults).state, ReviewGate.State())
    }
}
