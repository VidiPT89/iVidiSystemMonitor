import AppKit
let size = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let rect = NSRect(x: 70, y: 70, width: 884, height: 884)
let background = NSBezierPath(roundedRect: rect, xRadius: 205, yRadius: 205)
NSGradient(starting: NSColor(calibratedRed: 0.12, green: 0.20, blue: 0.24, alpha: 1), ending: NSColor(calibratedRed: 0.025, green: 0.055, blue: 0.08, alpha: 1))!.draw(in: background, angle: -70)
NSColor.white.withAlphaComponent(0.06).setStroke()
for y in stride(from: 260, to: 800, by: 100) {
 let line = NSBezierPath(); line.move(to: NSPoint(x: 175, y: y)); line.line(to: NSPoint(x: 849, y: y)); line.lineWidth = 2; line.stroke()
}
let path = NSBezierPath()
let points: [(Double,Double)] = [(180,460),(330,460),(412,650),(500,300),(596,745),(676,460),(844,460)]
for (i,p) in points.enumerated() { if i == 0 { path.move(to: NSPoint(x:p.0,y:p.1)) } else { path.line(to: NSPoint(x:p.0,y:p.1)) } }
path.lineWidth = 39; path.lineCapStyle = .round; path.lineJoinStyle = .round
NSColor(calibratedRed: 0.27, green: 0.91, blue: 0.74, alpha: 1).setStroke(); path.stroke()
image.unlockFocus()
let data = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
try data.write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))
