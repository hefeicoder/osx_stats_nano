import XCTest
@testable import OSXStatsNano

final class StatsPollerTests: XCTestCase {

    func testOnlyEnabledMonitorsDetermineTimerAndValues() {
        var config = fastConfig
        config.showCPU = false
        config.showGPU = false
        config.showNetwork = false
        config.memoryInterval = 6
        let poller = StatsPoller(config: config)
        let received = expectation(description: "memory-only sample")
        poller.onUpdate = { snapshot in
            XCTAssertGreaterThan(snapshot.memory.totalBytes, 0)
            XCTAssertEqual(snapshot.gpu, -1)
            XCTAssertEqual(snapshot.cpu, 0)
            XCTAssertEqual(snapshot.network.bytesInPerSec, 0)
            received.fulfill()
        }
        poller.start()
        defer { poller.stop() }
        waitForExpectations(timeout: 3)

        config.showMemory = false
        XCTAssertEqual(PollSchedule(config: config, start: .now()).next, .distantFuture)
    }

    func testHiddenFastChannelDoesNotRoundUpVisibleIntervals() {
        var config = AppConfig()
        config.showCPU = false
        config.cpuInterval = 1
        config.showNetwork = false
        config.memoryInterval = 2
        config.gpuInterval = 3
        let start = DispatchTime.now()
        var schedule = PollSchedule(config: config, start: start)
        var memory: [Int] = []
        var gpu: [Int] = []
        for second in [0, 2, 3, 4, 6, 8, 9, 10, 12] {
            let now = start + .seconds(second)
            XCTAssertEqual(schedule.next, now)
            XCTAssertFalse(schedule.cpu.takeIfDue(at: now))
            XCTAssertFalse(schedule.network.takeIfDue(at: now))
            if schedule.memory.takeIfDue(at: now) { memory.append(second) }
            if schedule.gpu.takeIfDue(at: now) { gpu.append(second) }
        }
        XCTAssertEqual(memory, [0, 2, 4, 6, 8, 10, 12])
        XCTAssertEqual(gpu, [0, 3, 6, 9, 12])
    }

    func testFractionalDeadlineSurvivesJitterAndSkipsMissedReads() {
        let start = DispatchTime.now()
        var channel = PollSchedule.Channel(0.5, enabled: true, start: start)
        XCTAssertTrue(channel.takeIfDue(at: start))
        XCTAssertFalse(channel.takeIfDue(at: start + .milliseconds(499)))
        XCTAssertTrue(channel.takeIfDue(at: start + .milliseconds(510)))
        XCTAssertEqual(channel.next, start + .seconds(1))
        let delayed = start + .seconds(30)
        XCTAssertTrue(channel.takeIfDue(at: delayed))
        XCTAssertFalse(channel.takeIfDue(at: delayed))
        XCTAssertEqual(channel.next, delayed + .milliseconds(500))
    }

    // Config with minimum intervals so tests don't wait 2s per tick
    private var fastConfig: AppConfig {
        var c = AppConfig()
        c.cpuInterval = 0.5
        c.memoryInterval = 0.5
        c.gpuInterval = 1.0
        c.networkInterval = 0.5
        return c
    }

    func testOnUpdateCalledAfterStart() {
        let poller = StatsPoller(config: fastConfig)
        let expectation = expectation(description: "onUpdate fired")
        expectation.assertForOverFulfill = false

        poller.onUpdate = { _ in expectation.fulfill() }
        poller.start()
        defer { poller.stop() }

        waitForExpectations(timeout: 3)
    }

    func testOnUpdateReceivesValidSnapshot() {
        let poller = StatsPoller(config: fastConfig)
        let expectation = expectation(description: "valid snapshot received")

        poller.onUpdate = { snapshot in
            XCTAssertGreaterThanOrEqual(snapshot.cpu, 0.0)
            XCTAssertLessThanOrEqual(snapshot.cpu, 100.0)
            XCTAssertGreaterThan(snapshot.memory.totalBytes, 0)
            XCTAssertGreaterThanOrEqual(snapshot.memory.usedBytes, 0)
            expectation.fulfill()
        }
        poller.start()
        defer { poller.stop() }

        waitForExpectations(timeout: 3)
    }

    func testStopPreventsOnUpdateFromFiring() {
        let poller = StatsPoller(config: fastConfig)
        // Let it fire at least once, then stop and verify it goes quiet
        let firstFire = expectation(description: "first update")
        firstFire.assertForOverFulfill = false

        poller.onUpdate = { _ in firstFire.fulfill() }
        poller.start()
        waitForExpectations(timeout: 3)

        poller.stop()

        // Pump the main run loop so incorrectly queued callbacks can actually fire.
        let unexpected = expectation(description: "update after stop")
        unexpected.isInverted = true
        poller.onUpdate = { _ in unexpected.fulfill() }
        waitForExpectations(timeout: 1.5)
    }

    func testStopBeforeStartDoesNotCrash() {
        let poller = StatsPoller(config: fastConfig)
        poller.stop() // should be a no-op
    }

    func testStartIsIdempotent() {
        let poller = StatsPoller(config: fastConfig)
        let expectation = expectation(description: "update fires after double start")
        expectation.assertForOverFulfill = false

        poller.onUpdate = { _ in expectation.fulfill() }
        poller.start()
        poller.start() // second start should cancel the first and restart cleanly
        defer { poller.stop() }

        waitForExpectations(timeout: 3)
    }

    func testRestartFiresAfterStopAndStart() {
        let poller = StatsPoller(config: fastConfig)

        // First run
        let first = expectation(description: "first run update")
        first.assertForOverFulfill = false
        poller.onUpdate = { _ in first.fulfill() }
        poller.start()
        waitForExpectations(timeout: 3)

        poller.stop()

        // Second run — simulates wake-from-sleep restart
        let second = expectation(description: "second run update")
        second.assertForOverFulfill = false
        poller.onUpdate = { _ in second.fulfill() }
        poller.start()
        defer { poller.stop() }

        waitForExpectations(timeout: 3)
    }
}
