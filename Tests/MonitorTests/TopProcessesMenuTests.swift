import AppKit
import XCTest
@testable import OSXStatsNano

@MainActor
final class TopProcessesMenuTests: XCTestCase {
    func testAllEnabledMetricsHaveLazySubmenusAndParentUpdatesKeepThem() throws {
        _ = NSApplication.shared
        let parent = NSMenu()
        let builder = StatsMenuBuilder(config: AppConfig())
        builder.buildMenu(parent)
        let submenus = parent.items.compactMap(\.submenu)
        XCTAssertEqual(submenus.map(\.title), [
            "Top CPU processes", "Top memory processes", "Top GPU processes", "Top downloads", "Top uploads"
        ])
        builder.update(snapshot: .empty)
        XCTAssertEqual(parent.items.compactMap(\.submenu), submenus)
        XCTAssertTrue(submenus.allSatisfy { $0.numberOfItems == 0 })

        var config = AppConfig()
        config.showCPU = false
        config.showMemory = false
        config.showGPU = false
        config.showNetwork = false
        StatsMenuBuilder(config: config).buildMenu(parent)
        XCTAssertTrue(parent.items.compactMap(\.submenu).isEmpty)
    }

    func testGPUAndNetworkRowsDistinguishIdleFromUnavailableAndClearOnReopen() {
        _ = NSApplication.shared
        let cases: [(ProcessMetric, Double, String, String)] = [
            (.gpu, 9.75, "9.8%", "No recent GPU activity"),
            (.download, 4_096, "4 KB/s", "No recent downloads"),
            (.upload, 90, "90 B/s", "No recent uploads")
        ]
        for (metric, value, formatted, idle) in cases {
            var deliver: ProcessSampler.Completion?
            let menu = TopProcessesMenu(metric) { _, _, done in deliver = done }
            menu.menuNeedsUpdate(menu)
            menu.menuWillOpen(menu)
            deliver?([ProcessReading(pid: 17, name: "App", value: value)])
            XCTAssertEqual(menu.item(at: 1)?.title, "App\t\(formatted)")
            XCTAssertEqual(menu.item(at: 1)?.toolTip, "App · PID 17")
            deliver?([])
            XCTAssertEqual(menu.item(at: 1)?.title, idle)
            XCTAssertNil(menu.item(at: 1)?.toolTip)
            deliver?(nil)
            XCTAssertEqual(menu.item(at: 1)?.title, "Process details unavailable")
            menu.menuDidClose(menu)
            menu.menuNeedsUpdate(menu)
            XCTAssertTrue(menu.item(at: 1)?.title.hasPrefix("Measuring") == true)
        }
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

    func testCPUDisplaysAllFiveIncludingNanoWithOneActiveSampler() {
        _ = NSApplication.shared
        var loads = 0
        let menu = TopProcessesMenu(.cpu) { _, _, done in
            loads += 1
            let names = ["OSXStatsNano", "WindowManager", "WeChat", "ChatGPT", "corespotlightd"]
            done(names.enumerated().map { index, name in
                ProcessReading(pid: getpid() + pid_t(index), name: name, value: 8.6 - Double(index))
            })
        }
        menu.menuNeedsUpdate(menu)
        menu.menuWillOpen(menu)
        menu.menuNeedsUpdate(menu)
        menu.menuWillOpen(menu)
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(menu.items.dropFirst().map(\.title), [
            "OSXStatsNano\t8.6%", "WindowManager\t7.6%", "WeChat\t6.6%", "ChatGPT\t5.6%", "corespotlightd\t4.6%"
        ])
        XCTAssertEqual(menu.item(at: 1)?.toolTip, "OSXStatsNano · PID \(getpid())")
        menu.menuDidClose(menu)
    }

    func testMemoryRefreshesInTrackingModeAndStopsScanningOnClose() {
        _ = NSApplication.shared
        let closed = DispatchSemaphore(value: 0)
        let extraScan = expectation(description: "No more scans after close")
        extraScan.isInverted = true
        var scans = 0
        var values = [Double]()
        let menu = TopProcessesMenu(.memory) { request, metric, done in
            request.start(metric, interval: .milliseconds(120), read: {
                scans += 1
                if closed.wait(timeout: .now()) == .success { extraScan.fulfill() }
                return [.init(pid: getpid(), start: 1, cpu: 0, memory: UInt64(scans) * 1_048_576)]
            }) { results in
                values.append(results?.first?.value ?? 0)
                done(results)
            }
        }
        menu.menuNeedsUpdate(menu)
        menu.menuWillOpen(menu)
        trackUntil { values.count >= 2 }
        menu.menuDidClose(menu)
        closed.signal()
        let countAtClose = values.count
        XCTAssertTrue(menu.item(at: 1)?.title.hasSuffix("\t\(countAtClose) MiB") == true)
        wait(for: [extraScan], timeout: 0.3)
        XCTAssertEqual(Array(values.prefix(2)), [1_048_576, 2_097_152])
        XCTAssertEqual(values.count, countAtClose)
    }

    func testRefreshClearsMissingRowsAndRejectsStaleCallbacks() {
        _ = NSApplication.shared
        var deliver: ProcessSampler.Completion?
        let menu = TopProcessesMenu(.cpu) { _, _, done in deliver = done }
        menu.menuNeedsUpdate(menu)
        menu.menuWillOpen(menu)
        let a = ProcessReading(pid: 11, name: "App", value: 1.5)
        let b = ProcessReading(pid: 22, name: "App", value: 1.5)
        deliver?([a, b])
        deliver?([b])
        XCTAssertEqual(menu.item(at: 1)?.toolTip, "App · PID 22")
        XCTAssertEqual(menu.item(at: 2)?.title, "")
        XCTAssertNil(menu.item(at: 2)?.toolTip)
        deliver?([])
        XCTAssertEqual(menu.item(at: 1)?.title, "No process data available")
        XCTAssertNil(menu.item(at: 1)?.toolTip)
        deliver?([a])
        XCTAssertEqual(menu.item(at: 1)?.title, "App\t1.5%")
        let stale = deliver
        menu.menuDidClose(menu)
        menu.menuNeedsUpdate(menu)
        menu.menuWillOpen(menu)
        stale?([b])
        XCTAssertEqual(menu.item(at: 1)?.title, "Measuring CPU…")
        menu.menuDidClose(menu)
    }

    func testLiveMenuShowsResultsDuringEventTrackingAndResetsOnReopen() throws {
        _ = NSApplication.shared
        let longName = String(repeating: "助手 👩‍💻 ", count: 6) + "Helper"
        let menu = TopProcessesMenu(.memory) { request, metric, done in
            XCTAssertEqual(metric, .memory)
            let results = [
                ProcessReading(pid: 42, name: "Safari", value: 1.5 * 1_073_741_824),
                ProcessReading(pid: 43, name: longName, value: 256 * 1_048_576)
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
        var expected = longName
        let font = NSFont.menuFont(ofSize: 13)
        while (expected as NSString).size(withAttributes: [.font: font]).width > 156 {
            expected.removeLast()
        }
        XCTAssertEqual(menu.item(at: 2)?.title, "\(expected)…\t256 MiB")
        XCTAssertEqual(menu.item(at: 2)?.toolTip, "\(longName) · PID 43")
        XCTAssertEqual(menu.item(at: 3)?.title, "")
        menu.menuDidClose(menu)
        menu.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.items, original)
        XCTAssertEqual(menu.item(at: 1)?.title, "Reading memory…")
        XCTAssertNil(menu.item(at: 1)?.toolTip)
        XCTAssertEqual(menu.item(at: 2)?.title, "")
        XCTAssertNil(menu.item(at: 2)?.toolTip)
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
        menu.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.item(at: 1)?.title, "Reading memory…")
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
