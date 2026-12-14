import AppKit

final class StatusBarController {
    private let statusItem: NSStatusItem
    private let barView: StatusBarView

    // Only the newest sample matters when the screens come back.
    private var screensAsleep = false

    /// Keep the details menu current even when the bar needs no redraw.
    private(set) var snapshot: StatsSnapshot = .empty

    init(config: AppConfig = AppConfig(),
         statusItem: NSStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)) {
        #if RESOURCE_TEST
        Probe.creations += 1
        #endif
        self.statusItem = statusItem
        barView = StatusBarView(config: config)
        statusItem.button?.addSubview(barView)
        barView.frame = statusItem.button?.bounds ?? .zero
        barView.autoresizingMask = [.width, .height]
    }

    func setScreensAsleep(_ asleep: Bool) {
        guard screensAsleep != asleep else { return }
        screensAsleep = asleep
        if !asleep { display(snapshot) }
    }

    /// Update display from snapshot. Must be called on main thread.
    func display(_ snapshot: StatsSnapshot) {
        self.snapshot = snapshot
        guard !screensAsleep, barView.update(snapshot) else { return }
        // Changing a status item's length also updates AppKit's per-display views.
        if statusItem.length != barView.cachedWidth {
            statusItem.length = barView.cachedWidth
            barView.frame.size.width = barView.cachedWidth
        }
        barView.needsDisplay = true
    }

    func setMenu(_ menu: NSMenu) {
        statusItem.menu = menu
    }
}

/// Custom NSView that draws widgets directly — no NSImage allocation.
final class StatusBarView: NSView {
    // AppKit can request several draws per update with different appearances
    // and scales. Compare drawing inputs here, never skip an AppKit draw.
    private struct Content: Equatable {
        let cpu, memory, gpu: Double?
        let network: NetworkWidget?
    }

    private var content: Content?
    private let appConfig: AppConfig

    private let spacing: CGFloat = 8

    // SF Symbol icons — cached once at init, never reallocated
    private let cpuIcon: NSImage?
    private let memIcon: NSImage?
    private let gpuIcon: NSImage?

    // Cached per-update to avoid recomputing in draw()
    private(set) var cachedWidth: CGFloat = 0
    private var cachedWidgets: [StatusBarWidget] = []

    init(config: AppConfig = AppConfig()) {
        self.appConfig = config
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
        cpuIcon = NSImage(systemSymbolName: config.cpuIcon, accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig)
        memIcon = NSImage(systemSymbolName: config.memoryIcon, accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig)
        gpuIcon = NSImage(systemSymbolName: config.gpuIcon, accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig)
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Return true when the new sample changes the visible widgets.
    @discardableResult
    func update(_ snapshot: StatsSnapshot) -> Bool {
        let next = Content(
            cpu: appConfig.showCPU ? snapshot.cpu : nil,
            memory: appConfig.showMemory ? snapshot.memory.percentage : nil,
            gpu: appConfig.showGPU && snapshot.gpu >= 0 ? snapshot.gpu : nil,
            network: appConfig.showNetwork
                ? NetworkWidget(down: snapshot.network.formattedIn, up: snapshot.network.formattedOut)
                : nil
        )
        guard next != content else { return false }
        content = next

        cachedWidgets.removeAll(keepingCapacity: true)
        if let network = next.network { cachedWidgets.append(network) }
        if let cpu = next.cpu {
            cachedWidgets.append(makeWidget(style: appConfig.cpuStyle, icon: cpuIcon,
                                            percentage: cpu, color: appConfig.cpuColor))
        }
        if let memory = next.memory {
            cachedWidgets.append(makeWidget(style: appConfig.memoryStyle, icon: memIcon,
                                            percentage: memory, color: appConfig.memoryColor))
        }
        if let gpu = next.gpu {
            cachedWidgets.append(makeWidget(style: appConfig.gpuStyle, icon: gpuIcon,
                                            percentage: gpu, color: appConfig.gpuColor))
        }
        cachedWidth = cachedWidgets.reduce(0) { $0 + $1.widthForHeight(22) }
        cachedWidth += CGFloat(max(0, cachedWidgets.count - 1)) * spacing
        return true
    }

    private func makeWidget(style: String, icon: NSImage?, percentage: Double, color: String) -> StatusBarWidget {
        let tint = AppConfig.color(for: color)
        switch style {
        case "bar":  return PercentageBarWidget(icon: icon, percentage: percentage, tintColor: tint)
        case "vbar": return VerticalBarWidget(icon: icon, percentage: percentage, tintColor: tint)
        default:     return PercentageCircleWidget(icon: icon, percentage: percentage, tintColor: tint)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        #if RESOURCE_TEST
        Probe.drew()
        #endif
        var x: CGFloat = 0
        for widget in cachedWidgets {
            widget.draw(at: NSPoint(x: x, y: 0), height: bounds.height)
            x += widget.widthForHeight(bounds.height) + spacing
        }
    }
}
