import XCTest

final class CrashWatchTests: XCTestCase {
    func testStopsAfterThreeCrashesInTenMinutes() {
        let t = Date(timeIntervalSince1970: 1_000_000)
        var log = CrashLimit.adding(t, to: [])
        log = CrashLimit.adding(t + 60, to: log)
        XCTAssertFalse(CrashLimit.isReached(log))
        XCTAssertTrue(CrashLimit.isReached(CrashLimit.adding(t + 120, to: log)))
        XCTAssertFalse(CrashLimit.isReached(CrashLimit.adding(t + 630, to: log)), "the first one is too long ago")
    }

    func testTheClockMovingBackDoesNotCount() {
        let t = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(CrashLimit.adding(t, to: [t + 500, t + 600]), [t])
    }

    func testOnlyOneCopyCanRun() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "mh-\(UUID())/running.lock")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertTrue(OnlyCopy.claim(url, patience: 0))
        XCTAssertFalse(OnlyCopy.claim(url, patience: 0.2))
    }

    func testUnusableNumbersShowADash() {
        XCTAssertEqual(StatText.percent(.nan), "–")
        XCTAssertEqual(StatText.rate(.infinity), "–")
    }
}
