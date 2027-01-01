import XCTest

private final class FakeOrder: ItemOrderStore {
    var places: [String: Double], refuses = false
    init(_ places: [String: Double]) { self.places = places }
    func read() -> [String: Double]? { places }
    func write(_ changes: [String: Double?]) -> Bool {
        if refuses { return false }
        for (k, v) in changes { places[k] = v }
        return true
    }
}

private final class FakeSpacing: SpacingStore {
    var own: Int?, refuses = false, writes = 0
    init(_ own: Int?) { self.own = own }
    func read() -> Int? { own }
    func write(_ value: Int?) -> Bool { writes += 1; if refuses { return false }; own = value; return true }
}

private final class FakeLogin: LoginItem {
    var isOn: Bool, refuses = false, calls = 0
    init(_ isOn: Bool) { self.isOn = isOn }
    func turnOff() throws { calls += 1; if refuses { throw CocoaError(.featureUnsupported) }; isOn = false }
}

final class UndoEverythingTests: XCTestCase {
    private var url: URL!
    private let start: [String: Double] = ["module:Clock": 0, "status:drive::Item-0": 100, "status:MenuHike::MenuHikeMark": 200, "status:zoom::Item-0": 250]
    override func setUp() { url = FileManager.default.temporaryDirectory.appending(path: "mh-\(UUID())/order.json") }
    override func tearDown() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    func testEverythingGoesBack() throws {
        let places = FakeOrder(start), spacing = FakeSpacing(6), login = FakeLogin(true)
        let order = OrderController(store: places, journalURL: url)
        try order.arrange(hidden: ["drive"])
        XCTAssertNotEqual(places.places, start)
        XCTAssertEqual(UndoEverything.run(order: order, spacing: spacing, login: login), [])
        XCTAssertEqual(places.places, start)
        XCTAssertNil(spacing.own)
        XCTAssertFalse(login.isOn)
        XCTAssertTrue(OrderController(store: places, journalURL: url).movedItems.isEmpty)
    }

    func testNothingIsTouchedWhenNothingWasChanged() {
        let places = FakeOrder(start), spacing = FakeSpacing(nil), login = FakeLogin(false)
        XCTAssertEqual(UndoEverything.run(order: OrderController(store: places, journalURL: url), spacing: spacing, login: login), [])
        XCTAssertEqual(places.places, start)
        XCTAssertEqual(spacing.writes, 0)
        XCTAssertEqual(login.calls, 0)
    }

    func testAFailureDoesNotStopTheRestAndCanBeTriedAgain() throws {
        let places = FakeOrder(start), spacing = FakeSpacing(6), login = FakeLogin(true)
        let order = OrderController(store: places, journalURL: url)
        try order.arrange(hidden: ["drive"])
        places.refuses = true
        XCTAssertEqual(UndoEverything.run(order: order, spacing: spacing, login: login), [.order])
        XCTAssertNil(spacing.own)
        XCTAssertFalse(login.isOn)
        places.refuses = false
        XCTAssertEqual(UndoEverything.run(order: order, spacing: spacing, login: login), [])
        XCTAssertEqual(places.places, start)
    }

    func testARefusedSpacingAndLoginAreReported() {
        let spacing = FakeSpacing(6), login = FakeLogin(true)
        spacing.refuses = true; login.refuses = true
        XCTAssertEqual(UndoEverything.run(order: nil, spacing: spacing, login: login), [.spacing, .login])
    }

    func testAnIconDraggedWhileShownStaysWhereTheUserPutIt() throws {
        let places = FakeOrder(start), order = OrderController(store: places, journalURL: url)
        try order.arrange(hidden: ["drive", "zoom"])
        order.iconsShown()
        places.places["status:drive::Item-0"] = 10
        XCTAssertEqual(UndoEverything.run(order: order, spacing: nil, login: FakeLogin(false)), [])
        XCTAssertEqual(places.places["status:drive::Item-0"], 10)
        XCTAssertEqual(places.places["status:zoom::Item-0"], 250)
    }
}
