// Bulucu uygulama simgesi üreticisi.
// Çalıştır:  swift make-icon.swift
// Çıktı:     /tmp/bulucu-icon/icon.iconset  →  `iconutil` ile Resources/AppIcon.icns
import AppKit

/// 1024×1024 mantıksal tuval üzerinde simgeyi çizer (mavi gradyanlı,
/// köşeleri yuvarlatılmış kare + beyaz büyüteç).
func drawIcon() {
    let rect = NSRect(x: 64, y: 64, width: 896, height: 896)
    let path = NSBezierPath(roundedRect: rect, xRadius: 200, yRadius: 200)
    let grad = NSGradient(colors: [
        NSColor(srgbRed: 0.36, green: 0.67, blue: 1.00, alpha: 1),
        NSColor(srgbRed: 0.05, green: 0.30, blue: 0.88, alpha: 1),
    ])!
    grad.draw(in: path, angle: -60)

    let lensCenter = NSPoint(x: 425, y: 615)
    let lensRadius: CGFloat = 225

    // Cam
    NSColor.white.withAlphaComponent(0.16).setFill()
    NSBezierPath(ovalIn: NSRect(x: lensCenter.x - lensRadius,
                                y: lensCenter.y - lensRadius,
                                width: lensRadius * 2,
                                height: lensRadius * 2)).fill()

    NSColor.white.setStroke()

    // Sap (sağ alta doğru, yuvarlatılmış uçlu)
    let handle = NSBezierPath()
    let start = NSPoint(x: lensCenter.x + lensRadius * 0.7071,
                        y: lensCenter.y - lensRadius * 0.7071)
    handle.move(to: start)
    handle.line(to: NSPoint(x: start.x + 170, y: start.y - 170))
    handle.lineWidth = 62
    handle.lineCapStyle = .round
    handle.stroke()

    // Halka
    let ring = NSBezierPath(ovalIn: NSRect(x: lensCenter.x - lensRadius,
                                           y: lensCenter.y - lensRadius,
                                           width: lensRadius * 2,
                                           height: lensRadius * 2))
    ring.lineWidth = 62
    ring.stroke()
}

func bitmap(_ px: Int) -> NSBitmapImageRep? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: px, height: px)
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let scale = CGFloat(px) / 1024.0
    ctx.cgContext.scaleBy(x: scale, y: scale)
    drawIcon()
    ctx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let dir = "/tmp/bulucu-icon/icon.iconset"
try? FileManager.default.createDirectory(atPath: dir,
                                         withIntermediateDirectories: true)
let named: [(String, Int)] = [
    ("icon_16.png", 16), ("icon_16@2x.png", 32),
    ("icon_32.png", 32), ("icon_32@2x.png", 64),
    ("icon_128.png", 128), ("icon_128@2x.png", 256),
    ("icon_256.png", 256), ("icon_256@2x.png", 512),
    ("icon_512.png", 512), ("icon_512@2x.png", 1024),
]
for (name, px) in named {
    guard let rep = bitmap(px),
          let data = rep.representation(using: .png, properties: [:])
    else {
        FileHandle.standardError.write("hata: \(name)\n".data(using: .utf8)!)
        exit(1)
    }
    try! data.write(to: URL(fileURLWithPath: dir + "/" + name))
}
print("iconset hazır: \(dir)")
