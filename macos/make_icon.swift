// Draws the app icon (terracotta plate + olive leaf on cream) to a 1024px PNG.
import Cocoa

let size: CGFloat = 1024
let out = CommandLine.arguments[1]
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
func c(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
// macOS squircle-ish tile with standard 100px margin
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
c(0xFAF3E8).setFill(); NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185).fill()
// Plate
c(0xC1613A).setFill(); NSBezierPath(ovalIn: NSRect(x: 232, y: 232, width: 560, height: 560)).fill()
c(0xFBEBE1).setFill(); NSBezierPath(ovalIn: NSRect(x: 312, y: 312, width: 400, height: 400)).fill()
// Leaf
let leaf = NSBezierPath()
leaf.move(to: NSPoint(x: 410, y: 420))
leaf.curve(to: NSPoint(x: 620, y: 620), controlPoint1: NSPoint(x: 410, y: 560), controlPoint2: NSPoint(x: 500, y: 630))
leaf.curve(to: NSPoint(x: 410, y: 420), controlPoint1: NSPoint(x: 630, y: 500), controlPoint2: NSPoint(x: 560, y: 410))
c(0x6E7A47).setFill(); leaf.fill()
let vein = NSBezierPath(); vein.move(to: NSPoint(x: 395, y: 405)); vein.line(to: NSPoint(x: 600, y: 600))
vein.lineWidth = 14; vein.lineCapStyle = .round; c(0xFBEBE1).setStroke(); vein.stroke()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
