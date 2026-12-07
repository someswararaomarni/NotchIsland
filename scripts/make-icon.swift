// Draws app icon "A · Glowing island" and writes a PNG.  swift scripts/make-icon.swift out.png [size]
import AppKit

let out = CommandLine.arguments[1]
let S = CGFloat(Double(CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "1024")!)
let k = S / 220   // design is on a 220 grid
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)   // top-left origin like the SVG
func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x*k, y: y*k, width: w*k, height: h*k) }
func col(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: a)
}

// Squircle background with vertical gradient (macOS icon grid: 824/1024 body, 100 px margin).
let body = r(10, 10, 200, 200)
let squircle = CGPath(roundedRect: body, cornerWidth: 46*k, cornerHeight: 46*k, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 6*k), blur: 10*k, color: col(0x000000, 0.35))
ctx.addPath(squircle); ctx.setFillColor(col(0x0b0c14)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState(); ctx.addPath(squircle); ctx.clip()
let bg = CGGradient(colorsSpace: cs, colors: [col(0x2b2f45), col(0x0b0c14)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: 10*k), end: CGPoint(x: 0, y: 210*k), options: [])
// soft top sheen
let sheen = CGGradient(colorsSpace: cs, colors: [col(0xffffff, 0.10), col(0xffffff, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(sheen, startCenter: CGPoint(x: 110*k, y: 20*k), startRadius: 0, endCenter: CGPoint(x: 110*k, y: 20*k), endRadius: 150*k, options: [])
ctx.restoreGState()
ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 0.5*k, dy: 0.5*k), cornerWidth: 45.5*k, cornerHeight: 45.5*k, transform: nil))
ctx.setStrokeColor(col(0xffffff, 0.12)); ctx.setLineWidth(1*k); ctx.strokePath()

// Island pill
ctx.addPath(CGPath(roundedRect: r(45, 62, 130, 48), cornerWidth: 24*k, cornerHeight: 24*k, transform: nil))
ctx.setFillColor(col(0x000000)); ctx.fillPath()
// live dot (warm gradient)
ctx.saveGState()
ctx.addEllipse(in: r(62, 76, 20, 20)); ctx.clip()
let dot = CGGradient(colorsSpace: cs, colors: [col(0xff9a6a), col(0xff5e7e)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(dot, start: CGPoint(x: 62*k, y: 76*k), end: CGPoint(x: 82*k, y: 96*k), options: [])
ctx.restoreGState()
// equaliser
for (x, y, h) in [(136.0, 78.0, 16.0), (144.0, 72.0, 28.0), (152.0, 80.0, 12.0), (160.0, 75.0, 22.0)] {
    ctx.addPath(CGPath(roundedRect: r(CGFloat(x), CGFloat(y), 4, CGFloat(h)), cornerWidth: 2*k, cornerHeight: 2*k, transform: nil))
}
ctx.setFillColor(col(0x5ac8fa)); ctx.fillPath()

// Glowing light line
let line = CGGradient(colorsSpace: cs, colors: [col(0x5ac8fa, 0), col(0x5ac8fa), col(0xbf5af2, 0)] as CFArray, locations: [0, 0.5, 1])!
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 10*k, color: col(0x5ac8fa, 0.9))
ctx.addPath(CGPath(roundedRect: r(62, 120, 96, 4), cornerWidth: 2*k, cornerHeight: 2*k, transform: nil)); ctx.clip()
ctx.drawLinearGradient(line, start: CGPoint(x: 62*k, y: 0), end: CGPoint(x: 158*k, y: 0), options: [])
ctx.restoreGState()
// glow halo
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 16*k, color: col(0x5ac8fa, 0.55))
ctx.setFillColor(col(0x5ac8fa, 0.25))
ctx.addPath(CGPath(roundedRect: r(80, 121, 60, 2), cornerWidth: 1*k, cornerHeight: 1*k, transform: nil)); ctx.fillPath()
ctx.restoreGState()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
