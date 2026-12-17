import XCTest

final class EmptyIconTests: XCTestCase {
    func testTheSavedFormComesBackTheSame() {
        let icons = [EmptyIcon(id: 2, width: 8), EmptyIcon(id: 1, width: 64)]
        XCTAssertEqual(EmptyIcon.decode(EmptyIcon.encode(icons)), icons)
    }

    func testBrokenEntriesAreLeftOutAndWidthsStayInRange() {
        XCTAssertEqual(EmptyIcon.decode([[1, 900], [1, 12], [9, 12], [2], [3, -5]]), [EmptyIcon(id: 1, width: 64), EmptyIcon(id: 3, width: 4)])
    }

    func testANewOneTakesTheFirstFreeNumberUpToTheLimit() {
        XCTAssertEqual(EmptyIcon.next(after: [EmptyIcon(id: 1), EmptyIcon(id: 3)])?.id, 2)
        XCTAssertNil(EmptyIcon.next(after: (1...EmptyIcon.limit).map { EmptyIcon(id: $0) }))
    }
}
