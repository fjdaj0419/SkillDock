import AppKit

func ink(_ hex: String) -> NSColor {
    let value = Int(hex.dropFirst(), radix: 16)!
    return NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
                   blue: CGFloat(value & 255) / 255, alpha: 1)
}

let cobalt = ink("#0044FF")
let navy = ink("#0D2052")
let ice = ink("#DCE7FF")
let gridLine = ink("#EBF1FF")
let borderBlue = ink("#BFD4FF")

// Bold crisp geometric pixel-block letters for the macOS App Icon.
let wordmarkRows: [String] = [
    "BBBB.B..B.BBB.B...B..",
    "B....B.B...B..B...B..",
    "BBBB.BB....B..B...B..",
    "...B.B.B...B..B...B..",
    "BBBB.B..B.BBB.BBB.BBB"
]

// Detached rising sharp pixel particles above the wordmark.
let particleShiftY: CGFloat = -34.25
let particles: [(x: CGFloat, y: CGFloat, s: CGFloat, color: NSColor, hollow: Bool)] = [
    (210, 690, 34, cobalt, false),
    (264, 738, 24, ice, false),
    (316, 672, 20, navy, false),
    (358, 760, 28, cobalt, false),
    (430, 706, 18, cobalt, true),
    (520, 744, 30, ice, false),
    (610, 686, 22, navy, false),
    (680, 728, 36, cobalt, false),
    (742, 680, 26, cobalt, false),
    (778, 764, 32, navy, false)
]

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)

        // Crisp pure white architectural tile with subtle rounded macOS squircle.
        let tileRect = NSRect(x: 96, y: 96, width: 832, height: 832)
        let tile = NSBezierPath(roundedRect: tileRect, xRadius: 176, yRadius: 176)
        NSGraphicsContext.saveGraphicsState()
        tile.addClip()
        NSColor.white.setFill()
        tileRect.fill()

        // Architectural fine square grid.
        gridLine.setFill()
        for pos in stride(from: 160, through: 864, by: 64) {
            NSRect(x: CGFloat(pos), y: 96, width: 3, height: 832).fill()
            NSRect(x: 96, y: CGFloat(pos), width: 832, height: 3).fill()
        }

        // Floating crisp square pixel particles.
        for p in particles {
            let rect = NSRect(x: p.x, y: p.y + particleShiftY, width: p.s, height: p.s)
            if p.hollow {
                p.color.setStroke()
                let box = NSBezierPath(rect: rect.insetBy(dx: 2, dy: 2))
                box.lineWidth = 5
                box.stroke()
            } else {
                p.color.setFill()
                rect.fill()
            }
        }

        // Centered extruded voxel "SKILL" wordmark.
        let cell: CGFloat = 33
        let depth: CGFloat = 11
        let startX: CGFloat = 160
        let topY: CGFloat = 567.75
        for (ry, row) in wordmarkRows.enumerated() {
            for (rx, ch) in row.enumerated() where ch == "B" {
                let x = startX + CGFloat(rx) * cell
                let y = topY - CGFloat(ry) * cell
                // Deep navy extruded depth face.
                navy.setFill()
                NSRect(x: x + depth, y: y - depth, width: cell, height: cell).fill()
                // Crisp cobalt front block.
                cobalt.setFill()
                NSRect(x: x, y: y, width: cell - 1.5, height: cell - 1.5).fill()
            }
        }

        // Subtle hairline "DOCK" baseline squares bottom-left.
        navy.setFill()
        NSRect(x: 162, y: 204, width: 22, height: 22).fill()
        NSRect(x: 194, y: 204, width: 78, height: 10).fill()
        NSRect(x: 194, y: 220, width: 42, height: 6).fill()

        NSGraphicsContext.restoreGraphicsState()

        // Razor-crisp outer border so icon stands out on white Dock/Finder backgrounds.
        borderBlue.setStroke()
        tile.lineWidth = 10
        tile.stroke()

        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "")
        try rep.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: ".build/App.iconset/\(name).png"))
        NSGraphicsContext.current = nil
    }
}
