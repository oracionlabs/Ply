import AppKit

enum Brand {
    static let name = "Ply"
    static let company = "OracionLabs"
    static var tagline: String { L10n.t("⌘Tab for every window") }
    static var productLine: String { L10n.t("A free OracionLabs product") }
    static let siteURL = URL(string: "https://oracionlabs.com/ply/")!
    static let githubURL = URL(string: "https://github.com/oracionlabs/Ply")!

    /// Signal blue — matches oracionlabs.com
    static let primary = NSColor(srgbRed: 0.145, green: 0.345, blue: 0.898, alpha: 1) // #2558E5
    static let primaryDark = NSColor(srgbRed: 0.098, green: 0.275, blue: 0.773, alpha: 1) // #1946C5
    static let accent = NSColor(srgbRed: 0.784, green: 0.392, blue: 0.118, alpha: 1) // #C8641E
    static let ink = NSColor(srgbRed: 0.090, green: 0.125, blue: 0.200, alpha: 1) // #172033

    static var markImage: NSImage {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return drawnMark(size: 128)
    }

    /// Template menu-bar glyph (monochrome).
    static func menuBarImage(warning: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 1.5, dy: 1.5)
            if warning {
                // Simple bang for not-ready state
                let path = NSBezierPath(
                    roundedRect: NSRect(x: 7.5, y: 3, width: 3, height: 8),
                    xRadius: 1,
                    yRadius: 1
                )
                NSColor.black.setFill()
                path.fill()
                NSBezierPath(ovalIn: NSRect(x: 7.5, y: 12.5, width: 3, height: 3)).fill()
                return true
            }

            // Mini strip + preview — reads as Ply even at 18px
            NSColor.black.setFill()
            let chip: CGFloat = 4.2
            let gap: CGFloat = 1.4
            var x = inset.minX
            for i in 0..<3 {
                let alpha: CGFloat = i == 0 ? 1 : (i == 1 ? 0.55 : 0.3)
                NSColor.black.withAlphaComponent(alpha).setFill()
                NSBezierPath(
                    roundedRect: NSRect(x: x, y: inset.maxY - chip - 1, width: chip, height: chip),
                    xRadius: 0.8,
                    yRadius: 0.8
                ).fill()
                x += chip + gap
            }
            NSColor.black.setFill()
            NSBezierPath(
                roundedRect: NSRect(
                    x: inset.minX,
                    y: inset.minY,
                    width: inset.width,
                    height: inset.height - chip - 3
                ),
                xRadius: 1.2,
                yRadius: 1.2
            ).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawnMark(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            Brand.primary.setFill()
            NSBezierPath(roundedRect: rect, xRadius: size * 0.22, yRadius: size * 0.22).fill()

            let unit = size / 128
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, alpha: CGFloat = 1) {
                NSColor.white.withAlphaComponent(alpha).setFill()
                NSBezierPath(
                    roundedRect: NSRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit),
                    xRadius: 4 * unit,
                    yRadius: 4 * unit
                ).fill()
            }
            // AppKit y grows up — flip y from SVG top-left space
            func fy(_ y: CGFloat, _ h: CGFloat) -> CGFloat { 128 - y - h }
            r(22, fy(28, 28), 28, 28)
            r(56, fy(28, 28), 28, 28, alpha: 0.55)
            r(90, fy(28, 28), 16, 28, alpha: 0.28)
            r(22, fy(64, 40), 84, 40)
            Brand.primaryDark.withAlphaComponent(0.45).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: 30 * unit, y: fy(72, 24) * unit, width: 48 * unit, height: 24 * unit),
                xRadius: 3 * unit,
                yRadius: 3 * unit
            ).fill()
            Brand.accent.setFill()
            NSBezierPath(
                roundedRect: NSRect(x: 112 * unit, y: fy(28, 76) * unit, width: 6 * unit, height: 76 * unit),
                xRadius: 1.5 * unit,
                yRadius: 1.5 * unit
            ).fill()
            return true
        }
    }
}
