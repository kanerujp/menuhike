import XCTest

private final class FakeSettings: SystemIconStore {
    var values: [SystemIcon: Int]
    var found: [String] = []
    func foundModules() -> [String] { found }
    var refuse = false
    init(_ v: [SystemIcon: Int]) { values = v }
    func read(_ icon: SystemIcon) -> Int? { values[icon] }
    func write(_ value: Int, for icon: SystemIcon) -> Bool { if refuse { return false }; values[icon] = value; return true }
}

final class SystemIconTests: XCTestCase {
    private var url: URL!
    private let both: Set<String> = [SystemIcon.bluetooth.id, SystemIcon.inputMenu.id]
    override func setUp() { url = FileManager.default.temporaryDirectory.appending(path: "mh-\(UUID())/system.json") }
    override func tearDown() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    func testComesBackWithTheEarlierValueEvenAfterACrash() throws {
        let s = FakeSettings([.bluetooth: 18, .inputMenu: 1])
        try SystemIconController(store: s, journalURL: url).apply(hiding: both)
        XCTAssertEqual(s.values, [.bluetooth: 8, .inputMenu: 0])
        let again = SystemIconController(store: s, journalURL: url)
        XCTAssertEqual(again.available(places: []).filter(\.isOff).count, 0)
        XCTAssertEqual(again.available(places: []).map(\.icon), [.bluetooth, .inputMenu])
        try again.apply(hiding: both)
        try again.apply(hiding: [])
        XCTAssertEqual(s.values, [.bluetooth: 18, .inputMenu: 1])
        XCTAssertTrue(again.journal.isEmpty)
    }

    func testAnIconThatIsOffOrUnknownIsLeftAlone() throws {
        let s = FakeSettings([.bluetooth: 8]), c = SystemIconController(store: s, journalURL: url)
        XCTAssertEqual(c.available(places: []).map(\.isOff), [true])
        try c.apply(hiding: both)
        try c.apply(hiding: [])
        XCTAssertEqual(s.values, [.bluetooth: 8])
    }

    func testASettingThatWasNeverMadeGoesBackToUnset() throws {
        let s = FakeSettings([.wifi: SystemIcon.unset, .battery: 18, .focus: 2]), c = SystemIconController(store: s, journalURL: url)
        XCTAssertEqual(c.available(places: []).map(\.icon), [.wifi, .battery, .focus])
        try c.apply(hiding: Set(SystemIcon.known.map(\.id)))
        XCTAssertEqual(s.values, [.wifi: 8, .battery: 8, .focus: 8])
        try SystemIconController(store: s, journalURL: url).apply(hiding: [])
        XCTAssertEqual(s.values, [.wifi: SystemIcon.unset, .battery: 18, .focus: 2])
    }

    func testShowsASwitchedOffIconForAWhile() throws {
        let s = FakeSettings([.sound: 8, .bluetooth: 2]), c = SystemIconController(store: s, journalURL: url)
        let chosen: Set<String> = [SystemIcon.sound.id, SystemIcon.bluetooth.id]
        for _ in 0..<2 {
            try c.apply(hiding: chosen)
            XCTAssertEqual(s.values, [.sound: 8, .bluetooth: 8])
            try c.apply(hiding: [], lending: [SystemIcon.sound.id])
            XCTAssertEqual(s.values, [.sound: 18, .bluetooth: 2])
            XCTAssertEqual(c.available(places: []).filter(\.isOff).map(\.icon), [.sound])
        }
        try SystemIconController(store: s, journalURL: url).apply(hiding: [])
        XCTAssertEqual(s.values, [.sound: 8, .bluetooth: 2])
    }

    func testAnIconNeverSeenIsNotOffered() {
        let c = SystemIconController(store: FakeSettings([.display: SystemIcon.unset, .hearing: SystemIcon.unset]), journalURL: url)
        XCTAssertEqual(c.available(places: ["module:Display"]).map(\.icon), [.display])
    }

    func testModuleNames() {
        XCTAssertEqual(SystemIcon.screenMirroring.place, "module:ScreenMirroring")
        XCTAssertEqual(SystemIcon.wifi.place, "module:WiFi")
        XCTAssertEqual(SystemIcon.airDrop.place, "module:AirDrop")
    }

    func testAChangeTheUserMadeMeanwhileStays() throws {
        let s = FakeSettings([.bluetooth: 2]), c = SystemIconController(store: s, journalURL: url)
        try c.apply(hiding: both)
        s.values[.bluetooth] = 18
        try c.apply(hiding: [])
        XCTAssertEqual(s.values, [.bluetooth: 18])
        XCTAssertTrue(c.journal.isEmpty)
    }

    func testAFailedReturnIsTriedAgain() throws {
        let s = FakeSettings([.bluetooth: 2]), c = SystemIconController(store: s, journalURL: url)
        try c.apply(hiding: both)
        s.refuse = true
        XCTAssertThrowsError(try c.apply(hiding: []))
        s.refuse = false
        try SystemIconController(store: s, journalURL: url).apply(hiding: [])
        XCTAssertEqual(s.values, [.bluetooth: 2])
    }

    func testADamagedRecordUsesTheOtherCopy() throws {
        let s = FakeSettings([.bluetooth: 18])
        try SystemIconController(store: s, journalURL: url).apply(hiding: both)
        try Data("{".utf8).write(to: url)
        try SystemIconController(store: s, journalURL: url).apply(hiding: [])
        XCTAssertEqual(s.values, [.bluetooth: 18])
        try SystemIconController(store: s, journalURL: url).apply(hiding: both)
        try Data("{".utf8).write(to: url)
        try Data("{".utf8).write(to: RecordFile<[String: Int]>(url: url).spare)
        let c = SystemIconController(store: s, journalURL: url)
        XCTAssertTrue(c.lostRecord)
        try c.apply(hiding: [])
        XCTAssertEqual(s.values, [.bluetooth: 8], "no value is made up")
    }

    func testAnIconFoundOnlyInTheSettingsIsListedHiddenAndPutBack() throws {
        let unknown = SystemIcon(module: "NewThing")
        let s = FakeSettings([.weather: 2, unknown: 18]); s.found = ["Weather", "NewThing"]
        let c = SystemIconController(store: s, journalURL: url)
        XCTAssertTrue(c.available(places: []).contains { $0.icon == unknown })
        try c.apply(hiding: [unknown.id, SystemIcon.weather.id])
        XCTAssertEqual(s.values, [.weather: 8, unknown: 8])
        s.found = []
        try SystemIconController(store: s, journalURL: url).apply(hiding: [])
        XCTAssertEqual(s.values, [.weather: 2, unknown: 18], "put back even when no longer found")
    }

    func testIDsOfKnownAndFoundIcons() {
        XCTAssertEqual(SystemIcon(id: "system:wifi"), .wifi)
        XCTAssertEqual(SystemIcon(module: "TimeMachine"), .timeMachine)
        XCTAssertEqual(SystemIcon(id: SystemIcon(module: "NewThing").id)?.place, "module:NewThing")
        XCTAssertNil(SystemIcon(id: "com.example.app"))
    }
}
