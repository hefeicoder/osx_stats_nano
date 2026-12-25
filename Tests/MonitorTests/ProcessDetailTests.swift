import XCTest
@testable import OSXStatsNano

final class ProcessDetailTests: XCTestCase {
    private typealias Client = GPUProcessMonitor.Client

    func testGPUCombinesDriverCountersAndParsesOwnerOnce() throws {
        let client = try XCTUnwrap(GPUProcessMonitor.parse(owner: "pid 41, App, Helper", usage: [
            ["accumulatedGPUTime": 80], ["accumulatedGPUTime": 20], ["API": "Metal"]
        ]))
        XCTAssertEqual(client.pid, 41)
        XCTAssertEqual(client.name, "App, Helper")
        XCTAssertEqual(client.nanoseconds, 100)
        XCTAssertNil(GPUProcessMonitor.parse(owner: "pid 41, App", usage: [["API": "Metal"]]))
        XCTAssertNil(GPUProcessMonitor.parse(owner: "unknown", usage: [["accumulatedGPUTime": 8]]))
    }

    func testGPUDifferencesStableClientsBeforeCombiningTheirProcess() throws {
        var monitor = GPUProcessMonitor()
        let a = Client(pid: 11, name: "Render", nanoseconds: 100)
        let b = Client(pid: 22, name: "Editor", nanoseconds: 10)
        XCTAssertNil(monitor.update(at: 50, clients: [1: a, 2: a, 3: b, 4: a, 5: a]))
        let current: [UInt64: Client] = [
            1: Client(pid: 11, name: "Render", nanoseconds: 150),
            2: Client(pid: 11, name: "Render", nanoseconds: 125),
            3: Client(pid: 22, name: "Editor", nanoseconds: 30),
            4: Client(pid: 11, name: "Render", nanoseconds: 1), // Counter reset
            5: Client(pid: 33, name: "Other", nanoseconds: 900), // Owner changed
            6: Client(pid: 22, name: "Editor", nanoseconds: 400) // New queue
        ]
        let rows = try XCTUnwrap(monitor.update(at: 250, clients: current))
        XCTAssertEqual(rows.map(\.pid), [11, 22])
        XCTAssertEqual(rows.map(\.value), [37.5, 10])
        XCTAssertEqual(monitor.update(at: 450, clients: current)?.count, 0)
        XCTAssertNil(monitor.update(at: 650, clients: nil))
        XCTAssertNil(monitor.update(at: 850, clients: current))
    }

    func testNetworkRanksEachDirectionByRateAndKeepsProcessNames() throws {
        let frame = """
        ,bytes_in,bytes_out,
        media.codec, Helper.123,10,80,
        Source.22,200,0,
        Sink.44,0,200,
        Idle.99,0,0,
        invalid,10,20,
        """
        let down = try XCTUnwrap(NetworkProcessMonitor.rank(frame, download: true, seconds: 2))
        XCTAssertEqual(down.map(\.pid), [22, 123])
        XCTAssertEqual(down.map(\.value), [100, 5])
        XCTAssertEqual(down.last?.name, "media.codec, Helper")
        let up = try XCTUnwrap(NetworkProcessMonitor.rank(frame, download: false, seconds: 2))
        XCTAssertEqual(up.map(\.pid), [44, 123])
        XCTAssertEqual(up.map(\.value), [100, 40])
        XCTAssertNil(NetworkProcessMonitor.rank(frame, download: true, seconds: 0))
        XCTAssertNil(NetworkProcessMonitor.rank("invalid header", download: false, seconds: 2))
        XCTAssertEqual(NetworkProcessMonitor.rank(",bytes_in,bytes_out,", download: false, seconds: 2)?.count, 0)
    }

    func testNetworkUsesSummaryModeAndKeepsStandardInputOpen() throws {
        let task = NetworkProcessMonitor.makeTask()
        XCTAssertTrue(task.standardInput is Pipe, "EOF makes nettop busy-poll")
        let args = try XCTUnwrap(task.arguments)
        XCTAssertTrue(args.contains("-P"))
        XCTAssertTrue(args.contains("-d"))
        XCTAssertTrue(args.contains("external"))
        XCTAssertTrue(args.contains("bytes_in,bytes_out"))
    }

    func testDetailsLimitAndTieBreak() {
        let readings = (1...8).map { ProcessReading(pid: pid_t($0), name: "App", value: 5) }
        XCTAssertEqual(ProcessReading.top(readings.reversed()).map(\.pid), [1, 2, 3, 4, 5])
    }
}
