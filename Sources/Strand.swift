import AppKit

/// One line and how it looks: a neon tube. From back to front it has a soft dark edge that
/// keeps it readable on bright wallpapers, a glow in its own colors, the tube, and a bright core.
final class Strand {
    /// The gradient's direction, so colors stay put while shapes change.
    struct Axis {
        var center = NSPoint.zero, half = NSPoint(x: 66, y: 60)
        func mix(_ other: Axis, _ t: CGFloat) -> Axis {
            Axis(center: center + (other.center - center) * t, half: half + (other.half - half) * t)
        }
    }

    let line: Line
    let layer = CALayer()
    var item: Scene.Item?
    var axisFrom: Axis, axisTo: Axis
    var label: CaptionView?
    /// The way out, from just inside the visible area to just outside.
    var out: [CGPoint]
    var width: CGFloat = 5.2

    private static let halo: [(extra: CGFloat, alpha: CGFloat)] = [
        (30, 0.035), (25, 0.045), (20, 0.06), (15.5, 0.08), (11.5, 0.11), (8, 0.15), (4.5, 0.22), (2, 0.35),
    ]
    private static let edge: (extra: CGFloat, alpha: CGFloat) = (6, 0.5)
    private static let core: (share: CGFloat, alpha: CGFloat) = (0.34, 0.62)

    private let border = CAShapeLayer(), glow = CAGradientLayer(), tube = CAGradientLayer(), shine = CAShapeLayer()
    private let glowMask = CALayer(), tubeMask = CAShapeLayer()
    private let rings: [CAShapeLayer]
    private var tubePath: CGPath?, middle: CGPath?

    init(out: [CGPoint]) {
        self.out = out
        line = Line(body: out.reversed())
        axisFrom = Axis(center: out[0])
        axisTo = axisFrom
        rings = Strand.halo.map { ring in
            let layer = CAShapeLayer()
            layer.strokeColor = NSColor(white: 0, alpha: ring.alpha).cgColor
            return layer
        }
        border.strokeColor = NSColor(white: 0.03, alpha: Strand.edge.alpha).cgColor
        shine.strokeColor = NSColor(white: 1, alpha: Strand.core.alpha).cgColor
        for shape in rings + [border, shine] {
            shape.fillColor = nil
            shape.lineCap = .round
            shape.lineJoin = .round
        }
        rings.forEach(glowMask.addSublayer)
        glow.mask = glowMask
        tube.mask = tubeMask
        [border, glow, tube, shine].forEach(layer.addSublayer)
    }

    func setColors(of theme: Theme) {
        tube.colors = theme.colors.map { $0.lit(atLeast: 0.72).cgColor }
        glow.colors = theme.colors.map { $0.lit(atLeast: 0.95).cgColor }
    }

    func remove() {
        layer.removeFromSuperlayer()
        label?.removeFromSuperview()
    }

    /// Draws the line along `points`. `isSimple` leaves out detail when many lines move at once.
    func draw(_ points: [CGPoint], axis: Axis, isSimple: Bool) {
        let middle = CGMutablePath()
        middle.addLines(between: points)
        let path = outline(points, middle: middle, parts: isSimple ? 14 : 40)
        let bounds = path.boundingBoxOfPath
        guard !bounds.isNull, bounds.width > 0, bounds.height > 0 else { return }
        self.middle = middle
        tubePath = path

        place(tube, in: bounds.insetBy(dx: -2, dy: -2).integral, axis)
        place(glow, in: bounds.insetBy(dx: -18, dy: -18).integral, axis)
        tubeMask.position = CGPoint(x: -tube.frame.minX, y: -tube.frame.minY)
        tubeMask.path = path
        glowMask.position = CGPoint(x: -glow.frame.minX, y: -glow.frame.minY)
        for (i, (ring, look)) in zip(rings, Strand.halo).enumerated() {
            ring.isHidden = isSimple && i % 2 == 0
            ring.lineWidth = width + look.extra
            ring.path = middle
        }
        border.lineWidth = width + Strand.edge.extra
        border.path = middle
        shine.lineWidth = width * Strand.core.share
        shine.path = middle
    }

    private func place(_ gradient: CAGradientLayer, in box: CGRect, _ axis: Axis) {
        func unit(_ p: NSPoint) -> CGPoint { CGPoint(x: (p.x - box.minX) / box.width, y: (p.y - box.minY) / box.height) }
        gradient.frame = box
        gradient.startPoint = unit(axis.center - axis.half)
        gradient.endPoint = unit(axis.center + axis.half)
    }

    /// The tube's outline: thinner toward the tail while travelling, even once settled.
    private func outline(_ points: [CGPoint], middle: CGPath, parts: Int) -> CGPath {
        func stroke(_ path: CGPath, _ width: CGFloat) -> CGPath {
            path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
        }
        let taper = line.taper
        guard taper >= 0.005 else { return stroke(middle, width) }
        let path = CGMutablePath(), count = points.count
        for part in 0..<parts {
            let from = part * (count - 1) / parts, to = max(from + 1, (part + 1) * (count - 1) / parts)
            guard to < count else { continue }
            let u = (CGFloat(part) + 0.5) / CGFloat(parts), piece = CGMutablePath()
            piece.addLines(between: Array(points[from...to]))
            path.addPath(stroke(piece, width * (1 - 0.45 * taper * (1 - pow(min(1, u / 0.4), 0.7)))))
        }
        return path
    }

    /// Development only: the same picture without the window server.
    func render(in context: CGContext) {
        guard let middle, let tubePath else { return }
        func fill(_ gradient: CAGradientLayer) {
            guard let colors = gradient.colors, let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ramp = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) else { return }
            let box = gradient.frame
            func point(_ p: CGPoint) -> CGPoint { CGPoint(x: box.minX + p.x * box.width, y: box.minY + p.y * box.height) }
            context.drawLinearGradient(ramp, start: point(gradient.startPoint), end: point(gradient.endPoint),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        func stroke(_ width: CGFloat, _ color: CGColor?) {
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(width)
            context.addPath(middle)
            if let color {
                context.setStrokeColor(color)
                context.strokePath()
            } else {
                context.replacePathWithStrokedPath()
                context.clip()
            }
        }
        stroke(border.lineWidth, border.strokeColor)
        for (ring, look) in zip(rings, Strand.halo) where !ring.isHidden {
            context.saveGState()
            context.setAlpha(look.alpha)
            stroke(width + look.extra, nil)
            fill(glow)
            context.restoreGState()
        }
        context.saveGState()
        context.addPath(tubePath)
        context.clip()
        fill(tube)
        context.restoreGState()
        stroke(shine.lineWidth, shine.strokeColor)
    }
}

private extension NSColor {
    /// The same hue, bright enough to read as light.
    func lit(atLeast brightness: CGFloat) -> NSColor {
        guard let color = usingColorSpace(.sRGB) else { return self }
        return NSColor(colorSpace: .sRGB, hue: color.hueComponent, saturation: color.saturationComponent,
                       brightness: max(color.brightnessComponent, brightness), alpha: 1)
    }
}
