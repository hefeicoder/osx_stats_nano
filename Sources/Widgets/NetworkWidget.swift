import AppKit

/// Two fixed-width rows. Cache the font attributes and invariant measurements
/// once instead of allocating and measuring the same strings on every update.
struct NetworkWidget: StatusBarWidget, Equatable {
    private static let text: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 9, weight: .regular),
        .foregroundColor: NSColor.labelColor,
    ]
    private static let arrows: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 9, weight: .medium),
        .foregroundColor: NSColor.labelColor,
    ]
    private static let rowHeight = ceil(("X" as NSString).size(withAttributes: text).height)
    private static let arrowWidth = ceil(("↓" as NSString).size(withAttributes: arrows).width)
    private static let fullWidth = arrowWidth + 3 + ceil(("1023 KB/s" as NSString).size(withAttributes: text).width)
    private static let compactWidth = arrowWidth + 4 + ceil(("999KB" as NSString).size(withAttributes: text).width)

    let down: String
    let up: String
    let width: CGFloat

    init(_ rates: NetworkThroughput, compact: Bool) {
        width = compact ? Self.compactWidth : Self.fullWidth
        down = Self.label(rates.bytesInPerSec, compact: compact)
        up = Self.label(rates.bytesOutPerSec, compact: compact)
    }

    private static let units = ["KB", "MB", "GB", "TB", "PB", "EB"]

    // Reserve at most five characters for a compact rate, including the unit.
    // The details menu always uses NetworkThroughput's full precision.
    private static func label(_ bytes: UInt64, compact: Bool) -> String {
        if !compact {
            let full = NetworkThroughput.format(bytesPerSec: bytes)
            if full.utf8.count <= 9 { return full }
        }
        var value = Double(bytes) / 1024
        var unit = 0
        while value >= 999.5 && unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        let number = unit > 0 && value < 9.95
            ? String(format: "%.1f", value)
            : String(Int(value.rounded(.toNearestOrEven)))
        return compact ? number + units[unit] : number + " " + units[unit] + "/s"
    }

    func widthForHeight(_ height: CGFloat) -> CGFloat { width }

    func draw(at origin: NSPoint, height: CGFloat) {
        let top = origin.y + (height + 1) / 2
        drawRow("↓", value: down as NSString, x: origin.x, y: top)
        drawRow("↑", value: up as NSString, x: origin.x, y: top - Self.rowHeight - 1)
    }

    private func drawRow(_ arrow: NSString, value: NSString, x: CGFloat, y: CGFloat) {
        let textWidth = ceil(value.size(withAttributes: Self.text).width)
        arrow.draw(at: NSPoint(x: x, y: y), withAttributes: Self.arrows)
        value.draw(at: NSPoint(x: x + width - textWidth, y: y), withAttributes: Self.text)
    }
}
