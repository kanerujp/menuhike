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
        XCTAssertEqual(StatText.rate(400), "0 KB/s")
        XCTAssertEqual(StatText.rate(999_600), "1.0 MB/s")
        XCTAssertEqual(StatText.rate(12_340_000), "12.3 MB/s")
        XCTAssertEqual(StatText.rate(250_000_000), "250 MB/s")
    }
}
