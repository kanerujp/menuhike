import XCTest

private final class FakeStore: AppListStore {
    var data: Data?
    var writes = 0
    var refuseWrites = false
    var onRead: ((FakeStore) -> Void)?
    init(_ apps: [(String, Bool)]) { data = FakeStore.encode(apps) }
    func read() -> Data? { let d = data; onRead?(self); return d }
    func write(_ d: Data) -> Bool { if refuseWrites { return false }; writes += 1; data = d; return true }
    var state: [String: Bool] { Dictionary(uniqueKeysWithValues: AppListCodec.apps(in: data!)!.map { ($0.id, $0.isAllowed) }) }

    static func encode(_ apps: [(String, Bool)]) -> Data {
        var list: [Any] = [["adhocBinary": ["_0": "x"]], ["isAllowed": true, "other": 7]]
        for (id, on) in apps {
            list.append(["bundle": ["_0": id]])
            list.append(["location": ["bundle": ["_0": id]], "menuItemLocations": [["bundle": ["_0": id]]], "isAllowed": on])
        }
        return try! PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
    }
}

final class HideControllerTests: XCTestCase {
    private var url: URL!
    override func setUp() { url = FileManager.default.temporaryDirectory.appending(path: "mh-\(UUID())/hidden.json") }
    override func tearDown() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    func testHideThenShowRestoresTheList() throws {
        let s = FakeStore([("a", true), ("b", true), ("off", false)]), start = s.data!
        let c = HideController(store: s, journalURL: url)
        try c.apply(hiding: ["a"])
        XCTAssertEqual(s.state, ["a": false, "b": true, "off": false])
        try c.apply(hiding: [])
        XCTAssertEqual(try list(s.data!), try list(start))
        XCTAssertTrue(c.journal.isEmpty)
    }

    func testNeverShowsAnAppTheUserTurnedOff() throws {
        let s = FakeStore([("a", true), ("off", false)])
        let c = HideController(store: s, journalURL: url)
        try c.apply(hiding: ["a", "off"])
        XCTAssertEqual(c.journal, ["a"])
        try c.apply(hiding: [])
        XCTAssertEqual(s.state, ["a": true, "off": false])
    }

    func testChangingTheSelectionOnlyMovesTheDifference() throws {
        let s = FakeStore([("a", true), ("b", true), ("c", true)])
        let c = HideController(store: s, journalURL: url)
        try c.apply(hiding: ["a", "b"])
        try c.apply(hiding: ["b", "c"])
        XCTAssertEqual(s.state, ["a": true, "b": false, "c": false])
        XCTAssertEqual(s.writes, 2)
        try c.apply(hiding: ["b", "c"])
        XCTAssertEqual(s.writes, 2, "nothing to change, nothing written")
    }

    func testRestoresAfterACrash() throws {
        let s = FakeStore([("a", true), ("b", true)])
        try HideController(store: s, journalURL: url).apply(hiding: ["a"])
        let reopened = HideController(store: s, journalURL: url)
        XCTAssertEqual(reopened.journal, ["a"])
        try reopened.apply(hiding: [])
        XCTAssertEqual(s.state, ["a": true, "b": true])
    }

    func testFailedWriteKeepsTheJournal() throws {
        let s = FakeStore([("a", true)])
        let c = HideController(store: s, journalURL: url)
        s.refuseWrites = true
        XCTAssertThrowsError(try c.apply(hiding: ["a"])) { XCTAssertEqual($0 as? HideError, .notApplied) }
        XCTAssertEqual(HideController(store: s, journalURL: url).journal, ["a"])
        s.refuseWrites = false
        try c.apply(hiding: [])
        XCTAssertEqual(s.state, ["a": true])
    }

    func testAnAppThatLeavesTheListIsShownWhenItComesBack() throws {
        let s = FakeStore([("a", true), ("b", true)])
        let c = HideController(store: s, journalURL: url)
        try c.apply(hiding: ["a", "b"])
        s.data = FakeStore.encode([("b", false)])
        try c.apply(hiding: [])
        XCTAssertEqual(c.journal, ["a"])
        s.data = FakeStore.encode([("a", false), ("b", true)])
        try HideController(store: s, journalURL: url).apply(hiding: [])
        XCTAssertEqual(s.state, ["a": true, "b": true])
    }

    private var lentURL: URL { url.deletingLastPathComponent().appending(path: "lent.json") }
    private func damage(_ files: URL...) throws { for file in files { try Data("[\"a".utf8).write(to: file) } }

    func testOneDamagedCopyOfARecordDoesNoHarm() throws {
        let s = FakeStore([("a", true), ("b", true), ("off", false)])
        var c = HideController(store: s, journalURL: url)
        try c.apply(hiding: ["a", "off"])
        try damage(url)
        c = HideController(store: s, journalURL: url)
        XCTAssertFalse(c.lostRecord)
        XCTAssertEqual(c.journal, ["a"])
        try c.apply(hiding: ["b"], lending: ["off"])
        XCTAssertEqual(s.state, ["a": true, "b": false, "off": true])
        try damage(RecordFile<[String]>(url: url).spare, lentURL)
        c = HideController(store: s, journalURL: url)
        XCTAssertFalse(c.lostRecord)
        try c.apply(hiding: [])
        XCTAssertEqual(s.state, ["a": true, "b": true, "off": false])
    }

    func testALostRecordIsReportedAndNothingIsGuessed() throws {
        let s = FakeStore([("a", true), ("off", false)])
        try HideController(store: s, journalURL: url).apply(hiding: ["a", "off"])
        let spare = RecordFile<[String]>(url: url).spare
        try damage(url, spare)
        let c = HideController(store: s, journalURL: url)
        XCTAssertTrue(c.lostRecord)
        try c.apply(hiding: [])
        XCTAssertEqual(s.state, ["a": false, "off": false])
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.appendingPathExtension("damaged").path))
        XCTAssertTrue(HideController(store: s, journalURL: url).lostRecord, "until the user has been told")
        HideController(store: s, journalURL: url).forgetLoss()
        XCTAssertFalse(HideController(store: s, journalURL: url).lostRecord)
    }

    func testEndingBetweenTheTwoCopiesLeavesThemInStep() throws {
        let s = FakeStore([("a", true)])
        try HideController(store: s, journalURL: url).apply(hiding: ["a"])
        // Showing it got as far as the spare copy: the switch is back on, the main copy still says it is ours.
        try HideController(store: s, journalURL: url).apply(hiding: [])
        try Data(#"["a"]"#.utf8).write(to: url)
        var c = HideController(store: s, journalURL: url)
        XCTAssertTrue(c.journal.isEmpty, "the spare copy is the newer one")
        try c.apply(hiding: ["a"])
        try damage(url)
        c = HideController(store: s, journalURL: url)
        XCTAssertFalse(c.lostRecord)
        try c.apply(hiding: [])
        XCTAssertEqual(s.state, ["a": true])
    }

    func testNoRecordAtAllIsNotALoss() {
        XCTAssertFalse(HideController(store: FakeStore([("a", false)]), journalURL: url).lostRecord)
    }

    func testAnAppAnotherProgramSwitchesOffMeanwhileIsNotOurs() throws {
        let s = FakeStore([("a", true), ("b", true)]), c = HideController(store: s, journalURL: url)
        var once = true
        s.onRead = { if once { once = false; $0.data = FakeStore.encode([("a", false), ("b", true)]) } }
        try c.apply(hiding: ["a"])
        XCTAssertTrue(c.journal.isEmpty)
        try c.apply(hiding: [])
        XCTAssertEqual(s.state, ["a": false, "b": true])
    }

    func testAnAppAnotherProgramSwitchesOnMeanwhileStaysOn() throws {
        let s = FakeStore([("off", false)]), c = HideController(store: s, journalURL: url)
        var once = true
        s.onRead = { if once { once = false; $0.data = FakeStore.encode([("off", true)]) } }
        try c.apply(hiding: [], lending: ["off"])
        try c.apply(hiding: [])
        XCTAssertEqual(s.state, ["off": true])
    }

    func testEndingBetweenTheRecordAndTheSettingIsHarmless() throws {
        let s = FakeStore([("a", true), ("off", false)])
        s.refuseWrites = true
        XCTAssertThrowsError(try HideController(store: s, journalURL: url).apply(hiding: ["a"]))
        XCTAssertThrowsError(try HideController(store: s, journalURL: url).apply(hiding: [], lending: ["off"]))
        s.refuseWrites = false
        try HideController(store: s, journalURL: url).apply(hiding: [])
        XCTAssertEqual(s.state, ["a": true, "off": false])
    }

    func testLendsAnAppTheUserTurnedOffAndPutsItBack() throws {
        let s = FakeStore([("a", true), ("off", false), ("other", false)])
        let c = HideController(store: s, journalURL: url), chosen: Set<String> = ["a", "off"]
        try c.apply(hiding: chosen)
        XCTAssertEqual(s.state, ["a": false, "off": false, "other": false])
        for _ in 0..<2 {
            try c.apply(hiding: [], lending: ["off"])
            XCTAssertEqual(s.state, ["a": true, "off": true, "other": false])
            try c.apply(hiding: chosen)
            XCTAssertEqual(s.state, ["a": false, "off": false, "other": false])
            XCTAssertEqual(c.journal, ["a"], "the app that was off must not be switched on later")
        }
        try c.apply(hiding: [])
        XCTAssertEqual(s.state, ["a": true, "off": false, "other": false])
        XCTAssertFalse(c.hasChangedSomething)
    }

    func testALentAppGoesBackToOffAfterACrash() throws {
        let s = FakeStore([("a", true), ("off", false)])
        let c = HideController(store: s, journalURL: url)
        try c.apply(hiding: ["a", "off"])
        try c.apply(hiding: [], lending: ["off"])
        let reopened = HideController(store: s, journalURL: url)
        XCTAssertTrue(reopened.hasChangedSomething)
        try reopened.apply(hiding: [])
        XCTAssertEqual(s.state, ["a": true, "off": false])
        XCTAssertFalse(reopened.hasChangedSomething)
    }

    func testKeepsAChangeMadeByAnotherProgramMeanwhile() throws {
        let s = FakeStore([("a", true), ("b", true)])
        let c = HideController(store: s, journalURL: url)
        var once = true
        s.onRead = { if once { once = false; $0.data = FakeStore.encode([("a", true), ("b", false)]) } }
        try c.apply(hiding: ["a"])
        XCTAssertEqual(s.state, ["a": false, "b": false])
        XCTAssertEqual(c.journal, ["a"])
    }

    func testUnreadableOrUnknownListIsNeverWritten() {
        let s = FakeStore([("a", true)])
        let c = HideController(store: s, journalURL: url)
        s.data = nil
        XCTAssertThrowsError(try c.apply(hiding: ["a"])) { XCTAssertEqual($0 as? HideError, .noAccess) }
        s.data = Data("not a list".utf8)
        XCTAssertThrowsError(try c.apply(hiding: ["a"])) { XCTAssertEqual($0 as? HideError, .unknownFormat) }
        XCTAssertEqual(s.writes, 0)
    }

    private func list(_ d: Data) throws -> NSArray {
        try XCTUnwrap(try PropertyListSerialization.propertyList(from: d, format: nil) as? NSArray)
    }
}
