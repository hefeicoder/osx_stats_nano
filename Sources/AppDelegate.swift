import AppKit

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    // AppKit may retain display replicas even after a status item is removed.
    // Keep this one item across sleep, wake and display changes.
    private(set) lazy var statusBarController = StatusBarController(config: config, layout: initialLayout)
    private let defaults: UserDefaults
    private let initialLayout: MenuBarLayout
    private var poller: StatsPoller!
    private lazy var menuBuilder = StatsMenuBuilder(config: config)
    private var menuIsOpen = false

    private var config = AppConfig()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if RESOURCE_TEST
        initialLayout = .compactRings
        #else
        initialLayout = MenuBarLayout.load(from: defaults)
        #endif
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if !RESOURCE_TEST
        AppConfig.createDefaultIfNeeded()
        config = AppConfig.load()
        #endif

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        statusBarController.setMenu(menu)
        // Keep the picker reachable even if the config disables every poller.
        if !config.showCPU && !config.showMemory && !config.showGPU && !config.showNetwork {
            statusBarController.display(.empty)
        }

        poller = StatsPoller(config: config)
        poller.onUpdate = { [weak self] snapshot in
            guard let self else { return }
            self.statusBarController.display(snapshot)
            // Update menu item values live while menu is open
            if self.menuIsOpen {
                self.menuBuilder.update(snapshot: snapshot)
            }
        }
        poller.start()
        #if RESOURCE_TEST
        Probe.start(statusBarController)
        #endif

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(systemDidWake),
                           name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(screensDidSleep),
                           name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(screensDidWake),
                           name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        poller.stop()
    }

    @objc private func screensDidSleep() {
        statusBarController.setScreensAsleep(true)
    }

    @objc private func screensDidWake() {
        statusBarController.setScreensAsleep(false)
    }

    @objc private func systemDidWake() {
        #if RESOURCE_TEST
        Probe.didWake()
        #endif
        screensDidWake()
        // Restart poller to reset elapsed timers and clear stale monitor state.
        // NSStatusItem is managed by ControlCenter and survives sleep/wake on modern macOS —
        // recreating it caused BSBlockSentinel/FBSWorkspaceScenesClient failures on every wake.
        poller.start()
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Defer the detailed rows, symbols and GPU lookup until AppKit requests them.
        if menu.numberOfItems == 0 {
            menuBuilder.buildMenu(menu)
            let layouts = NSMenu(title: "Layout")
            for layout in MenuBarLayout.allCases {
                let item = layouts.addItem(withTitle: layout.title, action: #selector(selectLayout(_:)),
                                           keyEquivalent: "")
                item.target = self
                item.representedObject = layout
                item.state = layout == statusBarController.layout ? .on : .off
            }
            menu.addItem(withTitle: layouts.title, action: nil, keyEquivalent: "").submenu = layouts
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit", action: #selector(quit), keyEquivalent: "q").target = self
        }
        menuBuilder.update(snapshot: statusBarController.snapshot)
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
    }

    @objc private func selectLayout(_ sender: NSMenuItem) {
        guard let layout = sender.representedObject as? MenuBarLayout,
              layout != statusBarController.layout else { return }
        statusBarController.layout = layout
        layout.save(to: defaults)
        sender.menu?.items.forEach { $0.state = $0 === sender ? .on : .off }
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}
