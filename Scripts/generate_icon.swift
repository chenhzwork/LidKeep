import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let fm = FileManager.default
try? fm.removeItem(at: iconsetURL)
try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )
    guard let bitmap = rep, let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context

    let cg = context.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // Squircle-like rounded background inset slightly for macOS dock/finder proportions
    let inset = s * 0.08
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = bgRect.width * 0.225
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    cg.saveGState()
    cg.addPath(bgPath)
    cg.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(red: 0.14, green: 0.18, blue: 0.24, alpha: 1.0),
        CGColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 1.0)
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            gradient,
            start: CGPoint(x: s / 2, y: bgRect.maxY),
            end: CGPoint(x: s / 2, y: bgRect.minY),
            options: []
        )
    }

    // Subtle radial glow behind green badge
    let glowCenter = CGPoint(x: s * 0.68, y: s * 0.36)
    let glowColors = [
        CGColor(red: 0.18, green: 0.85, blue: 0.45, alpha: 0.24),
        CGColor(red: 0.18, green: 0.85, blue: 0.45, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        cg.drawRadialGradient(
            glow,
            startCenter: glowCenter,
            startRadius: 0,
            endCenter: glowCenter,
            endRadius: s * 0.38,
            options: []
        )
    }
    cg.restoreGState()

    // Subtle border stroke on squircle
    cg.saveGState()
    cg.addPath(bgPath)
    cg.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14))
    cg.setLineWidth(max(1.0, s * 0.012))
    cg.strokePath()
    cg.restoreGState()

    // Laptop silhouette
    let screenWidth = s * 0.46
    let screenHeight = s * 0.31
    let screenX = (s - screenWidth) / 2.0
    let screenY = s * 0.37
    let strokeWidth = max(1.0, s * 0.036)

    let screenRect = CGRect(x: screenX, y: screenY, width: screenWidth, height: screenHeight)
    let screenPath = CGPath(roundedRect: screenRect, cornerWidth: s * 0.045, cornerHeight: s * 0.045, transform: nil)
    cg.saveGState()
    cg.addPath(screenPath)
    cg.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.08))
    cg.fillPath()
    cg.addPath(screenPath)
    cg.setStrokeColor(CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.96))
    cg.setLineWidth(strokeWidth)
    cg.strokePath()
    cg.restoreGState()

    // Laptop base
    let baseWidth = s * 0.62
    let baseHeight = max(2.0, s * 0.045)
    let baseRect = CGRect(x: (s - baseWidth) / 2.0, y: screenY - baseHeight - s * 0.028, width: baseWidth, height: baseHeight)
    let basePath = CGPath(roundedRect: baseRect, cornerWidth: baseHeight / 2.0, cornerHeight: baseHeight / 2.0, transform: nil)
    cg.saveGState()
    cg.addPath(basePath)
    cg.setFillColor(CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.96))
    cg.fillPath()
    cg.restoreGState()

    // Active green indicator badge
    let badgeDiameter = s * 0.21
    let badgeX = screenRect.maxX - badgeDiameter * 0.55
    let badgeY = screenRect.minY - badgeDiameter * 0.35
    let badgeRect = CGRect(x: badgeX, y: badgeY, width: badgeDiameter, height: badgeDiameter)

    // Dark cutout ring around badge
    let cutoutRect = badgeRect.insetBy(dx: -s * 0.032, dy: -s * 0.032)
    cg.saveGState()
    cg.setFillColor(CGColor(red: 0.08, green: 0.11, blue: 0.16, alpha: 1.0))
    cg.fillEllipse(in: cutoutRect)

    let badgePath = CGPath(ellipseIn: badgeRect, transform: nil)
    cg.addPath(badgePath)
    cg.clip()
    let dotColors = [
        CGColor(red: 0.32, green: 0.93, blue: 0.52, alpha: 1.0),
        CGColor(red: 0.12, green: 0.72, blue: 0.36, alpha: 1.0)
    ] as CFArray
    if let dotGradient = CGGradient(colorsSpace: colorSpace, colors: dotColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            dotGradient,
            start: CGPoint(x: badgeRect.midX, y: badgeRect.maxY),
            end: CGPoint(x: badgeRect.midX, y: badgeRect.minY),
            options: []
        )
    }
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, pixels) in specs {
    guard let data = renderIcon(size: pixels) else {
        fputs("Failed to render \(name)\n", stderr)
        exit(1)
    }
    try data.write(to: iconsetURL.appendingPathComponent(name))
}
print("Generated iconset at \(iconsetURL.path)")
