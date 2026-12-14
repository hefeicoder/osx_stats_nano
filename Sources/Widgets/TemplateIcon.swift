import AppKit

/// Keep one SF Symbol mask per widget. Resolve the menu bar color on every draw.
final class TemplateIcon {
    private let image: NSImage
    private var mask: CGImage?
    private var appearance: NSAppearance.Name?
    private var scale: CGFloat = 0

    init(_ image: NSImage) {
        self.image = image
    }

    func draw(in rect: NSRect, ctx: CGContext) {
        let current = NSAppearance.currentDrawing().name
        let currentScale = abs(ctx.ctm.a)
        if mask == nil || current != appearance || currentScale != scale {
            mask = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            appearance = current
            scale = currentScale
        }
        guard let mask else {
            image.draw(in: rect)
            return
        }
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        let bounds = CGRect(origin: .zero, size: rect.size)
        ctx.clip(to: bounds, mask: mask)
        NSColor.labelColor.setFill()
        ctx.fill(bounds)
        ctx.restoreGState()
    }
}
