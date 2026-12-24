import Foundation

/// A living line. The head finds the way to the next shape and draws it; the rest of
/// the body follows the same path, sways a little, then settles.
final class Line {
    enum Feel {
        static let sway: CGFloat = 0.2
        static let tailLag: CGFloat = 0.056
        static let speed: CGFloat = 1.3
    }

    private(set) var body: [CGPoint]
    /// 1 while travelling (thin tail), 0 once the shape is formed (even width).
    private(set) var taper: CGFloat = 0
    /// 0...1 progress of the current move.
    private(set) var progress: CGFloat = 1
    private var move: Move?

    init(body: [CGPoint]) { self.body = Path.resample(body) }

    /// Travels to a shape given in the same coordinates as the body. `snappy` is for
    /// small quick changes such as clock digits.
    func go(to points: [CGPoint], loop: Shape.Loop?, snappy: Bool, delay: Double, now: Double, pace: CGFloat = 1) {
        move = Move(from: Path.resample(body), to: points, loop: loop, snappy: snappy, start: now + delay, taper: taper, pace: pace)
        progress = 0
    }

    func jump(to points: [CGPoint], loop: Shape.Loop?) {
        move = nil
        progress = 1
        taper = 0
        body = loop.map { Self.visible(points, $0) } ?? points
    }

    func translate(by d: CGPoint) {
        body = body.map { $0 + d }
        move?.translate(by: d)
    }

    /// Lets a looping line come to rest.
    func rest() { move?.targetSpeed = 0 }

    /// Advances to `now`. Returns false once nothing is moving any more.
    func step(_ now: Double) -> Bool {
        guard let move else { return false }
        guard let frame = move.frame(now) else { return true }
        body = frame.body
        taper = frame.taper
        progress = frame.progress
        if frame.isFinished { self.move = nil }
        return !frame.isFinished
    }

    fileprivate static func visible(_ points: [CGPoint], _ loop: Shape.Loop) -> [CGPoint] {
        let l = Path.lengths(points)
        return Path.slice(points, l, from: 0, to: l[l.count - 1] * loop.coverage)
    }

    fileprivate static func ease(_ value: CGFloat) -> CGFloat {
        let t = min(max(value, 0), 1)
        return t < 0.5 ? 2 * t * t : 1 - pow(2 - 2 * t, 2) / 2
    }
}

private final class Move {
    struct Frame { let body: [CGPoint], taper: CGFloat, progress: CGFloat, isFinished: Bool }

    var targetSpeed: CGFloat
    private var path: [CGPoint]
    private let normals: [CGPoint], lengths: [CGFloat]
    private var passed: [CGFloat]            // when the head went by, in ms, or -1
    private let oldLength: CGFloat, newLength: CGFloat, loopLength: CGFloat
    private let targetStart: CGFloat, total: CGFloat
    private let start: Double, duration: CGFloat, firstTaper: CGFloat, snappy: Bool
    private var arrival: CGFloat?
    private var travelled: CGFloat = 0, loopSpeed: CGFloat = 0, last: CGFloat = 0

    init(from old: [CGPoint], to points: [CGPoint], loop: Shape.Loop?, snappy: Bool, start: Double, taper: CGFloat, pace: CGFloat) {
        let target = loop.map { Line.visible(points, $0) } ?? points
        let link = Move.link(old, target, tight: snappy)
        // Two extra laps give a looping line room to slide before it wraps around.
        let tail = loop == nil ? target : points + points.dropFirst()
        path = old + link.dropFirst() + tail.dropFirst()
        lengths = Path.lengths(path)
        normals = Path.normals(path)
        oldLength = Path.lengths(old).last!
        newLength = Path.lengths(target).last!
        loopLength = loop == nil ? 0 : Path.lengths(points).last!
        targetStart = lengths[old.count + link.count - 2]
        total = targetStart + newLength
        targetSpeed = loop?.speed ?? 0
        let known = oldLength
        passed = lengths.map { $0 <= known ? 0 : -1 }
        duration = pace * (snappy ? 620 * Line.Feel.speed : min(max(total * 4, 1400), 2700))
        self.start = start
        self.snappy = snappy
        firstTaper = taper
    }

    func translate(by d: CGPoint) { path = path.map { $0 + d } }

    func frame(_ now: Double) -> Frame? {
        let ms = CGFloat(now - start) * 1000 * Line.Feel.speed
        guard ms >= 0 else { return nil }
        let t = ms / duration, rise = 1 - exp(-ms / 180)
        let pulse = t < 1 ? 0.016 * sin(t * .pi * 7) * pow(sin(.pi * t), 2) : 0
        var head = oldLength + min(max(Line.ease(t / 0.86) + pulse, 0), 1) * (total - oldLength)
        var tail = Line.ease((t - Line.Feel.tailLag) / 0.86) * (total - newLength)
        tail = max(0, min(tail, head - min(oldLength, newLength) * 0.7))
        if t >= 1, arrival == nil {
            arrival = ms
            for i in passed.indices where passed[i] < 0 { passed[i] = ms }
        }
        let rested = arrival.map { (ms - $0) / 1000 } ?? 0

        var wrapped: CGFloat = 0
        if loopLength > 0, arrival != nil {
            let dt = min(max((ms - last) / 1000, 0), 0.1)
            loopSpeed += (targetSpeed - loopSpeed) * (1 - exp(-dt * 1.5))
            travelled += loopSpeed * dt
            let along = travelled.truncatingRemainder(dividingBy: loopLength)
            wrapped = travelled - along
            tail = targetStart + along
            head = tail + newLength
        }
        last = ms

        let seconds = ms / 1000, calm = 0.13 * exp(-rested / 0.8)
        // Quick changes end perfectly still, so nothing is drawn between two of them.
        let steady = snappy ? 1 - Line.ease((t - 0.5) / 0.5) : 1
        var points = path
        for i in path.indices where lengths[i] > tail - 4 && lengths[i] < head + 4 {
            if passed[i] < 0, lengths[i] <= head { passed[i] = ms }
            let age = passed[i] < 0 ? 0 : ms - passed[i]
            let amount = rise * Line.Feel.sway * (exp(-age / 520) + calm) * steady
            points[i] = path[i] + normals[i] * (amount * sway(lengths[i] + wrapped, seconds))
        }
        let taper: CGFloat = snappy ? 0
            : t < 0.55 ? firstTaper + (1 - firstTaper) * Line.ease(t / 0.25) : 1 - Line.ease((t - 0.55) / 0.4)
        let still = loopLength == 0 || (targetSpeed == 0 && loopSpeed < 0.5)
        return Frame(body: Path.slice(points, lengths, from: tail, to: head), taper: taper,
                     progress: min(t, 1), isFinished: arrival != nil && still && (snappy || rested > 3))
    }

    private func sway(_ s: CGFloat, _ t: CGFloat) -> CGFloat {
        6.2 * sin(s * 0.039 + t * 4.1) + 3.1 * sin(s * 0.082 + t * 7.3 + 1.7) + 1.4 * sin(s * 0.026 - t * 2.3 + 0.6)
    }

    /// A smooth path from the head of one shape to the start of the next.
    private static func link(_ old: [CGPoint], _ new: [CGPoint], tight: Bool) -> [CGPoint] {
        let a = old[old.count - 1], b = new[0], distance = (b - a).length
        let leave = (a - old[max(0, old.count - 7)]).unit, enter = (new[min(6, new.count - 1)] - b).unit
        let handle = tight ? max(18, distance * 0.5) : min(max(46, distance * 0.6), 320)
        let curve = Path.bezier(a, a + leave * handle, b - enter * handle, b, 120)
        guard !tight else { return Path.resample(curve) }
        // Long trips get more bends, so the line slithers instead of flying straight.
        let bends = max(1, (distance / 260).rounded()), height = min(8 + distance / 70, 22)
        let normals = Path.normals(curve)
        return Path.resample(curve.indices.map { i in
            let t = CGFloat(i) / 120
            return curve[i] + normals[i] * (height * pow(sin(.pi * t), 2) * sin(t * .pi * 2 * bends))
        })
    }
}
