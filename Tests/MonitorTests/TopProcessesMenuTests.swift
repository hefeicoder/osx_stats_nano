import AppKit
import XCTest
@testable import OSXStatsNano

@MainActor
final class TopProcessesMenuTests: XCTestCase {
    func testOnlyCPUAndMemoryHaveSubmenusAndParentUpdatesKeepThem() throws {
        _ = NSApplication.shared
        let parent = NSMenu()
        let builder = StatsMenuBuilder(config: AppConfig())
        builder.buildMenu(parent)
        let submenus = parent.items.compactMap(\.submenu)
        XCTAssertEqual(submenus.map(\.title), ["Top CPU processes", "Top memory processes"])
        builder.update(snapshot: .empty)
        XCTAssertEqual(parent.items.compactMap(\.submenu), submenus)
        XCTAssertTrue(submenus.allSatisfy { $0.numberOfItems == 0 })

        var config = AppConfig()
        config.showCPU = false
        config.showMemory = false
        StatsMenuBuilder(config: config).buildMenu(parent)
        XCTAssertTrue(parent.items.compactMap(\.submenu).isEmpty)
    }

    func testValidationDoesNotSampleAndClosingCancels() {
        _ = NSApplication.shared
        var opens = 0
        weak var pending: ProcessSampler?
        let started = expectation(description: "First snapshot")
        let unexpected = expectation(description: "No results after close")
        unexpected.isInverted = true
        let menu = TopProcessesMenu(.cpu) { sampler, metric, done in
            XCTAssertEqual(metric, .cpu)
            opens += 1
            pending = sampler
            sampler.start(metric, read: {
                started.fulfill()
                return []
            }) { rows in
                unexpected.fulfill()
                done(rows)
            }
        }
        menu.menuNeedsUpdate(menu)
        menu.menuNeedsUpdate(menu)
        XCTAssertEqual(opens, 0)
        menu.menuWillOpen(menu)
        menu.menuWillOpen(menu)
        wait(for: [started], timeout: 2)
        XCTAssertEqual(opens, 1)
        XCTAssertNotNil(pending)
        menu.menuDidClose(menu)
        XCTAssertNil(pending)
        wait(for: [unexpected], timeout: 0.65)
        XCTAssertEqual(menu.item(at: 1)?.title, "Measuring CPU…")
    }

    func testLiveMenuShowsResultsDuringEventTrackingAndResetsOnReopen() throws {
        _ = NSApplication.shared
        let menu = TopProcessesMenu(.memory) { request, metric, done in
            XCTAssertEqual(metric, .memory)
            let results = [
                ProcessReading(pid: 42, name: "Safari", value: 1.5 * 1_073_741_824),
                ProcessReading(pid: 43, name: String(repeating: "Long name ", count: 6), value: 256 * 1_048_576)
            ]
            request.start(metric, read: { [] }) { _ in done(results) }
        }
        menu.menuNeedsUpdate(menu)
        let original = menu.items
        XCTAssertEqual(original.count, 6) // Heading and five fixed rows
        menu.menuWillOpen(menu)
        trackUntil { menu.item(at: 1)?.title.contains("Safari") == true }
        XCTAssertEqual(menu.items, original)
        XCTAssertEqual(menu.item(at: 1)?.title, "Safari\t1.50 GiB")
        XCTAssertEqual(menu.item(at: 1)?.toolTip, "Safari · PID 42")
        XCTAssertTrue(menu.item(at: 2)?.title.hasSuffix("…\t256 MiB") == true)
        XCTAssertEqual(menu.item(at: 3)?.title, "")
        menu.menuDidClose(menu)
        menu.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.items, original)
        XCTAssertEqual(menu.item(at: 1)?.title, "Reading memory…")
        XCTAssertNil(menu.item(at: 1)?.toolTip)
        XCTAssertEqual(menu.item(at: 2)?.title, "")
    }

    func testNoReadableProcessesReplacesLoadingMessage() {
        _ = NSApplication.shared
        let menu = TopProcessesMenu(.memory) { request, metric, done in
            request.start(metric, read: { [] }, completion: done)
        }
        menu.menuNeedsUpdate(menu)
        menu.menuWillOpen(menu)
        trackUntil { menu.item(at: 1)?.title == "No process data available" }
        menu.menuDidClose(menu)
    }

    func testRapidReopenDropsThePreviousResult() {
        _ = NSApplication.shared
        let started = expectation(description: "Previous snapshot is in progress")
        let resume = DispatchSemaphore(value: 0)
        let stale = expectation(description: "Previous snapshot is discarded")
        stale.isInverted = true
        var opens = 0
        let menu = TopProcessesMenu(.cpu) { request, metric, done in
            opens += 1
            let first = opens == 1
            request.start(metric, read: {
                if first {
                    started.fulfill()
                    _ = resume.wait(timeout: .now() + 2)
                }
                return []
            }) { _ in
                if first { stale.fulfill() }
                done([ProcessReading(pid: 42, name: first ? "Old" : "New", value: 142.3)])
            }
        }
        menu.menuNeedsUpdate(menu)
        menu.menuWillOpen(menu)
        wait(for: [started], timeout: 2)
        menu.menuDidClose(menu)
        menu.menuNeedsUpdate(menu)
        menu.menuWillOpen(menu)
        resume.signal()
        trackUntil { menu.item(at: 1)?.title == "New\t142.3%" }
        wait(for: [stale], timeout: 0.15)
        XCTAssertEqual(menu.item(at: 1)?.title, "New\t142.3%")
        menu.menuDidClose(menu)
    }

    // An open AppKit menu tracks in its own mode without draining the main queue.
    private func trackUntil(_ ready: () -> Bool, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date(timeIntervalSinceNow: 2)
        while !ready() && Date() < deadline {
            RunLoop.main.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 0.01))
        }
        XCTAssertTrue(ready(), file: file, line: line)
    }
}
