import XCTest

private final class FakeSpacing: SpacingStore {
    var own: Int?, everywhere: Int?, refuses = false
    init(own: Int? = nil, everywhere: Int? = nil) { self.own = own; self.everywhere = everywhere }
    func read() -> Int? { own ?? everywhere }
    func write(_ value: Int?) -> Bool { if refuses { return false }; own = value; return true }
}

final class SpacingTests: XCTestCase {
    func testTheStandardLeavesNothingBehind() {
        let s = FakeSpacing(own: 12)
        XCTAssertEqual(Spacing.current(s), 12)
        XCTAssertTrue(Spacing.set(Spacing.standard, in: s))
        XCTAssertNil(s.own)
        XCTAssertEqual(Spacing.current(s), Spacing.standard)
    }

    func testTheStandardCoversAValueSetEverywhere() {
        let s = FakeSpacing(own: 12, everywhere: 8)
        XCTAssertTrue(Spacing.set(Spacing.standard, in: s))
        XCTAssertEqual(Spacing.current(s), Spacing.standard)
    }

    func testARefusedWriteIsReported() {
        let s = FakeSpacing(own: 12); s.refuses = true
        XCTAssertFalse(Spacing.set(6, in: s))
        XCTAssertEqual(Spacing.current(s), 12)
    }

    func testStartTimeOfThisProcess() throws {
        let start = try XCTUnwrap(AppRelaunch.started(getpid()))
        XCTAssertLessThan(start, .now)
        XCTAssertGreaterThan(start, .now - 3600)
        XCTAssertNil(AppRelaunch.started(-5))
    }

    func testAppsThatGuardTheMacAreRecognised() throws {
        let files = FileManager.default, root = files.temporaryDirectory.appending(path: "mh-\(UUID())")
        defer { try? files.removeItem(at: root) }
        func make(_ path: String) throws { try files.createDirectory(at: root.appending(path: path), withIntermediateDirectories: true) }
        try make("Plain.app/Contents/PlugIns/Share.appex/Contents")
        try make("Antivirus.app/Contents/Helpers/Part.app/Contents/Library/SystemExtensions/x.systemextension")
        try make("VPN.app/Contents/PlugIns/Tunnel.appex/Contents")
        for (app, point) in [("Plain.app/Contents/PlugIns/Share.appex", "com.apple.share-services"), ("VPN.app/Contents/PlugIns/Tunnel.appex", "com.apple.networkextension.packet-tunnel")] {
            let info = ["NSExtension": ["NSExtensionPointIdentifier": point]] as NSDictionary
            try info.write(to: root.appending(path: app + "/Contents/Info.plist"))
        }
        XCTAssertFalse(AppRelaunch.guardsTheMac(root.appending(path: "Plain.app")))
        XCTAssertTrue(AppRelaunch.guardsTheMac(root.appending(path: "Antivirus.app")))
        XCTAssertTrue(AppRelaunch.guardsTheMac(root.appending(path: "VPN.app")))
    }
}
