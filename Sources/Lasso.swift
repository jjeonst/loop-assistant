import Foundation

/// The line as a lasso: it swings, flies past the edge of the screen, catches something there
/// and pulls it in. All points are worked out from the time alone.
struct Lasso {
    static let swing = 0.75, flight = 0.5, grip = 0.12, pull = 0.95
    static let duration = swing + flight + grip + pull

    /// Where the rope is held, and where the catch belongs.
    let hand: CGPoint, frame: CGRect
    /// How far away the catch starts. Negative is to the left.
    let distance: CGFloat
    private let isFromLeft: Bool

    init(hand: CGPoint, frame: CGRect, in area: CGRect) {
        self.hand = hand
        self.frame = frame
        // It comes from the side away from the hand, so it is pulled closer.
        isFromLeft = frame.midX <= hand.x
        distance = isFromLeft ? area.minX - frame.maxX - 30 : area.maxX - frame.minX + 30
    }

    /// How far the catch is from its place, for this moment.
    func offset(at time: Double) -> CGFloat {
        let t = min(max((time - Lasso.swing - Lasso.flight - Lasso.grip) / Lasso.pull, 0), 1)
        // Quick at first, slowing down, with a slight overshoot.
        let c = 0.7, u = t - 1
        return distance * CGFloat(1 - (1 + (c + 1) * u * u * u + c * u * u))
    }

    func points(at time: Double) -> [CGPoint] {
        let flown = Lasso.ease((time - Lasso.swing) / Lasso.flight)
        let turn = 2 * Double.pi * 2 * min(time, Lasso.swing) / Lasso.swing
        let above = hand + CGPoint(x: 26 * cos(turn), y: 52 + 7 * sin(turn))
        let far = CGPoint(x: frame.midX + offset(at: time), y: frame.midY)
        let center = above + (far - above) * flown + CGPoint(x: 0, y: 110 * sin(.pi * flown) * 0.6)

        // The noose: a small spinning loop that opens up and closes around the catch.
        let lean = CGFloat(0.35 * sin(turn)) * (1 - flown)
        let box = outline(around: center), count = box.count
        var noose: [CGPoint] = []
        for (i, corner) in box.enumerated() {
            let angle = 2 * Double.pi * Double(i) / Double(count - 1) + 0.5
            let flat = CGPoint(x: 46 * cos(angle) * (isFromLeft ? 1 : -1), y: 15 * sin(angle))
            let ring = center + CGPoint(x: flat.x * cos(lean) - flat.y * sin(lean), y: flat.x * sin(lean) + flat.y * cos(lean))
            noose.append(ring + (corner - ring) * pow(flown, 1.6))
        }

        // The rope, slack while flying and taut while pulling.
        let knot = noose[0], way = knot - hand, length = max(way.length, 1), across = CGPoint(x: -way.y, y: way.x) * (1 / length)
        let pulling = min(max((time - Lasso.swing - Lasso.flight) / Lasso.grip, 0), 1)
        let slack = CGFloat(22 * (1 - flown) + 46 * sin(.pi * flown) + 5 * pulling * exp(-3 * max(time - 1.4, 0)))
        let rope = (0..<60).map { i -> CGPoint in
            let u = Double(i) / 60
            return hand + way * CGFloat(u) + across * (slack * CGFloat(sin(.pi * u) * sin(u * 5 + time * 9)))
        }
        return rope + noose
    }

    /// A rounded frame the size of the catch, starting at the upper corner that faces the hand.
    private func outline(around center: CGPoint) -> [CGPoint] {
        let r = CGRect(x: center.x - frame.width / 2, y: center.y - frame.height / 2, width: frame.width, height: frame.height)
        return Lasso.outline(of: r, isMirrored: !isFromLeft, count: max(120, Int((r.width + r.height) / 6)))
    }

    static func outline(of r: CGRect, isMirrored: Bool, count: Int) -> [CGPoint] {
        let c = min(16, r.width / 2, r.height / 2)
        var points = [CGPoint(x: r.maxX, y: r.maxY - c)]
        points += Path.arc(r.maxX - c, r.maxY - c, c, 0, 90) + Path.arc(r.minX + c, r.maxY - c, c, 90, 180)
        points += Path.arc(r.minX + c, r.minY + c, c, 180, 270) + Path.arc(r.maxX - c, r.minY + c, c, 270, 360)
        points.append(points[0])
        if isMirrored { points = points.map { CGPoint(x: r.minX + r.maxX - $0.x, y: $0.y) } }
        let lengths = Path.lengths(points), total = lengths[lengths.count - 1]
        return Path.sample(count) { Path.point(points, lengths, at: $0 * total) }
    }

    private static func ease(_ value: Double) -> CGFloat {
        let t = min(max(value, 0), 1)
        return CGFloat(t * t * (3 - 2 * t))
    }
}
