import AppKit

enum StatusIconRenderer {
    static func makeIcon(isOn: Bool, isOnAC: Bool, appearance: NSAppearance? = nil) -> NSImage {
        let size = NSSize(width: 22, height: 18)

        if !isOn {
            let image = NSImage(size: size, flipped: false) { rect in
                let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
                guard let symbol = NSImage(systemSymbolName: "laptopcomputer", accessibilityDescription: "LidKeep Off")?
                    .withSymbolConfiguration(symbolConfig) else {
                    return false
                }
                let symbolSize = symbol.size
                let drawRect = NSRect(
                    x: (rect.width - symbolSize.width) / 2.0 - 0.5,
                    y: (rect.height - symbolSize.height) / 2.0,
                    width: symbolSize.width,
                    height: symbolSize.height
                )
                symbol.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 0.65)
                return true
            }
            image.isTemplate = true
            return image
        }

        let dotColor: NSColor = isOnAC ? .systemGreen : .systemOrange

        let image = NSImage(size: size, flipped: false) { rect in
            let effectiveAppearance = appearance ?? NSAppearance.currentDrawing()
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
                guard let baseSymbol = NSImage(systemSymbolName: "laptopcomputer", accessibilityDescription: "LidKeep On")?
                    .withSymbolConfiguration(symbolConfig) else {
                    return
                }

                let symbolSize = baseSymbol.size
                let drawRect = NSRect(
                    x: (rect.width - symbolSize.width) / 2.0 - 1.0,
                    y: (rect.height - symbolSize.height) / 2.0,
                    width: symbolSize.width,
                    height: symbolSize.height
                )

                // Tint the symbol with labelColor so it stays crisp on both Light and Dark menu bars
                let tinted = NSImage(size: symbolSize, flipped: false) { symRect in
                    baseSymbol.draw(in: symRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                    NSColor.labelColor.setFill()
                    symRect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)

                // Draw crisp status dot with subtle cutout border at bottom-right
                let dotDiameter: CGFloat = 6.0
                let dotRect = NSRect(
                    x: rect.maxX - dotDiameter - 0.8,
                    y: 2.0,
                    width: dotDiameter,
                    height: dotDiameter
                )

                let borderRect = dotRect.insetBy(dx: -1.0, dy: -1.0)
                let borderPath = NSBezierPath(ovalIn: borderRect)
                NSGraphicsContext.current?.saveGraphicsState()
                NSGraphicsContext.current?.compositingOperation = .clear
                NSColor.black.setFill()
                borderPath.fill()
                NSGraphicsContext.current?.restoreGraphicsState()

                let dotPath = NSBezierPath(ovalIn: dotRect)
                dotColor.setFill()
                dotPath.fill()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
