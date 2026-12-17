import XCTest

final class IdleCountdownTests: XCTestCase {
    func testEndsAfterTheWholeDelay() {
        var c = IdleCountdown(delay: 5, now: 100)
        XCTAssertFalse(c.isOver(now: 104.9, inUse: false))
        XCTAssertTrue(c.isOver(now: 105, inUse: false))
    }

    func testUseStartsTheCountAgain() {
        var c = IdleCountdown(delay: 5, now: 100)
        XCTAssertFalse(c.isOver(now: 104, inUse: true))
        XCTAssertFalse(c.isOver(now: 108, inUse: false))
        XCTAssertTrue(c.isOver(now: 109, inUse: false))
    }

    func testNeverEndsWhileInUse() {
        var c = IdleCountdown(delay: 5, now: 100)
        XCTAssertFalse(c.isOver(now: 500, inUse: true))
    }
}
