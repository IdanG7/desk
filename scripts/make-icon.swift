// Generates Support/desk.icns. Run: swift scripts/make-icon.swift
// The icon is drawn in code so the repository needs no binary design sources.
import AppKit

func render(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels)
    // macOS icon grid: content occupies ~80% with a continuous-corner rounded rect.
    let inset = s * 0.1
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = body.width * 0.225
    NSColor(calibratedWhite: 0.13, alpha: 1).setFill()
    NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius).fill()

    // Three panels: a wide "terminal" and two small widgets — the desk layout in miniature.
    let pad = body.width * 0.17
    let gap = body.width * 0.05
    let area = body.insetBy(dx: pad, dy: pad)
    let leftWidth = (area.width - gap) * 0.62
    let panelRadius = body.width * 0.045
    func panel(_ rect: NSRect, _ white: CGFloat) {
        NSColor(calibratedWhite: white, alpha: 1).setFill()
        NSBezierPath(roundedRect: rect, xRadius: panelRadius, yRadius: panelRadius).fill()
    }
    panel(NSRect(x: area.minX, y: area.minY, width: leftWidth, height: area.height), 0.86)
    let rightX = area.minX + leftWidth + gap
    let rightWidth = area.width - leftWidth - gap
    let halfHeight = (area.height - gap) / 2
    panel(NSRect(x: rightX, y: area.minY + halfHeight + gap, width: rightWidth, height: halfHeight), 0.50)
    panel(NSRect(x: rightX, y: area.minY, width: rightWidth, height: halfHeight), 0.32)

    // Prompt chevron and cursor in the terminal panel.
    let stroke = NSBezierPath()
    let unit = body.width * 0.06
    let origin = NSPoint(x: area.minX + unit * 1.1, y: area.maxY - unit * 2.9)
    stroke.move(to: NSPoint(x: origin.x, y: origin.y + unit))
    stroke.line(to: NSPoint(x: origin.x + unit, y: origin.y))
    stroke.line(to: NSPoint(x: origin.x, y: origin.y - unit))
    stroke.lineWidth = max(body.width * 0.028, 1)
    stroke.lineCapStyle = .round
    stroke.lineJoinStyle = .round
    NSColor(calibratedWhite: 0.13, alpha: 1).setStroke()
    stroke.stroke()
    NSColor(calibratedWhite: 0.13, alpha: 1).setFill()
    NSRect(x: origin.x + unit * 1.7, y: origin.y - unit * 1.05, width: unit * 1.6, height: max(body.width * 0.028, 1)).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("desk-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    try render(points * scale).write(to: iconset.appendingPathComponent(name))
}
let output = root.appendingPathComponent("Support/desk.icns")
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", "-o", output.path, iconset.path]
try task.run()
task.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
print(task.terminationStatus == 0 ? "Wrote \(output.path)" : "iconutil failed")
