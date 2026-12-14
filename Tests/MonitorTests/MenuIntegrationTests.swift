import AppKit
import XCTest
@testable import OSXStatsNano

@MainActor
final class MenuIntegrationTests: XCTestCase {
    private func sample(cpu: Double = 25, used: UInt64 = 4 << 30, gpu: Double = 65,
                        down: UInt64 = 1024, up: UInt64 = 4096) -> StatsSnapshot {
        StatsSnapshot(cpu: cpu, memory: MemoryStats(totalBytes: 8 << 30, usedBytes: used),
                      gpu: gpu, network: NetworkThroughput(bytesInPerSec: down, bytesOutPerSec: up))
    }

    func testMenuHeaderShowsVersionAndSurvivesUpdates() throws {
        _ = NSApplication.shared
        let builder = StatsMenuBuilder(config: AppConfig())
        let menu = NSMenu()
        builder.buildMenu(menu, version: "2.3.45")
        builder.update(snapshot: sample())

        let item = try XCTUnwrap(menu.items.first)
        let title = try XCTUnwrap(item.attributedTitle)
        XCTAssertEqual(title.string, "OSX Stats Nano  v2.3.45")
        XCTAssertEqual(item.title, title.string)
        XCTAssertTrue(menu.items[1].isSeparatorItem)
        let nameFont = try XCTUnwrap(title.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let versionFont = try XCTUnwrap(title.attribute(.font, at: title.length - 1, effectiveRange: nil) as? NSFont)
        XCTAssertLessThan(versionFont.pointSize, nameFont.pointSize)
    }

    func testMenuHeaderOmitsMissingVersion() {
        _ = NSApplication.shared
        let builder = StatsMenuBuilder(config: AppConfig())
        let menu = NSMenu()
        for version in [nil, "", "  "] as [String?] {
            builder.buildMenu(menu, version: version)
            XCTAssertEqual(menu.items.first?.attributedTitle?.string, "OSX Stats Nano")
        }
    }

    func testFirstMenuRequestBuildsRowsOnceWithWorkingQuitTarget() throws {
        _ = NSApplication.shared
        let delegate = AppDelegate()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = delegate
        XCTAssertEqual(menu.numberOfItems, 0)
        delegate.menuNeedsUpdate(menu)

        let items = menu.items
        XCTAssertTrue(items.first?.title.hasPrefix("OSX Stats Nano") == true)
        XCTAssertTrue(items.contains { $0.title.hasPrefix("CPU") && $0.title.contains("%") })
        XCTAssertFalse(items.contains { $0.title.contains("—") })
        let quit = try XCTUnwrap(items.last)
        XCTAssertEqual(quit.title, "Quit")
        XCTAssertTrue(quit.target === delegate)
        XCTAssertEqual(quit.action, NSSelectorFromString("quit"))
        delegate.menuWillOpen(menu)
        delegate.menuDidClose(menu)
        delegate.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.items, items)
    }

    func testMenuOnlyReplacesChangedLabels() throws {
        _ = NSApplication.shared
        let menu = NSMenu()
        let builder = StatsMenuBuilder(config: AppConfig())
        builder.buildMenu(menu)
        builder.update(snapshot: sample())
        let down = try XCTUnwrap(menu.items.first { $0.title.hasPrefix("Down") })
        let up = try XCTUnwrap(menu.items.first { $0.title.hasPrefix("Up") })
        let original = try XCTUnwrap(up.attributedTitle)
        builder.update(snapshot: sample(down: 2 << 20))
        XCTAssertTrue(down.title.contains("2.0 MB/s"))
        XCTAssertTrue(up.attributedTitle === original)
    }

    func testConfigControlsLiveMenuAndPreservesItems() throws {
        _ = NSApplication.shared
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try """
        show_cpu: false
        show_memory: false
        gpu_interval: 3 # refresh period
        network_icon: wifi
        """.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let config = AppConfig.load(from: url)
        XCTAssertEqual(config.gpuInterval, 3)
        XCTAssertEqual(config.networkIcon, "wifi")
        let builder = StatsMenuBuilder(config: config)
        let menu = NSMenu()
        builder.buildMenu(menu)
        let rows = menu.items.filter { !$0.isSeparatorItem }
        XCTAssertEqual(rows.count, 4) // Header, GPU and two network rows
        guard rows.count == 4 else { return }
        builder.update(snapshot: sample(gpu: -1))
        XCTAssertTrue(rows[1].attributedTitle?.string.contains("N/A") == true)
        XCTAssertTrue(rows[2].attributedTitle?.string.contains("1 KB/s") == true)
        builder.update(snapshot: sample(down: 2 << 20))
        XCTAssertTrue(rows[1].attributedTitle?.string.contains("65.0%") == true)
        XCTAssertTrue(rows[2].attributedTitle?.string.contains("2.0 MB/s") == true)
        XCTAssertTrue(rows[3].attributedTitle?.string.contains("4 KB/s") == true)
        XCTAssertEqual(menu.items.filter { !$0.isSeparatorItem }, rows)
    }

    func testOnlyVisibleChangesRequireAStatusBarUpdate() {
        _ = NSApplication.shared
        let view = StatusBarView(layout: .classic)
        let rate: UInt64 = 10 << 20
        let first = sample(down: rate + 10_000)
        let jitter = sample(down: rate + 40_000)
        XCTAssertTrue(jitter.isDifferent(from: first)) // Passes the poller's raw threshold.
        XCTAssertTrue(view.update(first))
        XCTAssertFalse(view.update(jitter)) // Both labels read 10.0 MB/s.
        XCTAssertTrue(view.update(sample(down: rate + 60_000)))
        XCTAssertTrue(view.update(sample(down: rate + 60_000, up: 8192)))
    }

    func testLayoutPickerAppliesImmediatelyAndPersistsAcrossLaunches() throws {
        _ = NSApplication.shared
        let suite = "NanoTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let delegate = AppDelegate(defaults: defaults)
        let menu = NSMenu()
        menu.autoenablesItems = false
        delegate.statusBarController.display(sample())
        delegate.menuNeedsUpdate(menu)
        let picker = try XCTUnwrap(menu.item(withTitle: "Layout")?.submenu)
        XCTAssertEqual(picker.items.map(\.title),
                       ["Compact rings", "Mini bars", "One icon", "Classic"])
        XCTAssertEqual(picker.items.filter { $0.state == .on }.map(\.title), ["Compact rings"])
        XCTAssertEqual(delegate.statusBarController.layout, .compactRings)

        for layout in MenuBarLayout.allCases.reversed() {
            let item = try XCTUnwrap(picker.item(withTitle: layout.title))
            picker.performActionForItem(at: picker.index(of: item))
            XCTAssertEqual(delegate.statusBarController.layout, layout)
            XCTAssertEqual(delegate.statusBarController.snapshot.cpu, 25)
            XCTAssertEqual(picker.items.filter { $0.state == .on }, [item])
            XCTAssertEqual(MenuBarLayout.load(from: defaults), layout)
            delegate.menuNeedsUpdate(menu)
            XCTAssertTrue(menu.items.contains { $0.title.contains("4 KB/s") })
        }
        picker.performActionForItem(at: picker.indexOfItem(withTitle: "One icon"))
        let relaunched = AppDelegate(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        XCTAssertEqual(relaunched.statusBarController.layout, .oneIcon)
        defaults.set("unrecognized", forKey: "menuBarLayout")
        XCTAssertEqual(MenuBarLayout.load(from: defaults), .compactRings)
    }

    func testLayoutWidthBudgetsAndSwitchingWithUnchangedSnapshot() throws {
        _ = NSApplication.shared
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let controller = StatusBarController(statusItem: item)
        let view = try XCTUnwrap(item.button?.subviews.compactMap { $0 as? StatusBarView }.first)
        controller.display(sample())
        let budgets: [MenuBarLayout: CGFloat] = [
            .compactRings: 106, .miniBars: 74, .oneIcon: 24, .classic: 189,
        ]
        let original = render(view, sample())
        for layout in MenuBarLayout.allCases {
            controller.layout = layout
            let width = item.length
            XCTAssertEqual(width, view.cachedWidth)
            XCTAssertGreaterThan(width, 0)
            XCTAssertLessThanOrEqual(width, try XCTUnwrap(budgets[layout]), layout.title)
            XCTAssertEqual(render(view, sample()), render(StatusBarView(layout: layout), sample()))
            controller.display(sample(down: 999 << 20, up: 12 << 30))
            XCTAssertEqual(item.length, width)
            controller.display(sample())
        }
        controller.layout = .compactRings
        XCTAssertEqual(render(view, sample()), original)
    }

    func testCompactNetworkLabelsFitAndRedrawOnlyWhenTheyChange() {
        _ = NSApplication.shared
        let cases: [(UInt64, String)] = [
            (0, "0KB"), (17 << 10, "17KB"), (999 << 10, "999KB"), (1023 << 10, "1.0MB"),
            (3 << 19, "1.5MB"), (10 << 20, "10MB"), (123 << 20, "123MB"),
            (1 << 30, "1.0GB"), (UInt64.max, "16EB"),
        ]
        for (rate, label) in cases {
            let rates = NetworkThroughput(bytesInPerSec: rate, bytesOutPerSec: rate)
            let compact = NetworkWidget(rates, compact: true)
            XCTAssertEqual(compact.down, label)
            XCTAssertEqual(compact.up, label)
            XCTAssertLessThanOrEqual(NetworkWidget(rates, compact: false).down.count, 9)
        }
        let view = StatusBarView()
        let rate: UInt64 = 10 << 20
        XCTAssertTrue(view.update(sample(down: rate)))
        XCTAssertFalse(view.update(sample(down: rate + 60_000))) // Both read 10MB.
        XCTAssertTrue(view.update(sample(down: rate + 600_000)))
    }

    func testOneIconIgnoresRateChangesButKeepsLiveDetailsAndAVisibleFallback() {
        _ = NSApplication.shared
        let view = StatusBarView(layout: .oneIcon)
        XCTAssertTrue(view.update(sample()))
        XCTAssertFalse(view.update(sample(down: 2 << 20)))
        XCTAssertTrue(view.update(sample(cpu: 83)))
        XCTAssertTrue(view.update(sample(gpu: -1)))
        XCTAssertEqual(view.cachedWidth, 24)
        var config = AppConfig()
        config.showCPU = false
        config.showMemory = false
        let networkOnly = StatusBarView(config: config, layout: .oneIcon)
        XCTAssertTrue(render(networkOnly, sample(gpu: -1)).contains { $0 != 0 })
        XCTAssertEqual(networkOnly.cachedWidth, 24)
        networkOnly.layout = .compactRings
        XCTAssertTrue(networkOnly.update(sample(gpu: -1)))
        XCTAssertEqual(networkOnly.cachedWidth, NetworkWidget(sample().network, compact: true).width)
    }

    func testNetworkRoundingNeverHidesPercentageChanges() {
        _ = NSApplication.shared
        let rate: UInt64 = 10 << 20
        let view = StatusBarView()
        XCTAssertTrue(view.update(sample(down: rate)))
        for changed in [sample(cpu: 25.1, down: rate), sample(used: 5 << 30, down: rate),
                        sample(gpu: 66, down: rate), sample(gpu: -1, down: rate)] {
            XCTAssertTrue(view.update(changed))
            XCTAssertTrue(view.update(sample(down: rate)))
        }
    }

    func testHiddenValuesDoNotInvalidateTheBar() {
        _ = NSApplication.shared
        var config = AppConfig()
        config.showGPU = false
        config.showNetwork = false
        let view = StatusBarView(config: config)
        XCTAssertTrue(view.update(sample()))
        XCTAssertFalse(view.update(sample(gpu: -1, down: 10 << 20)))
    }

    func testScreenSleepDefersLayoutAndWakeUsesLatestSample() {
        _ = NSApplication.shared
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let controller = StatusBarController(statusItem: item)
        controller.display(sample())
        let fullWidth = item.length
        XCTAssertGreaterThan(fullWidth, 0)

        controller.setScreensAsleep(true)
        controller.display(sample(gpu: 10))
        controller.setScreensAsleep(true)
        controller.display(sample(gpu: -1))
        XCTAssertEqual(item.length, fullWidth)
        XCTAssertEqual(controller.snapshot.gpu, -1)

        controller.setScreensAsleep(false)
        XCTAssertLessThan(item.length, fullWidth)
        controller.setScreensAsleep(false)
        controller.display(sample())
        XCTAssertEqual(item.length, fullWidth)
    }

    func testWidgetsRedrawAndRestoreWidthAcrossGPUChanges() throws {
        _ = NSApplication.shared
        for style in ["circle", "bar", "vbar"] {
            var config = AppConfig()
            config.cpuStyle = style
            config.memoryStyle = style
            config.gpuStyle = style
            let view = StatusBarView(config: config, layout: .classic)
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                let appearance = try XCTUnwrap(NSAppearance(named: name))
                view.appearance = appearance
                appearance.performAsCurrentDrawingAppearance {
                    let original = render(view, sample())
                    let width = view.cachedWidth
                    XCTAssertGreaterThan(width, 0)
                    XCTAssertNotEqual(original, render(view, sample(down: 2 << 20)))
                    XCTAssertEqual(view.cachedWidth, width)
                    _ = render(view, sample(gpu: -1))
                    XCTAssertLessThan(view.cachedWidth, width)
                    XCTAssertEqual(original, render(view, sample()))
                    XCTAssertEqual(view.cachedWidth, width)
                }
            }
        }
    }

    func testNetworkRowsTrackEachDirectionAndResetToZero() {
        _ = NSApplication.shared
        var config = AppConfig()
        config.showCPU = false
        config.showMemory = false
        config.showGPU = false
        let view = StatusBarView(config: config)
        func pixels(_ down: UInt64, _ up: UInt64) -> Data {
            render(view, StatsSnapshot(cpu: 0, memory: sample().memory, gpu: -1,
                                       network: NetworkThroughput(bytesInPerSec: down, bytesOutPerSec: up)))
        }
        let idle = pixels(0, 0)
        let download = pixels(1024, 0)
        let both = pixels(1024, 2 << 20)
        XCTAssertNotEqual(idle, download)
        XCTAssertNotEqual(download, both)
        XCTAssertEqual(both, pixels(1024, 2 << 20))
        XCTAssertEqual(download, pixels(1024, 0))
        XCTAssertEqual(idle, pixels(0, 0))
    }

    func testReusedViewMatchesFreshRenderAcrossAppearanceAndScaleChanges() throws {
        _ = NSApplication.shared
        let view = StatusBarView()
        for name in [NSAppearance.Name.aqua, .darkAqua, .aqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            view.appearance = appearance
            appearance.performAsCurrentDrawingAppearance {
                for scale in [1, 2, 1] {
                    let fresh = StatusBarView()
                    fresh.appearance = appearance
                    XCTAssertEqual(render(view, sample(), scale: scale), render(fresh, sample(), scale: scale))
                }
            }
        }
    }

    // Compare pixels within this run, avoiding OS-specific font or symbol fixtures.
    private func render(_ view: StatusBarView, _ snapshot: StatsSnapshot, scale: Int = 2) -> Data {
        view.update(snapshot)
        view.frame = NSRect(x: 0, y: 0, width: view.cachedWidth, height: 22)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 280 * scale, pixelsHigh: 22 * scale,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = NSSize(width: 280, height: 22)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: bitmap.size).fill(using: .copy)
        view.draw(view.bounds)
        return Data(bytes: bitmap.bitmapData!, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
    }
}
