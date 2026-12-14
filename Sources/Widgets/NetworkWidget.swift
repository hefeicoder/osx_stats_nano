import AppKit

/// Two fixed-width rows. Cache the font attributes and invariant measurements
/// once instead of allocating and measuring the same strings on every update.
final class NetworkWidget: StatusBarWidget {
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

    private static let downArrow = NSAttributedString(string: "↓", attributes: arrows)
    private static let upArrow = NSAttributedString(string: "↑", attributes: arrows)

    private struct Row {
        let rate: UInt64
        let value: NSAttributedString
        let offset: CGFloat

        init(_ rate: UInt64) {
            self.rate = rate
            let string = NetworkThroughput.format(bytesPerSec: rate)
            value = NSAttributedString(string: string, attributes: NetworkWidget.text)
            offset = NetworkWidget.width - ceil(value.size().width)
        }

        func draw(_ arrow: NSAttributedString, x: CGFloat, y: CGFloat) {
            arrow.draw(at: NSPoint(x: x, y: y))
            value.draw(at: NSPoint(x: x + offset, y: y))
        }
    }

    private var down = Row(0)
    private var up = Row(0)

    func update(_ network: NetworkThroughput) {
        if down.rate != network.bytesInPerSec { down = Row(network.bytesInPerSec) }
        if up.rate != network.bytesOutPerSec { up = Row(network.bytesOutPerSec) }
    }

    func widthForHeight(_ height: CGFloat) -> CGFloat { Self.width }

    func draw(at origin: NSPoint, height: CGFloat) {
        let top = origin.y + (height + 1) / 2
        down.draw(Self.downArrow, x: origin.x, y: top)
        up.draw(Self.upArrow, x: origin.x, y: top - Self.rowHeight - 1)
    }
}
