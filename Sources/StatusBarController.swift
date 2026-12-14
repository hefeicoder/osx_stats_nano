import AppKit

final class StatusBarController {
    private let statusItem: NSStatusItem
    private let barView: StatusBarView

    // Only the newest sample matters when the screens come back.
    private var screensAsleep = false

    /// Keep the details menu current even when the bar needs no redraw.
    private(set) var snapshot: StatsSnapshot = .empty

    var layout: MenuBarLayout {
        get { barView.layout }
        set {
            guard newValue != barView.layout else { return }
            barView.layout = newValue
            display(snapshot)
        }
    }

    init(config: AppConfig = AppConfig(),
         layout: MenuBarLayout = .compactRings,
         statusItem: NSStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)) {
        #if RESOURCE_TEST
        Probe.creations += 1
        #endif
        self.statusItem = statusItem
        barView = StatusBarView(config: config, layout: layout)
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

    var layout: MenuBarLayout {
        didSet { content = nil }
    }

    // Only Classic needs the configured SF Symbols in the menu bar.
    private lazy var cpuIcon = symbol(appConfig.cpuIcon)
    private lazy var memIcon = symbol(appConfig.memoryIcon)
    private lazy var gpuIcon = symbol(appConfig.gpuIcon)
    private lazy var fallbackIcon = symbol("chart.bar.fill")

    private func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .medium))
    }

    // Cached per-update to avoid recomputing in draw()
    private(set) var cachedWidth: CGFloat = 0
    private var gauges: [StatusBarWidget] = []
    private var gaugeOrigin: CGFloat = 0

    init(config: AppConfig = AppConfig(), layout: MenuBarLayout = .compactRings) {
        self.appConfig = config
        self.layout = layout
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
            network: appConfig.showNetwork && layout != .oneIcon
                ? NetworkWidget(snapshot.network, compact: layout.shortRates)
                : nil
        )
        guard next != content else { return false }
        content = next

        gauges.removeAll(keepingCapacity: true)
        if let cpu = next.cpu {
            gauges.append(makeGauge(.cpu, style: appConfig.cpuStyle, icon: cpuIcon,
                                    percentage: cpu, color: appConfig.cpuColor))
        }
        if let memory = next.memory {
            gauges.append(makeGauge(.memory, style: appConfig.memoryStyle, icon: memIcon,
                                    percentage: memory, color: appConfig.memoryColor))
        }
        if let gpu = next.gpu {
            gauges.append(makeGauge(.gpu, style: appConfig.gpuStyle, icon: gpuIcon,
                                    percentage: gpu, color: appConfig.gpuColor))
        }
        let gaugeWidth = gauges.reduce(0) { $0 + $1.widthForHeight(22) }
            + CGFloat(max(0, gauges.count - 1)) * layout.spacing
        if layout == .oneIcon || (gauges.isEmpty && next.network == nil) {
            // Keep a clickable item even on a network-only Mac or when the GPU is unavailable.
            cachedWidth = 24
            gaugeOrigin = (cachedWidth - gaugeWidth) / 2
        } else {
            let gap: CGFloat = next.network == nil || gauges.isEmpty ? 0 : (layout.shortRates ? 6 : 8)
            gaugeOrigin = (next.network?.width ?? 0) + gap
            cachedWidth = gaugeOrigin + gaugeWidth
        }
        return true
    }

    private func makeGauge(_ initial: PercentageCircleWidget.Initial, style: String,
                           icon: @autoclosure () -> NSImage?, percentage: Double, color: String) -> StatusBarWidget {
        let tint = AppConfig.color(for: color)
        switch layout {
        case .compactRings:
            return PercentageCircleWidget(icon: nil, percentage: percentage, tintColor: tint, initial: initial)
        case .miniBars, .oneIcon:
            return VerticalBarWidget(icon: nil, percentage: percentage, tintColor: tint,
                                     barWidth: layout == .oneIcon ? 6 : 8)
        case .classic:
            switch style {
            case "bar":  return PercentageBarWidget(icon: icon(), percentage: percentage, tintColor: tint)
            case "vbar": return VerticalBarWidget(icon: icon(), percentage: percentage, tintColor: tint)
            default:     return PercentageCircleWidget(icon: icon(), percentage: percentage, tintColor: tint)
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        #if RESOURCE_TEST
        Probe.drew()
        #endif
        content?.network?.draw(at: .zero, height: bounds.height)
        if gauges.isEmpty, content?.network == nil, let fallbackIcon,
           let ctx = NSGraphicsContext.current?.cgContext {
            drawTemplateIcon(fallbackIcon, in: NSRect(x: bounds.midX - 8, y: bounds.midY - 8,
                                                       width: 16, height: 16), ctx: ctx)
        }
        var x = gaugeOrigin
        for widget in gauges {
            widget.draw(at: NSPoint(x: x, y: 0), height: bounds.height)
            x += widget.widthForHeight(bounds.height) + layout.spacing
        }
    }
}
