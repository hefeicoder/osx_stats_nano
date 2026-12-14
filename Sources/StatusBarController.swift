import AppKit

final class StatusBarController {
    private let statusItem: NSStatusItem
    private let barView: StatusBarView

    /// The last snapshot used for display. Always set from main thread.
    private(set) var snapshot: StatsSnapshot = .empty

    init(config: AppConfig = AppConfig()) {
        #if RESOURCE_TEST
        Probe.creations += 1
        #endif
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        barView = StatusBarView(config: config)
        statusItem.button?.addSubview(barView)
        barView.frame = statusItem.button?.bounds ?? .zero
        barView.autoresizingMask = [.width, .height]
    }

    /// Update display from snapshot. Must be called on main thread.
    func display(_ snapshot: StatsSnapshot) {
        self.snapshot = snapshot
        barView.snapshot = snapshot
        barView.rebuildWidgets()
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
    var snapshot: StatsSnapshot = .empty
    private let appConfig: AppConfig

    private let spacing: CGFloat = 8

    // SF Symbol icons — cached once at init, never reallocated
    private let cpuIcon: TemplateIcon?
    private let memIcon: TemplateIcon?
    private let gpuIcon: TemplateIcon?

    // Cached per-update to avoid recomputing in draw()
    private(set) var cachedWidth: CGFloat = 0
    private let networkWidget: NetworkWidget?
    private var cachedWidgets: [StatusBarWidget] = []

    init(config: AppConfig = AppConfig()) {
        self.appConfig = config
        networkWidget = config.showNetwork ? NetworkWidget() : nil
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
        cpuIcon = NSImage(systemSymbolName: config.cpuIcon, accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig).map(TemplateIcon.init)
        memIcon = NSImage(systemSymbolName: config.memoryIcon, accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig).map(TemplateIcon.init)
        gpuIcon = NSImage(systemSymbolName: config.gpuIcon, accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig).map(TemplateIcon.init)
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Rebuild widget list and cache width. Called once per snapshot update, NOT per draw.
    func rebuildWidgets() {
        cachedWidgets.removeAll(keepingCapacity: true)
        if let networkWidget {
            networkWidget.update(snapshot.network)
            cachedWidgets.append(networkWidget)
        }
        if appConfig.showCPU {
            cachedWidgets.append(makeWidget(style: appConfig.cpuStyle, icon: cpuIcon,
                                            percentage: snapshot.cpu, color: appConfig.cpuColor))
        }
        if appConfig.showMemory {
            cachedWidgets.append(makeWidget(style: appConfig.memoryStyle, icon: memIcon,
                                            percentage: snapshot.memory.percentage, color: appConfig.memoryColor))
        }
        if appConfig.showGPU && snapshot.gpu >= 0 {
            cachedWidgets.append(makeWidget(style: appConfig.gpuStyle, icon: gpuIcon,
                                            percentage: snapshot.gpu, color: appConfig.gpuColor))
        }
        cachedWidth = cachedWidgets.reduce(0) { $0 + $1.widthForHeight(22) }
        cachedWidth += CGFloat(max(0, cachedWidgets.count - 1)) * spacing
    }

    private func makeWidget(style: String, icon: TemplateIcon?, percentage: Double, color: String) -> StatusBarWidget {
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
