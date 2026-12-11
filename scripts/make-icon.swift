// Zeichnet das App-Icon (1024 px) und legt alle Größen im AppIcon-Set ab.
// Aufruf: swift scripts/make-icon.swift
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let context = NSGraphicsContext.current!.cgContext

// Hintergrund: randloses Quadrat, macOS legt die Icon-Form darüber.
let background = NSGradient(colors: [
    NSColor(srgbRed: 0.10, green: 0.11, blue: 0.22, alpha: 1),
    NSColor(srgbRed: 0.03, green: 0.03, blue: 0.08, alpha: 1),
])!
background.draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: -90)

// 3×3-Raster aus Kacheln wie auf dem Deck; drei Kacheln farbig (System, Licht, AI).
let grid: CGFloat = 600, gap: CGFloat = 44
let tile = (grid - 2 * gap) / 3
let origin = (size - grid) / 2
let accents: [Int: (NSColor, NSColor)] = [
    0: (NSColor(srgbRed: 1.00, green: 0.80, blue: 0.20, alpha: 1), NSColor(srgbRed: 1.00, green: 0.55, blue: 0.10, alpha: 1)),
    4: (NSColor(srgbRed: 0.30, green: 0.90, blue: 0.55, alpha: 1), NSColor(srgbRed: 0.10, green: 0.65, blue: 0.45, alpha: 1)),
    8: (NSColor(srgbRed: 0.70, green: 0.45, blue: 1.00, alpha: 1), NSColor(srgbRed: 0.40, green: 0.30, blue: 0.95, alpha: 1)),
]
for row in 0..<3 {
    for column in 0..<3 {
        let index = row * 3 + column
        let rect = NSRect(x: origin + CGFloat(column) * (tile + gap),
                          y: origin + CGFloat(2 - row) * (tile + gap),
                          width: tile, height: tile)
        let path = NSBezierPath(roundedRect: rect, xRadius: 38, yRadius: 38)
        if let (top, bottom) = accents[index] {
            context.saveGState()
            context.setShadow(offset: .zero, blur: 60, color: top.withAlphaComponent(0.55).cgColor)
            NSGradient(colors: [top, bottom])!.draw(in: path, angle: -90)
            context.restoreGState()
        } else {
            NSColor.white.withAlphaComponent(0.13).setFill()
            path.fill()
        }
    }
}
image.unlockFocus()

let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
let set = URL(fileURLWithPath: "WingDeck/Assets.xcassets/AppIcon.appiconset")
var entries: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let target = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: target)
        NSGraphicsContext.current?.imageInterpolation = .high
        rep.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        try! target.representation(using: .png, properties: [:])!.write(to: set.appending(path: name))
        entries.append(["idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)", "filename": name])
    }
}
let contents: [String: Any] = ["images": entries, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: set.appending(path: "Contents.json"))
print("Icon geschrieben: \(entries.count) Größen")
