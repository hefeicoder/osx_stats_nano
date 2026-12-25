import AppKit

private extension ProcessMetric {
    var labels: (title: String, heading: String, loading: String, idle: String) {
        switch self {
        case .cpu: return ("Top CPU processes", "Top CPU · 100% = one core", "Measuring CPU…", "No process data available")
        case .memory: return ("Top memory processes", "Top memory · Physical footprint", "Reading memory…", "No process data available")
        case .gpu: return ("Top GPU processes", "Top GPU · GPU time / elapsed time", "Measuring GPU…", "No recent GPU activity")
        case .download: return ("Top downloads", "Top downloads · External traffic", "Measuring downloads…", "No recent downloads")
        case .upload: return ("Top uploads", "Top uploads · External traffic", "Measuring uploads…", "No recent uploads")
        }
    }

    func format(_ value: Double) -> String {
        switch self {
        case .cpu, .gpu:
            return value > 0 && value < 0.05 ? "<0.1%" : String(format: "%.1f%%", value)
        case .memory:
            let mib = value / 1_048_576
            return mib >= 1024 ? String(format: "%.2f GiB", mib / 1024) : String(format: "%.0f MiB", mib)
        case .download, .upload:
            if value < 1 { return "<1 B/s" }
            if value < 1024 { return String(format: "%.0f B/s", value) }
            return NetworkThroughput.format(bytesPerSec: UInt64(value))
        }
    }
}

/// Only an open submenu samples processes. Parent menu validation is free of scans.
final class TopProcessesMenu: NSMenu, NSMenuDelegate {
    typealias Loader = (ProcessSampler, ProcessMetric, @escaping ProcessSampler.Completion) -> Void
    private let metric: ProcessMetric
    private let load: Loader
    private var request: ProcessSampler?

    init(_ metric: ProcessMetric, load: @escaping Loader = { $0.start($1, completion: $2) }) {
        self.metric = metric
        self.load = load
        super.init(title: metric.labels.title)
        delegate = self
        autoenablesItems = false
        minimumWidth = 292
    }

    required init(coder: NSCoder) { fatalError("TopProcessesMenu is built in code") }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard request == nil else { return }
        if numberOfItems == 0 {
            let heading = metric.labels.heading
            let header = addItem(withTitle: heading, action: nil, keyEquivalent: "")
            header.attributedTitle = NSAttributedString(string: heading, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.secondaryLabelColor
            ])
            for _ in 0..<ProcessSampler.limit { addItem(withTitle: "", action: nil, keyEquivalent: "") }
        }
        clearRows(message: metric.labels.loading)
    }

    private func clearRows(after count: Int = 0, message: String = "") {
        for (index, row) in items.dropFirst(1 + count).enumerated() {
            let title = index == 0 ? message : ""
            guard row.title != title else { continue }
            row.attributedTitle = nil
            row.toolTip = nil
            row.title = title
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard request == nil else { return }
        let sampler = ProcessSampler()
        request = sampler
        load(sampler, metric) { [weak self, weak sampler] results in
            guard let self, let sampler, self.request === sampler else { return }
            self.show(results)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        request = nil
    }

    private func show(_ readings: [ProcessReading]?) {
        guard let results = readings else {
            clearRows(message: "Process details unavailable")
            return
        }
        if results.count < ProcessSampler.limit {
            clearRows(after: results.count, message: results.isEmpty ? metric.labels.idle : "")
        }
        guard !results.isEmpty else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: 252)]
        let font = NSFont.menuFont(ofSize: 13)
        for (row, process) in zip(items.dropFirst(), results) {
            let value = metric.format(process.value)
            let name = displayName(process.name, font: font)
            // Each change to a live menu item can trigger an AppKit layout pass.
            let tooltip = "\(process.name) · PID \(process.pid)"
            if row.toolTip != tooltip { row.toolTip = tooltip }
            guard row.title != name + "\t" + value else { continue }
            let title = NSMutableAttributedString(string: name + "\t", attributes: [.font: font])
            title.append(NSAttributedString(string: value, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            ]))
            title.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: title.length))
            row.attributedTitle = title
        }
    }

    // Binary search avoids remeasuring a long name after removing each character.
    private func displayName(_ name: String, font: NSFont) -> String {
        func fits(_ text: String) -> Bool {
            (text as NSString).size(withAttributes: [.font: font]).width <= 156
        }
        if fits(name) { return name }
        var low = 0
        var high = name.count
        while high - low > 1 {
            let mid = (low + high) / 2
            if fits(String(name.prefix(mid))) {
                low = mid
            } else {
                high = mid
            }
        }
        return String(name.prefix(low)) + "…"
    }
}
