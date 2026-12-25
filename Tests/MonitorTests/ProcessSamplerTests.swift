import Darwin
import XCTest
@testable import OSXStatsNano

final class ProcessSamplerTests: XCTestCase {
    private typealias Sample = ProcessSampler.Sample

    func testCPUUsesDeltasAllowsMultipleCoresAndRejectsInvalidPairs() {
        let prior = (1...5).map { Sample(pid: Int32($0), start: 1, cpu: 100, memory: 0) }
        let current = [
            Sample(pid: 1, start: 1, cpu: 130, memory: 0),
            Sample(pid: 2, start: 1, cpu: 440, memory: 0),
            Sample(pid: 3, start: 1, cpu: 90, memory: 0),   // Reset counter
            Sample(pid: 4, start: 2, cpu: 800, memory: 0),  // Reused PID
            Sample(pid: 6, start: 1, cpu: 900, memory: 0)   // No baseline
        ]
        let previous = Dictionary(uniqueKeysWithValues: prior.map { ($0.pid, $0) })
        let rows = ProcessSampler.ranked(.cpu, current: current, previous: previous, elapsed: 200)
        XCTAssertEqual(rows.map(\.pid), [2, 1])
        XCTAssertEqual(rows.map(\.value), [170, 15])
        XCTAssertTrue(ProcessSampler.ranked(.cpu, current: current, previous: previous, elapsed: 0).isEmpty)
    }

    func testCPUIncludesOwnProcessAtItsMeasuredRank() {
        let own = getpid()
        let prior = (0...5).map { Sample(pid: own + $0, start: 1, cpu: 0, memory: 0) }
        let previous = Dictionary(uniqueKeysWithValues: prior.map { ($0.pid, $0) })
        let current = prior.map { sample in
            let ticks: UInt64 = sample.pid == own ? 86 : UInt64(sample.pid - own) * 20
            return Sample(pid: sample.pid, start: 1, cpu: ticks, memory: 0)
        }
        let top = ProcessSampler.ranked(.cpu, current: current, previous: previous, elapsed: 1_000)
        XCTAssertEqual(top.map(\.pid), [own + 5, own, own + 4, own + 3, own + 2])
        XCTAssertEqual(top.map(\.value), [10, 8.6, 8, 6, 4])
    }

    func testMemoryRanksFiveFromOneSnapshotAndBreaksTiesByPID() {
        let rows = [100, 500, 0, 300, 500, 50, 250, 400].enumerated().map {
            Sample(pid: Int32($0.offset + 1), start: 1, cpu: 0, memory: UInt64($0.element))
        }
        let top = ProcessSampler.ranked(.memory, current: rows.reversed())
        XCTAssertEqual(top.map(\.pid), [2, 5, 8, 4, 7])
        XCTAssertEqual(top.map(\.value), [500, 500, 400, 300, 250])
    }

    func testCPUUsesConsecutiveScansAndIncludesNewProcessesAfterOneInterval() {
        let sampler = ProcessSampler()
        let updated = expectation(description: "Two CPU updates")
        updated.expectedFulfillmentCount = 2
        var scans = 0
        var rankings = [[pid_t]]()
        sampler.start(.cpu, interval: .milliseconds(80), read: {
            scans += 1
            switch scans {
            case 1:
                return [Sample(pid: 1, start: 1, cpu: 10, memory: 0)]
            case 2:
                return [Sample(pid: 1, start: 1, cpu: 30, memory: 0),
                        Sample(pid: 2, start: 2, cpu: 100, memory: 0)]
            default:
                return [Sample(pid: 1, start: 1, cpu: 30, memory: 0),
                        Sample(pid: 2, start: 2, cpu: 110, memory: 0)]
            }
        }) { rows in
            guard rankings.count < 2 else { return }
            rankings.append(rows?.map(\.pid) ?? [])
            updated.fulfill()
        }
        withExtendedLifetime(sampler) { wait(for: [updated], timeout: 3) }
        XCTAssertEqual(rankings, [[1], [2]])
    }
}
