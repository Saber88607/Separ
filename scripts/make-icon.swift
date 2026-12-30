// Draws the app icon: swift scripts/make-icon.swift Resources/AppIcon.icns
import AppKit

func draw(_ size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: size / 1024); t.concat()

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.62, blue: 0.52, alpha: 1),
               ending: NSColor(srgbRed: 0.03, green: 0.32, blue: 0.40, alpha: 1))!.draw(in: tile, angle: -90)

    let shield = NSBezierPath()
    shield.move(to: NSPoint(x: 512, y: 800))
    shield.curve(to: NSPoint(x: 752, y: 712), controlPoint1: NSPoint(x: 585, y: 745), controlPoint2: NSPoint(x: 665, y: 716))
    shield.line(to: NSPoint(x: 752, y: 520))
    shield.curve(to: NSPoint(x: 512, y: 222), controlPoint1: NSPoint(x: 752, y: 380), controlPoint2: NSPoint(x: 640, y: 275))
    shield.curve(to: NSPoint(x: 272, y: 520), controlPoint1: NSPoint(x: 384, y: 275), controlPoint2: NSPoint(x: 272, y: 380))
    shield.line(to: NSPoint(x: 272, y: 712))
    shield.curve(to: NSPoint(x: 512, y: 800), controlPoint1: NSPoint(x: 359, y: 716), controlPoint2: NSPoint(x: 439, y: 745))
    shield.close()
    NSColor.white.setFill(); shield.fill()

    NSColor(srgbRed: 0.05, green: 0.42, blue: 0.44, alpha: 1).setStroke()
    let ring = NSBezierPath()
    ring.appendArc(withCenter: NSPoint(x: 512, y: 520), radius: 112, startAngle: 125, endAngle: 55)
    ring.move(to: NSPoint(x: 512, y: 660)); ring.line(to: NSPoint(x: 512, y: 540))
    ring.lineWidth = 48; ring.lineCapStyle = .round; ring.stroke()
    return rep.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let set = FileManager.default.temporaryDirectory.appendingPathComponent("Separ-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try draw(CGFloat(points)).write(to: set.appendingPathComponent("icon_\(points)x\(points).png"))
    try draw(CGFloat(points * 2)).write(to: set.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", output.path]
try tool.run(); tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
