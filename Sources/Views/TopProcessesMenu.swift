import AppKit

/// Only an open submenu samples processes. Parent menu validation is free of scans.
final class TopProcessesMenu: NSMenu, NSMenuDelegate {
    typealias Loader = (ProcessSampler, ProcessMetric, @escaping ([ProcessReading]) -> Void) -> Void
    private let metric: ProcessMetric
    private let load: Loader
    private var request: ProcessSampler?

    init(_ metric: ProcessMetric, load: @escaping Loader = { $0.start($1, completion: $2) }) {
        self.metric = metric
        self.load = load
        super.init(title: metric == .cpu ? "Top CPU processes" : "Top memory processes")
        delegate = self
        autoenablesItems = false
        minimumWidth = 292
    }

    required init(coder: NSCoder) { fatalError("TopProcessesMenu is built in code") }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard request == nil else { return }
        if numberOfItems == 0 {
            let heading = metric == .cpu ? "Top CPU · 100% = one core" : "Top memory · Physical footprint"
            let header = addItem(withTitle: heading, action: nil, keyEquivalent: "")
            header.attributedTitle = NSAttributedString(string: heading, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.secondaryLabelColor
            ])
            for _ in 0..<ProcessSampler.limit { addItem(withTitle: "", action: nil, keyEquivalent: "") }
        }
        clearRows(message: metric == .cpu ? "Measuring CPU…" : "Reading memory…")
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

    private func show(_ results: [ProcessReading]) {
        if results.count < ProcessSampler.limit {
            clearRows(after: results.count, message: results.isEmpty ? "No process data available" : "")
        }
        guard !results.isEmpty else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: 252)]
        let font = NSFont.menuFont(ofSize: 13)
        for (row, process) in zip(items.dropFirst(), results) {
            let value: String
            switch metric {
            case .cpu:
                value = String(format: "%.1f%%", process.value)
            case .memory:
                let mib = process.value / 1_048_576
                value = mib >= 1024 ? String(format: "%.2f GiB", mib / 1024) : String(format: "%.0f MiB", mib)
            }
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
