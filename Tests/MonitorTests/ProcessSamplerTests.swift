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
        let rows = ProcessSampler.ranked(.cpu, first: prior, elapsed: 200) { pid in
            current.first { $0.pid == pid }
        }
        XCTAssertEqual(rows.map(\.pid), [2, 1])
        XCTAssertEqual(rows.map(\.value), [170, 15])
        XCTAssertTrue(ProcessSampler.ranked(.cpu, first: prior, elapsed: 0).isEmpty)
    }

    func testMemoryRanksFiveFromOneSnapshotAndBreaksTiesByPID() {
        let rows = [100, 500, 0, 300, 500, 50, 250, 400].enumerated().map {
            Sample(pid: Int32($0.offset + 1), start: 1, cpu: 0, memory: UInt64($0.element))
        }
        let top = ProcessSampler.ranked(.memory, first: rows.reversed()) { _ in
            XCTFail("Memory should never sample twice")
            return nil
        }
        XCTAssertEqual(top.map(\.pid), [2, 5, 8, 4, 7])
        XCTAssertEqual(top.map(\.value), [500, 500, 400, 300, 250])
    }
}
