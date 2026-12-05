// Draws the Sundown app icon and writes Icon/icon-1024.png and Icon/AppIcon.icns.
// Run from the repo root: swift Icon/make-icon.swift
import AppKit

let size = 1024
let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Icon")

func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

let sunYellow = c(1.0, 0.84, 0.42)
let face = c(0.82, 0.45, 0.25)
let gold = c(1, 0.84, 0.42, 0.55)

func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)).fill()
}

func verticalGradient(bottom: NSColor, top: NSColor, in rect: NSRect) {
    NSGradient(colors: [bottom, top])!.draw(in: rect, angle: 90)
}

/// Radial glow that fades to nothing, with no visible rim.
func softGlow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: NSColor) {
    let a = color.alphaComponent
    let colors = [a, a * 0.45, a * 0.12, 0].map { color.withAlphaComponent($0).cgColor } as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 0.35, 0.7, 1])!
    NSGraphicsContext.current!.cgContext.drawRadialGradient(
        gradient, startCenter: CGPoint(x: x, y: y), startRadius: 0,
        endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
}

/// A closed, relaxed eye: a downward arc with lashes perpendicular to it.
func closedEye(cx: CGFloat, cy: CGFloat, width w: CGFloat, line: CGFloat, _ color: NSColor) {
    let p0 = NSPoint(x: cx - w / 2, y: cy), p3 = NSPoint(x: cx + w / 2, y: cy)
    let p1 = NSPoint(x: cx - w * 0.3, y: cy - w * 0.32), p2 = NSPoint(x: cx + w * 0.3, y: cy - w * 0.32)
    color.setStroke()
    let arc = NSBezierPath()
    arc.move(to: p0)
    arc.curve(to: p3, controlPoint1: p1, controlPoint2: p2)
    arc.lineWidth = line
    arc.lineCapStyle = .round
    arc.stroke()

    func point(_ t: CGFloat) -> NSPoint {
        let u = 1 - t
        return NSPoint(x: u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x,
                       y: u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y)
    }
    for t in [0.18, 0.34, 0.5, 0.66, 0.82] as [CGFloat] {
        let a = point(t - 0.01), b = point(t + 0.01), m = point(t)
        var nx = b.y - a.y, ny = -(b.x - a.x)
        let len = (nx * nx + ny * ny).squareRoot()
        nx /= len; ny /= len
        let lash = NSBezierPath()
        lash.move(to: NSPoint(x: m.x + nx * line * 0.4, y: m.y + ny * line * 0.4))
        lash.line(to: NSPoint(x: m.x + nx * w * 0.14, y: m.y + ny * w * 0.14))
        lash.lineWidth = line * 0.75
        lash.lineCapStyle = .round
        lash.stroke()
    }
}

func draw() {
    // macOS icon grid: 824 px rounded square centred on a 1024 canvas
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185).addClip()
    let horizon: CGFloat = 430

    // Dusk sky with the first stars
    verticalGradient(bottom: c(1.0, 0.62, 0.40), top: c(0.33, 0.20, 0.50), in: tile)
    softGlow(512, 440, 470, c(1, 0.78, 0.45, 0.7))
    let stars: [(CGFloat, CGFloat, CGFloat)] = [(250, 820, 9), (340, 760, 6), (700, 840, 7), (790, 770, 10),
                                                (600, 880, 5), (180, 700, 5), (860, 690, 6)]
    for (x, y, r) in stars { circle(x, y, r, c(1, 0.97, 0.88, 0.9)) }

    // Sleepy sun sinking into the sea, only the closed eyes still above water
    circle(512, horizon - 30, 260, sunYellow)
    let eyeY = horizon + 90
    closedEye(cx: 425, cy: eyeY, width: 120, line: 18, face)
    closedEye(cx: 599, cy: eyeY, width: 120, line: 18, face)
    circle(372, eyeY - 68, 36, c(1.0, 0.55, 0.50, 0.45))
    circle(652, eyeY - 68, 36, c(1.0, 0.55, 0.50, 0.45))

    // Sea with the sun's reflection
    verticalGradient(bottom: c(0.10, 0.22, 0.42), top: c(0.30, 0.38, 0.62),
                     in: NSRect(x: 0, y: 0, width: 1024, height: horizon))
    gold.setFill()
    for (y, w) in zip([395, 360, 325, 290, 255] as [CGFloat], [440, 340, 240, 150, 80] as [CGFloat]) {
        NSBezierPath(roundedRect: NSRect(x: 512 - w / 2, y: y, width: w, height: 14), xRadius: 7, yRadius: 7).fill()
    }
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
draw()
NSGraphicsContext.restoreGraphicsState()

let master = dir.appendingPathComponent("icon-1024.png")
try! rep.representation(using: .png, properties: [:])!.write(to: master)

// .iconset with every size macOS asks for, then pack it into .icns
func run(_ tool: String, _ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    try! p.run()
    p.waitUntilExit()
}
let iconset = dir.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        run("/usr/bin/sips", ["-z", "\(base * scale)", "\(base * scale)", master.path,
                              "--out", iconset.appendingPathComponent(name).path])
    }
}
run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", dir.appendingPathComponent("AppIcon.icns").path])
try! FileManager.default.removeItem(at: iconset)
print("Wrote Icon/icon-1024.png and Icon/AppIcon.icns")
