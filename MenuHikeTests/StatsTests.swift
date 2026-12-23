import XCTest

final class StatsTests: XCTestCase {
    func testCPUUsage() {
        let a = SystemStats.CPUTicks(busy: 100, total: 1000)
        XCTAssertEqual(SystemStats.cpuUsage(from: a, to: .init(busy: 130, total: 1100)), 0.3)
        XCTAssertNil(SystemStats.cpuUsage(from: a, to: a))
        XCTAssertNil(SystemStats.cpuUsage(from: a, to: .init(busy: 5, total: 20)), "counter wrapped")
    }

    func testReadingsAreInRange() throws {
        XCTAssert((0.01...1).contains(try XCTUnwrap(SystemStats.memoryUsage())))
        XCTAssert((0...1).contains(try XCTUnwrap(SystemStats.memoryPressure())))
        XCTAssert((0...1).contains(try XCTUnwrap(SystemStats.gpuUsage())))
        XCTAssertNotNil(SystemStats.cpuTicks())
        XCTAssertGreaterThan(try XCTUnwrap(SystemStats.interfaceTraffic()).sent, 0)
    }

    /// Not every Mac gives a value, but one that does has to be believable.
    @MainActor func testTemperature() throws {
        XCTAssertNil(CPUTemperature.average([0, -1.4, .nan, 400]))
        XCTAssertEqual(CPUTemperature.average([0, 42, 38, 400]), 40)
        XCTAssertTrue(CPUTemperature.isCore(CPUTemperature.code("Tp0Y")))
        XCTAssertFalse(CPUTemperature.isCore(CPUTemperature.code("Tg0D")))
        let sensors = try XCTUnwrap(CPUTemperature.shared, "no temperature on this Mac")
        XCTAssert((15...115).contains(try XCTUnwrap(sensors.read())))
        XCTAssertNotNil(TestedChip.current)
    }

    func testDeadReceiveCounter() {
        XCTAssertTrue(SystemStats.receiveCounterLooksDead(.init(received: 521, sent: 116_000_000)))
        XCTAssertFalse(SystemStats.receiveCounterLooksDead(.init(received: 0, sent: 5000)), "just started up")
        XCTAssertFalse(SystemStats.receiveCounterLooksDead(.init(received: 3_000_000, sent: 116_000_000)))
    }

    func testTallyIgnoresWhatCameBefore() {
        var t = ReceivedTally<Int>()
        t.update(1, received: 1000)
        XCTAssertEqual(t.total, 0)
        t.isCounting = true
        t.update(1, received: 1500)
        t.update(2, received: 70)
        t.update(1, received: 1400)
        t.update(1, received: 1600)
        XCTAssertEqual(t.total, 670, "new connections count in full, a lower count never does")
        t.closed(2)
        XCTAssertEqual(t.openCount, 1)
        XCTAssertEqual(t.total, 670)
    }

    func testText() {
        XCTAssertEqual(StatText.percent(0.294), "29%")
        XCTAssertEqual(StatText.percent(nil), "–")
        XCTAssertEqual([44.6, 104, nil, .nan].map(StatText.degrees), ["45°", "104°", "–", "–"])
        XCTAssertEqual(StatText.rate(400), "0 KB/s")
        XCTAssertEqual([0, 640e6, 1_073_741_824, 8.3e9].map(StatText.bytes), ["0 MB", "610 MB", "1.0 GB", "7.7 GB"])
        XCTAssertEqual(StatText.rate(999_600), "1.0 MB/s")
        XCTAssertEqual(StatText.rate(12_340_000), "12.3 MB/s")
        XCTAssertEqual(StatText.rate(250_000_000), "250 MB/s")
    }

    func testHelpersCountAsTheirApp() {
        XCTAssertEqual(ProcessUsage.owner(of: "/Applications/A.app/Contents/Frameworks/B.app/Contents/MacOS/B"), "/Applications/A.app")
        XCTAssertEqual(ProcessUsage.owner(of: "/usr/bin/tool"), "/usr/bin/tool")
        let old: [pid_t: ProcessUsage.Sample] = [1: .init(cpuSeconds: 1, memory: 10, owner: "a"), 2: .init(cpuSeconds: 5, memory: 1, owner: "a"), 3: .init(cpuSeconds: 9, memory: 1, owner: "b")]
        let new: [pid_t: ProcessUsage.Sample] = [1: .init(cpuSeconds: 2, memory: 10, owner: "a"), 2: .init(cpuSeconds: 6, memory: 20, owner: "a"), 3: .init(cpuSeconds: 0, memory: 7, owner: "b")]
        let apps = ProcessUsage.apps(from: old, to: new, seconds: 2, cores: 4).sorted { $0.path < $1.path }
        XCTAssertEqual(apps, [.init(path: "a", cpu: 0.25, memory: 30), .init(path: "b", cpu: 0, memory: 7)])
        XCTAssertNil(ProcessUsage.apps(from: nil, to: new, seconds: 0, cores: 4)[0].cpu)
    }

    func testOwnProcessIsSeen() throws {
        let me = try XCTUnwrap(ProcessUsage.sample()[getpid()])
        XCTAssertGreaterThan(me.memory, 1_000_000)
        XCTAssertEqual(me.cpuSeconds, Double(clock()) / Double(CLOCKS_PER_SEC), accuracy: 0.5)
    }

    func testMemoryPartsAddUp() throws {
        let m = try XCTUnwrap(SystemStats.memory())
        XCTAssertEqual(m.used / m.total, try XCTUnwrap(SystemStats.memoryUsage()), accuracy: 0.02)
        XCTAssertNotNil(SystemStats.swapUsed())
    }

    func testPanelStaysUnderTheMenuBar() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), size = CGSize(width: 328, height: 450)
        func place(_ x: CGFloat) -> PanelPlacement.Place { PanelPlacement.place(size: size, anchorX: x, barBottom: 949, screen: screen, margin: 24, arrowInset: 26) }
        XCTAssertEqual(place(800), .init(frame: CGRect(x: 636, y: 499, width: 328, height: 450), arrowX: 164))
        let edge = place(1500)
        XCTAssertEqual(edge.frame.maxX - 24, 1504, "the card keeps 8 pt from the edge")
        XCTAssertEqual(edge.arrowX, 278)
        XCTAssertEqual(place(5).frame.minX + 24, 8)
        XCTAssertEqual(place(800).frame.maxY, 949)
    }

    func testPanelAnchor() {
        let item = CGRect(x: 1000, y: 950, width: 40, height: 24)
        XCTAssertEqual(PanelPlacement.anchorX(item: item, pointer: CGPoint(x: 1010, y: 960), clicked: true), 1020)
        XCTAssertEqual(PanelPlacement.anchorX(item: item, pointer: CGPoint(x: 700, y: 960), clicked: true), 700, "frame and pointer disagree")
        XCTAssertEqual(PanelPlacement.anchorX(item: item, pointer: CGPoint(x: 700, y: 960), clicked: false), 1020, "opened without the mouse")
        XCTAssertEqual(PanelPlacement.anchorX(item: nil, pointer: CGPoint(x: 700, y: 960), clicked: false), 700)
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        XCTAssertEqual(PanelPlacement.barBottom(screen: screen, visible: CGRect(x: 0, y: 60, width: 1512, height: 889), barHeight: 24), 949)
        XCTAssertEqual(PanelPlacement.barBottom(screen: screen, visible: screen, barHeight: 33), 949, "auto-hiding bar")
    }

    func testRateScale() {
        XCTAssertEqual(RateScale(peak: 0).labels, ["20", "15", "10", "5", "0"])
        XCTAssertEqual(RateScale(peak: 390_000).labels, ["400", "300", "200", "100", "0"])
        XCTAssertEqual(RateScale(peak: 2_600_000).labels, ["4", "3", "2", "1", "0"])
        XCTAssertEqual(RateScale(peak: 2_600_000).unit, "MB/s")
        for peak in stride(from: 1000.0, to: 90_000_000, by: 777_777) { XCTAssertGreaterThanOrEqual(RateScale(peak: peak).top * 1.001, peak) }
    }

    func testLocalAddress() {
        let found = [(name: "utun4", address: "10.8.0.2"), (name: "en5", address: "169.254.3.3"), (name: "en1", address: "10.0.0.5"), (name: "en0", address: "192.168.1.10")]
        XCTAssertEqual(NetworkAddress.choose(found, primary: "en0"), "192.168.1.10")
        XCTAssertEqual(NetworkAddress.choose(found, primary: "utun4"), "10.0.0.5", "a VPN doesn't replace the local address")
        XCTAssertNil(NetworkAddress.choose([], primary: nil))
    }

    func testExternalAddressReply() {
        func read(_ s: String) -> ExternalAddress? { ExternalAddress(response: Data(s.utf8)) }
        let chunked = read("HTTP/1.1 200 OK\r\nNel: {\"max_age\":604800}\r\nTransfer-Encoding: chunked\r\n\r\n26\r\n{\"ip\":\"203.0.113.10\",\"country\":\"JP\"}\r\n0\r\n\r\n")
        XCTAssertEqual(chunked?.address, "203.0.113.10")
        XCTAssertEqual(chunked?.country, "JP")
        XCTAssertNil(read("{\"ip\":\"<b>hello</b>\",\"country\":\"JP\"}"))
        XCTAssertNil(read("{\"ip\":\"203.0.113.10\",\"country\":\"Japan\"}")?.country)
        XCTAssertNil(read("not found"))
    }

    @MainActor func testExternalAddressIsAskedForSparingly() async {
        var asked = 0
        let answer = ExternalAddress(response: Data("{\"ip\":\"203.0.113.10\"}".utf8))
        let cache = ExternalAddressCache { asked += 1; return answer }, start = Date.now
        func refresh(_ network: String, _ seconds: Double) async {
            cache.refresh(network: network, at: start + seconds)
            for _ in 0..<20 { await Task.yield() }
        }
        await refresh("a", 0); await refresh("a", 2); await refresh("a", 290)
        XCTAssertEqual(asked, 1); XCTAssertEqual(cache.value, answer)
        await refresh("a", 301); XCTAssertEqual(asked, 2)
        await refresh("b", 302); XCTAssertEqual(asked, 3, "a new network asks at once")
    }
}
