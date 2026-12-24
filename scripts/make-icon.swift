import AppKit
import CoreImage
// Draws the app icon: swift scripts/make-icon.swift <output png> <size>
// A line of neon comes over the sea, goes around the setting sun once and on along the water.
let a = CommandLine.arguments, size = Int(a[2])!
let space = CGColorSpace(name: CGColorSpace.displayP3)!
let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let unit = CGFloat(size) / 1024
c.scaleBy(x: unit, y: unit)
func col(_ h: Int, _ al: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: al) }
func grad(_ s: [(Int, CGFloat, CGFloat)]) -> CGGradient { CGGradient(colorsSpace: space, colors: s.map { col($0.0, $0.1) } as CFArray, locations: s.map { $0.2 })! }
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func fall(_ g: CGGradient, _ y0: CGFloat, _ y1: CGFloat) { c.drawLinearGradient(g, start: P(512, y0), end: P(512, y1), options: []) }
let shape = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 24 * unit, color: col(0, 0.35)); c.addPath(shape); c.setFillColor(col(0x1B1130)); c.fillPath(); c.restoreGState()
c.saveGState(); c.addPath(shape); c.clip()
func bez(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) -> [CGPoint] {
    (0...120).map { let t = CGFloat($0) / 120, u = 1 - t
        return P(u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x, u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y) }
}
var pts: [CGPoint] = []
func neon(_ width: CGFloat, _ stops: [Int], core: CGFloat = 0.30) {
    func mix(_ t: CGFloat) -> CGColor {
        let x = min(max(t, 0), 0.9999) * CGFloat(stops.count - 1), i = Int(x), f = x - CGFloat(i)
        func ch(_ h: Int, _ s: Int) -> CGFloat { CGFloat(h >> s & 255) / 255 }
        func m(_ s: Int) -> CGFloat { ch(stops[i], s) + (ch(stops[i+1], s) - ch(stops[i], s)) * f }
        return CGColor(srgbRed: m(16), green: m(8), blue: m(0), alpha: 1)
    }
    func along(_ w: CGFloat, _ alpha: CGFloat) {
        for i in 1..<pts.count { c.setLineCap(.round); c.setLineWidth(w); c.setStrokeColor(mix(CGFloat(i) / CGFloat(pts.count)).copy(alpha: alpha)!); c.move(to: pts[i-1]); c.addLine(to: pts[i]); c.strokePath() }
    }
    // Glow: the line itself, blurred, so that no steps are visible.
    let ctx = CIContext(options: [.workingColorSpace: space])
    let layer = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    layer.scaleBy(x: unit, y: unit); layer.setLineCap(.round); layer.setLineWidth(width * 1.25)
    for i in 1..<pts.count { layer.setStrokeColor(mix(CGFloat(i) / CGFloat(pts.count))); layer.move(to: pts[i-1]); layer.addLine(to: pts[i]); layer.strokePath() }
    let whole = CGRect(x: 0, y: 0, width: size, height: size), source = CIImage(cgImage: layer.makeImage()!)
    for (radius, al) in [(CGFloat(58), CGFloat(0.55)), (22, 0.6)] {
        let soft = ctx.createCGImage(source.clampedToExtent().applyingGaussianBlur(sigma: Double(radius * unit)), from: whole, format: .RGBA8, colorSpace: space)!
        c.saveGState(); c.setAlpha(al); c.setBlendMode(.screen); c.draw(soft, in: CGRect(x: 0, y: 0, width: 1024, height: 1024)); c.restoreGState()
    }
    along(width, 1)
    let line = CGMutablePath(); line.addLines(between: pts)
    c.saveGState(); c.setLineCap(.round); c.setLineJoin(.round); c.setStrokeColor(col(0xFFF6EA, 0.96)); c.setLineWidth(width * core); c.setShadow(offset: .zero, blur: 12 * unit, color: col(0xFFFFFF, 0.7)); c.addPath(line); c.strokePath(); c.restoreGState()
}
fall(grad([(0x160D2C, 1, 0), (0x33174F, 1, 0.45), (0x5C1F5E, 1, 0.66), (0x0C1430, 1, 0.661), (0x0A0F24, 1, 1)]), 924, 100)
c.saveGState(); c.clip(to: CGRect(x: 100, y: 380, width: 824, height: 600)); c.addEllipse(in: CGRect(x: 512 - 190, y: 330, width: 380, height: 380)); c.clip()
fall(grad([(0xFFD36B, 1, 0), (0xFF963D, 1, 0.45), (0xFF3F8E, 1, 1)]), 710, 360)
c.setFillColor(col(0x4A1B58)); for (y, h) in [(CGFloat(398), CGFloat(20)), (440, 15), (480, 11), (518, 7)] { c.fill(CGRect(x: 300, y: y, width: 424, height: h)) }
c.restoreGState()
pts = bez(P(100, 384), P(210, 384), P(330, 300), P(470, 330)) + bez(P(470, 330), P(700, 380), P(800, 560), P(720, 690)) + bez(P(720, 690), P(640, 810), P(400, 810), P(310, 680)) + bez(P(310, 680), P(210, 520), P(330, 320), P(560, 322)) + bez(P(560, 322), P(700, 324), P(800, 384), P(924, 384))
neon(38, [0x2CD5D0, 0x5CB8FF, 0xFF6FB0, 0xFFC45A, 0xFF7FA8, 0x2CD5D0], core: 0.36)
c.addPath(shape); c.setLineWidth(5); c.replacePathWithStrokedPath(); c.clip()
fall(grad([(0xFFFFFF, 0.30, 0), (0xFFFFFF, 0.03, 0.5), (0xFFFFFF, 0.10, 1)]), 924, 100)
c.restoreGState()
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
