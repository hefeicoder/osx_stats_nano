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
    private static let width = ceil(("↓" as NSString).size(withAttributes: arrows).width) + 3
        + ceil(("1023 KB/s" as NSString).size(withAttributes: text).width)

    let down: String
    let up: String

    func widthForHeight(_ height: CGFloat) -> CGFloat { Self.width }

    func draw(at origin: NSPoint, height: CGFloat) {
        let top = origin.y + (height + 1) / 2
        drawRow("↓", value: down as NSString, x: origin.x, y: top)
        drawRow("↑", value: up as NSString, x: origin.x, y: top - Self.rowHeight - 1)
    }

    private func drawRow(_ arrow: NSString, value: NSString, x: CGFloat, y: CGFloat) {
        let width = ceil(value.size(withAttributes: Self.text).width)
        arrow.draw(at: NSPoint(x: x, y: y), withAttributes: Self.arrows)
        value.draw(at: NSPoint(x: x + Self.width - width, y: y), withAttributes: Self.text)
    }
}
