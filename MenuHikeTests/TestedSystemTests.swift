import XCTest

final class TestedSystemTests: XCTestCase {
    private func version(_ major: Int, _ minor: Int, _ patch: Int = 0) -> OperatingSystemVersion {
        OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
    }

    func testAsksOnceForEachUntestedVersion() {
        XCTAssertFalse(TestedSystem.needsAsking(version(27, 3), accepted: nil))
        XCTAssertFalse(TestedSystem.needsAsking(version(27, 3, 1), accepted: nil))
        XCTAssertTrue(TestedSystem.needsAsking(version(27, 4), accepted: nil))
        XCTAssertFalse(TestedSystem.needsAsking(version(27, 4, 1), accepted: "27.4"))
        XCTAssertTrue(TestedSystem.needsAsking(version(28, 0), accepted: "27.4"))
        XCTAssertTrue(TestedSystem.needsAsking(version(27, 2), accepted: nil))
    }
}
