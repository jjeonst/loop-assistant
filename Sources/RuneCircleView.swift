import AppKit

/// The rune circle. Core Animation does the work, so the app itself stays idle
/// between frames. Animations exist only while `isAnimating` is true.
final class RuneCircleView: NSView {
    private struct Ring {
        let layer: CALayer
        let secondsPerTurn: Double
        let direction: Double
    }

    private var rings: [Ring] = []
    private let core = CAGradientLayer()
    private let sparks = CAEmitterLayer()
    private let bright = NSColor(srgbRed: 1.0, green: 0.36, blue: 0.22, alpha: 1)
    private let deep = NSColor(srgbRed: 0.86, green: 0.07, blue: 0.10, alpha: 1)

    var isAnimating = false {
        didSet { if isAnimating != oldValue { isAnimating ? start() : stop() } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        build()
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    /// Speeds up and throws sparks for a moment.
    func burst() {
        guard isAnimating else { return }
        sparks.birthRate = 1
        setSpeed(4)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.sparks.birthRate = 0
            self?.setSpeed(1)
        }
    }

    // MARK: Building

    private func build() {
        let r = min(bounds.width, bounds.height) / 2 - 8

        core.type = .radial
        core.frame = CGRect(x: bounds.midX - r * 0.3, y: bounds.midY - r * 0.3, width: r * 0.6, height: r * 0.6)
        core.startPoint = CGPoint(x: 0.5, y: 0.5)
        core.endPoint = CGPoint(x: 1, y: 1)
        core.colors = [NSColor(srgbRed: 1, green: 0.86, blue: 0.74, alpha: 1).cgColor,
                       bright.cgColor, deep.withAlphaComponent(0.45).cgColor,
                       deep.withAlphaComponent(0).cgColor]
        core.locations = [0, 0.22, 0.55, 1]
        layer?.addSublayer(core)

        let outer = CGMutablePath()
        addCircle(outer, r)
        addCircle(outer, r * 0.80)
        addRing(outer, color: bright, width: 1.6, secondsPerTurn: 40, direction: 1)
        addRing(glyphs(count: 18, radius: r * 0.90, size: r * 0.095), color: bright, width: 1.5,
                secondsPerTurn: 40, direction: 1)

        let star = CGMutablePath()
        for k in 0..<3 { addPolygon(star, sides: 4, radius: r * 0.78, turn: Double(k) * .pi / 6) }
        addRing(star, color: deep, width: 1.2, secondsPerTurn: 28, direction: -1)

        let ticks = CGMutablePath()
        addCircle(ticks, r * 0.54)
        for i in 0..<48 {
            let a = Double(i) / 48 * 2 * .pi
            ticks.move(to: point(a, r * 0.54))
            ticks.addLine(to: point(a, r * (i % 4 == 0 ? 0.47 : 0.51)))
        }
        addRing(ticks, color: bright, width: 1.2, secondsPerTurn: 18, direction: 1)

        let inner = CGMutablePath()
        addPolygon(inner, sides: 3, radius: r * 0.44, turn: 0)
        addPolygon(inner, sides: 3, radius: r * 0.44, turn: .pi)
        addCircle(inner, r * 0.24)
        addRing(inner, color: bright, width: 1.2, secondsPerTurn: 14, direction: -1)

        let cell = CAEmitterCell()
        cell.contents = sparkImage()
        cell.birthRate = 90
        cell.lifetime = 0.8
        cell.lifetimeRange = 0.3
        cell.velocity = 45
        cell.velocityRange = 30
        cell.emissionRange = .pi * 2
        cell.scale = 0.35
        cell.scaleRange = 0.2
        cell.alphaSpeed = -1.2
        sparks.emitterShape = .circle
        sparks.emitterMode = .outline
        sparks.emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
        sparks.emitterSize = CGSize(width: r * 1.7, height: r * 1.7)
        sparks.renderMode = .additive
        sparks.birthRate = 0
        sparks.emitterCells = [cell]
        layer?.addSublayer(sparks)
    }

    private func addRing(_ path: CGPath, color: NSColor, width: CGFloat, secondsPerTurn: Double, direction: Double) {
        let shape = CAShapeLayer()
        shape.position = CGPoint(x: bounds.midX, y: bounds.midY)
        shape.path = path
        shape.strokeColor = color.cgColor
        shape.fillColor = nil
        shape.lineWidth = width
        shape.lineCap = .round
        layer?.addSublayer(shape)
        rings.append(Ring(layer: shape, secondsPerTurn: secondsPerTurn, direction: direction))
    }

    private func point(_ angle: Double, _ radius: CGFloat) -> CGPoint {
        CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
    }

    private func addCircle(_ path: CGMutablePath, _ r: CGFloat) {
        path.addEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
    }

    private func addPolygon(_ path: CGMutablePath, sides: Int, radius: CGFloat, turn: Double) {
        path.addLines(between: (0..<sides).map { point(Double($0) / Double(sides) * 2 * .pi + turn + .pi / 2, radius) })
        path.closeSubpath()
    }

    /// Original glyphs: a stem plus two strokes picked from a small set.
    private func glyphs(count: Int, radius: CGFloat, size s: CGFloat) -> CGPath {
        let strokes: [[(CGFloat, CGFloat)]] = [
            [(0, 1), (0.6, 0.4)], [(0, 0.3), (-0.6, 0.8)], [(0, -0.2), (0.6, -0.7)],
            [(-0.6, 0), (0.6, 0)], [(0, -1), (-0.6, -0.4)], [(-0.5, 0.5), (0.5, -0.1)],
            [(0, 0.5), (0.6, 0), (0, -0.5)],
        ]
        let result = CGMutablePath()
        for i in 0..<count {
            let angle = Double(i) / Double(count) * 2 * .pi
            let center = point(angle, radius)
            let place = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle - .pi / 2)
            let first = i % strokes.count
            let second = (first + 1 + (i / strokes.count + i) % (strokes.count - 1)) % strokes.count
            for line in [[(0, -1), (0, 1)], strokes[first], strokes[second]] {
                result.addLines(between: line.map { CGPoint(x: $0.0 * s * 0.6, y: $0.1 * s * 0.6) }, transform: place)
            }
        }
        return result
    }

    private func sparkImage() -> CGImage? {
        let side = 12
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(bright.cgColor)
        context.fillEllipse(in: CGRect(x: 2, y: 2, width: 8, height: 8))
        return context.makeImage()
    }

    // MARK: Animating

    private func start() {
        for ring in rings {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.byValue = ring.direction * 2 * .pi
            spin.duration = ring.secondsPerTurn
            spin.repeatCount = .infinity
            spin.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            ring.layer.add(spin, forKey: "spin")
        }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1
        pulse.toValue = 0.6
        pulse.duration = 2.2
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        core.add(pulse, forKey: "pulse")
    }

    private func stop() {
        setSpeed(1)
        rings.forEach { $0.layer.removeAllAnimations() }
        core.removeAllAnimations()
        sparks.birthRate = 0
    }

    /// Changes speed without making the rings jump.
    private func setSpeed(_ speed: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for ring in rings {
            let local = ring.layer.convertTime(CACurrentMediaTime(), from: nil)
            ring.layer.speed = speed
            ring.layer.beginTime = CACurrentMediaTime()
            ring.layer.timeOffset = local
        }
        CATransaction.commit()
    }
}
