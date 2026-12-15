import AppKit

/// A single snapshot. Inspecting the parent menu or validating shortcuts never samples.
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
        for (index, row) in items.dropFirst().enumerated() {
            row.attributedTitle = nil
            row.toolTip = nil
            row.title = index == 0 ? (metric == .cpu ? "Measuring CPU…" : "Reading memory…") : ""
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard request == nil else { return }
        let sampler = ProcessSampler()
        request = sampler
        load(sampler, metric) { [weak self] results in self?.show(results) }
    }

    func menuDidClose(_ menu: NSMenu) {
        request = nil
    }

    private func show(_ results: [ProcessReading]) {
        guard !results.isEmpty else {
            item(at: 1)?.title = "No process data available"
            return
        }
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
            var name = process.name
            while !name.isEmpty && (name as NSString).size(withAttributes: [.font: font]).width > 156 {
                name.removeLast()
            }
            if name != process.name { name += "…" }
            let title = NSMutableAttributedString(string: name + "\t", attributes: [.font: font])
            title.append(NSAttributedString(string: value, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            ]))
            title.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: title.length))
            row.attributedTitle = title
            row.toolTip = "\(process.name) · PID \(process.pid)"
        }
    }
}
