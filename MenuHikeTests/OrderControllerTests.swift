import XCTest

private final class FakeOrder: ItemOrderStore {
    var places: [String: Double]?
    var writes = 0
    init(_ p: [String: Double]?) { places = p }
    func read() -> [String: Double]? { places }
    func write(_ changes: [String: Double?]) -> Bool {
        guard places != nil else { return false }
        writes += 1
        for (k, v) in changes { places![k] = v }
        return true
    }
    /// Names from left to right.
    var bar: [String] { places!.sorted { $0.value > $1.value }.map(\.key) }
}

final class OrderControllerTests: XCTestCase {
    private var url: URL!
    private let mark = "status:MenuHike::MenuHikeMark"
    private let start: [String: Double] = ["module:Clock": 0, "status:drive::Item-0": 100, "status:MenuHike::MenuHikeMark": 200, "status:MenuHike::MenuHike.cpu": 300, "status:zoom::Item-0": 250]
    override func setUp() { url = FileManager.default.temporaryDirectory.appending(path: "mh-\(UUID())/order.json") }
    override func tearDown() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    func testHiddenIconsGoLeftOfTheMarkAndTheRestStays() throws {
        let s = FakeOrder(start)
        try OrderController(store: s, journalURL: url).arrange(hidden: ["drive", "zoom"])
        XCTAssertEqual(s.bar, ["status:zoom::Item-0", "status:drive::Item-0", mark, "status:MenuHike::MenuHike.cpu", "module:Clock"])
        XCTAssertEqual(s.places!["status:MenuHike::MenuHike.cpu"], 300)
        XCTAssertEqual(s.places!["module:Clock"], 0)
    }

    func testASystemIconGoesLeftOfTheMarkAndBack() throws {
        var places = start
        places["module:Bluetooth"] = 60
        let s = FakeOrder(places), c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: [SystemIcon.bluetooth.id])
        XCTAssertGreaterThan(s.places!["module:Bluetooth"]!, s.places![mark]!)
        XCTAssertEqual(s.places!.count, places.count)
        try c.arrange(hidden: [])
        XCTAssertEqual(s.places!["module:Bluetooth"], 60)
    }

    func testANewItemOfOursStartsJustRightOfTheMark() throws {
        let s = FakeOrder(start), c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["drive"])
        c.place("MenuHike.spacer.1")
        XCTAssertEqual(s.bar.prefix(3), ["status:drive::Item-0", mark, "status:MenuHike::MenuHike.spacer.1"])
        let writes = s.writes
        try c.arrange(hidden: ["drive"])
        XCTAssertEqual(s.writes, writes, "The new item mustn’t push the mark aside")
    }

    func testAnItemOfOursTheUserMovedKeepsItsPlace() {
        let s = FakeOrder(start), c = OrderController(store: s, journalURL: url)
        c.place("MenuHike.cpu")
        XCTAssertEqual(s.places!, start)
        c.place("MenuHike.spacer.1"); s.places!["status:MenuHike::MenuHike.spacer.1"] = 50; c.place("MenuHike.spacer.1")
        XCTAssertEqual(s.places!["status:MenuHike::MenuHike.spacer.1"], 50)
    }

    func testPlacingWithoutAccessDoesNothing() {
        let s = FakeOrder(nil)
        OrderController(store: s, journalURL: url).place("MenuHike.spacer.1")
        XCTAssertEqual(s.writes, 0)
    }

    func testDoesNothingWhenAlreadyInPlace() throws {
        let s = FakeOrder(start), c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["drive"])
        try c.arrange(hidden: ["drive"])
        XCTAssertEqual(s.writes, 1)
    }

    func testAnIconNoLongerHiddenGoesBack() throws {
        let s = FakeOrder(start), c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["drive", "zoom"])
        try c.arrange(hidden: ["zoom"])
        XCTAssertEqual(s.places!["status:drive::Item-0"], 100)
        XCTAssertEqual(s.bar.prefix(2), ["status:zoom::Item-0", mark])
    }

    func testRestoreUndoesEverythingEvenAfterARelaunch() throws {
        let s = FakeOrder(start)
        try OrderController(store: s, journalURL: url).arrange(hidden: ["drive", "new"])
        XCTAssertNotNil(s.places!["status:new::Item-0"])
        let again = OrderController(store: s, journalURL: url)
        try again.restore()
        XCTAssertEqual(s.places, start)
        XCTAssertTrue(again.movedItems.isEmpty)
    }

    private let drive = "status:drive::Item-0"

    func testAnIconDraggedWhileShowingGoesBackThere() throws {
        let s = FakeOrder(start)
        var c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["drive", "zoom"])
        c.iconsShown()
        s.places![drive] = 40
        try c.noteMoves()
        // Still chosen, so it returns to the hidden icons. The new place must outlive that and a relaunch.
        try c.arrange(hidden: ["drive", "zoom"])
        XCTAssertGreaterThan(s.places![drive]!, s.places![mark]!)
        c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["drive", "zoom"])
        try c.restore()
        XCTAssertEqual(s.places, start.merging([drive: 40]) { $1 })
    }

    func testNewNumbersFromMacOSAreNotAMove() throws {
        let s = FakeOrder(start), c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["drive"])
        c.iconsShown()
        for (item, place) in s.places! where place > 0 { s.places![item] = place + 7.5 }
        try c.noteMoves()
        // The mark is measured again while the hidden icon keeps its old number.
        s.places![mark] = 900
        c.iconsShown()
        try c.noteMoves()
        try c.restore()
        XCTAssertEqual(s.places![drive], 100)
        XCTAssertEqual(s.places![mark], 200)
    }

    func testMovingTheMarkIsNotAMoveOfAnIcon() throws {
        let s = FakeOrder(start), c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["drive"])
        c.iconsShown()
        s.places![mark] = s.places![drive]! + 10
        try c.noteMoves()
        try c.restore()
        XCTAssertEqual(s.places![drive], 100)
    }

    func testAMoveThatCantBeSavedIsNotForgotten() throws {
        let s = FakeOrder(start), c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["drive"])
        c.iconsShown()
        s.places![drive] = 40
        let folder = url.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        XCTAssertThrowsError(try c.noteMoves())
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        try c.noteMoves()
        try c.restore()
        XCTAssertEqual(s.places![drive], 40)
    }

    func testNothingCountsAsAMoveWhileHidden() throws {
        let s = FakeOrder(start), c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["drive"])
        c.iconsShown()
        try c.noteMoves()
        s.places![drive] = 347.5; s.places![mark] = 900
        try c.noteMoves()
        try c.restore()
        XCTAssertEqual(s.places, start)
    }

    func testADamagedRecordUsesTheOtherCopy() throws {
        let s = FakeOrder(start)
        try OrderController(store: s, journalURL: url).arrange(hidden: ["drive"])
        try Data("{".utf8).write(to: url)
        let c = OrderController(store: s, journalURL: url)
        XCTAssertFalse(c.lostRecord)
        try c.restore()
        XCTAssertEqual(s.places, start)
        try c.arrange(hidden: ["drive"])
        try Data("{".utf8).write(to: url)
        try Data("{".utf8).write(to: url.deletingPathExtension().appendingPathExtension("copy.json"))
        XCTAssertTrue(OrderController(store: s, journalURL: url).lostRecord)
        OrderController(store: s, journalURL: url).forgetLoss()
        XCTAssertFalse(OrderController(store: s, journalURL: url).lostRecord)
    }

    func testARecordFromAnEarlierVersionStillWorks() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"status:drive::Item-0":{"place":100,"put":340},"status:MenuHike::MenuHikeMark":{"place":200}}"#.utf8).write(to: url)
        let s = FakeOrder(start.merging([drive: 340, mark: 320]) { $1 }), c = OrderController(store: s, journalURL: url)
        XCTAssertFalse(c.lostRecord)
        try c.restore()
        XCTAssertEqual(s.places, start)
    }

    func testWithoutAccessNothingIsRecorded() {
        let c = OrderController(store: FakeOrder(nil), journalURL: url)
        XCTAssertThrowsError(try c.arrange(hidden: ["drive"])) { XCTAssertEqual($0 as? OrderError, .noAccess) }
        XCTAssertTrue(c.movedItems.isEmpty)
    }

    func testIconsDrawnByAHelperAreMoved() throws {
        let s = FakeOrder(start.merging(["status:eset.agent::Item-0": 150]) { $1 })
        // Earlier versions wrote an entry under the app's own name.
        try OrderController(store: s, journalURL: url).arrange(hidden: ["eset"])
        XCTAssertNotNil(s.places!["status:eset::Item-0"])
        let owners = ["eset": ["eset.agent"]], c = OrderController(store: s, journalURL: url)
        try c.arrange(hidden: ["eset"], owners: owners)
        XCTAssertEqual(s.bar.first, "status:eset.agent::Item-0")
        XCTAssertNil(s.places!["status:eset::Item-0"])
        try c.arrange(hidden: [], owners: owners)
        XCTAssertEqual(s.places!["status:eset.agent::Item-0"], 150)
    }

    func testOwnersAreReadFromTheList() throws {
        let list: [Any] = [["bundle": ["_0": "eset"]], ["isAllowed": true, "menuItemLocations": [["bundle": ["_0": "eset.agent"]]]],
                           ["bundle": ["_0": "istat"]], ["isAllowed": true, "menuItemLocations": [["adhocBinary": ["_0": ["relative": "file:///A/iStat%20Menus%20Menubar"]]], ["bundle": ["_0": "istat"]]]],
                           ["bundle": ["_0": "plain"]], ["isAllowed": true]]
        let data = try PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
        XCTAssertEqual(AppListCodec.apps(in: data)?.map(\.owners), [["eset.agent"], ["iStat Menus Menubar", "istat"], ["plain"]])
    }
}
