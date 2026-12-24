import Foundation

/// A drawing that performs instead of standing still. Its points depend on the time alone,
/// so a new act only needs a name and a function.
struct Act {
    let name: String
    /// Afterwards the drawing stays as it is.
    let duration: Double
    /// Around the middle of the scene, with y pointing up.
    let points: (Double) -> [CGPoint]

    // MARK: Turntable

    /// A DJ scratching while the song is being looked up.
    static let scratch = Act(name: "scratch", duration: 25) { turntable(angle: scratchAngle($0), shake: 1) }
    /// The record plays, then runs out.
    static let spin = Act(name: "spin", duration: 9) { turntable(angle: spinAngle($0), shake: 0) }

    /// Three quick back and forth moves, then the record is thrown forward.
    private static func scratchAngle(_ time: Double) -> Double {
        let length = 1.5, bar = (time / length).rounded(.down), t = time - bar * length
        let wiggle = t < 0.96 ? 0.95 * sin(2 * .pi * t / 0.32) * min(1, (0.96 - t) / 0.1) : 0
        let u = min(max((t - 0.9) / 0.6, 0), 1)
        return -(2 * .pi * (bar + u * u * (3 - 2 * u)) + wiggle)
    }

    private static func spinAngle(_ time: Double) -> Double {
        let speed = 2 * Double.pi * 0.6, slowing = 2.0, start = spin.duration - slowing
        guard time > start else { return -speed * time }
        let t = min(time - start, slowing)
        return -speed * (start + t - t * t / (2 * slowing))
    }

    /// One stroke: the arm down to the needle, around the edge, and in over two grooves to the
    /// label. The two steps inward are what makes the turning visible.
    private static func turntable(angle: Double, shake: CGFloat) -> [CGPoint] {
        let center = CGPoint(x: -11, y: 0), turn = 2 * Double.pi, needle = -0.22
        func on(_ radius: CGFloat, _ a: Double) -> CGPoint { center + CGPoint(x: radius * cos(a), y: radius * sin(a)) }
        func ring(_ radius: CGFloat, from a: Double, to b: Double) -> [CGPoint] {
            let count = max(2, Int(abs(b - a) * radius / 2))
            return (0...count).map { on(radius, a + (b - a) * Double($0) / Double(count)) }
        }
        /// The first time `a` comes up after a full turn from `start`.
        func after(_ start: Double, _ a: Double) -> Double {
            let rest = (a - start).truncatingRemainder(dividingBy: turn)
            return start + turn + (rest < 0 ? rest + turn : rest)
        }
        let first = after(needle, angle), second = after(first, angle + 2.3), end = second + turn
        let tip = on(51, needle), swing = shake * CGFloat(sin(angle * 2)) * 1.5
        let arm = Path.resample([CGPoint(x: 62, y: 54), CGPoint(x: 62, y: 12 + swing), tip], step: 2)
        return Path.soften(arm, sigma: 2.2) + ring(51, from: needle, to: first) + ring(33, from: first, to: second)
            + ring(13, from: second, to: end)
    }

    /// The record comes to a stop.
    static let stop = Act(name: "stop", duration: 2) { t in
        turntable(angle: -2 * Double.pi * 0.6 * (t - t * t / 4), shake: 0)
    }

    // MARK: Icons that move by themselves

    /// The moving version of an icon, if it has one.
    static func icon(_ name: String) -> Act? { icons[name] }

    private static let icons = Dictionary(uniqueKeysWithValues: [sun, cloud, umbrella, snow, calendar, bell].map { ($0.name, $0) })

    private static func still(_ name: String) -> [CGPoint] { (ShapeLibrary.shape(name)?.points ?? []).map { $0 * Scene.iconScale } }

    /// Fades in at the start and out at the end, so an act begins and ends as the plain icon.
    private static func calm(_ t: Double, _ duration: Double) -> CGFloat {
        CGFloat(min(1, t / 0.5) * min(1, max(0, (duration - t) / 1.6)))
    }

    private static func turned(_ points: [CGPoint], _ angle: CGFloat, around c: CGPoint = CGPoint(x: 0, y: 0)) -> [CGPoint] {
        let co = cos(angle), si = sin(angle)
        return points.map { CGPoint(x: ($0.x - c.x) * co - ($0.y - c.y) * si, y: ($0.x - c.x) * si + ($0.y - c.y) * co) + c }
    }

    /// The rays turn slowly and breathe.
    static let sun: Act = {
        let base = still("sun")
        return Act(name: "sun", duration: 10) { t in
            let slowing = 2.0, end = 10 - slowing, late = max(0, t - end)
            let angle = 0.5 * (min(t, end) + late - late * late / (2 * slowing))
            let size = 1 + 0.06 * calm(t, 10) * CGFloat(sin(t * 3))
            return turned(base, CGFloat(angle)).map { $0 * size }
        }
    }()

    static let cloud: Act = {
        let base = still("cloud")
        return Act(name: "cloud", duration: 9) { t in
            let much = calm(t, 9)
            return base.map { p in
                let puff = p.y > -8 ? 1 + 0.09 * much * CGFloat(sin(t * 2.2 + Double(p.x) * 0.06)) : 1
                return CGPoint(x: p.x + 8 * much * CGFloat(sin(t * 1.1)), y: p.y * puff)
            }
        }
    }()

    /// Drops run down the canopy and fall from its tips while the umbrella sways.
    static let umbrella: Act = {
        let base = still("umbrella"), tip = base.map { abs($0.x) }.max() ?? 60, foot = CGPoint(x: 0, y: -40)
        return Act(name: "umbrella", duration: 11) { t in
            let much = calm(t, 11)
            let wet = base.map { p -> CGPoint in
                guard abs(p.x) > 2, p.y > -6 else { return p }
                let along = Double(abs(p.x) / tip), side = p.x > 0 ? 0.17 : 0
                var lift = 0.0
                for k in 0..<3 {
                    let drop = (t * 0.75 + Double(k) / 3 + side).truncatingRemainder(dividingBy: 1)
                    lift += 6 * exp(-pow((along - drop) / 0.06, 2)) * sin(.pi * drop)
                }
                let fall = (t * 2.25 + side * 3).truncatingRemainder(dividingBy: 1)
                let hang = 13 * exp(-pow(Double(tip - abs(p.x)) / 3.5, 2)) * sin(.pi * pow(fall, 1.6))
                let up = (p - CGPoint(x: 0, y: -2)).unit
                return p + up * (much * CGFloat(lift)) - CGPoint(x: 0, y: much * CGFloat(hang))
            }
            return turned(wet, 0.06 * much * CGFloat(sin(t * 1.7)), around: foot)
        }
    }()

    /// Tumbles like a falling flake.
    static let snow: Act = {
        let base = still("snow")
        return Act(name: "snow", duration: 10) { t in
            let much = calm(t, 10)
            let drift = CGPoint(x: 9 * sin(t * 1.2), y: 6 * sin(t * 2.1)) * much
            return turned(base, 0.55 * much * CGFloat(sin(t * 0.9))).map { $0 + drift }
        }
    }()

    /// Three pages turn over the top.
    static let calendar: Act = {
        let base = still("calendar"), top: CGFloat = 19.2, side: CGFloat = 50.4, height: CGFloat = 69.6
        return Act(name: "calendar", duration: 3.6) { t in
            let u = min(t, 3.599).truncatingRemainder(dividingBy: 1.2) / 1.2
            // Full length at first, upright halfway, then over the top and out of sight.
            let hang = t >= 3.6 ? 1 : u < 0.55 ? CGFloat(cos(u / 0.55 * .pi / 2)) : -0.55 * CGFloat(sin((u - 0.55) / 0.45 * .pi))
            let edge = side * (1 + 0.16 * CGFloat(sin(.pi * u))), low = top - height * hang
            let page = [CGPoint(x: side, y: top), CGPoint(x: edge, y: low), CGPoint(x: -edge, y: low), CGPoint(x: -side, y: top)]
            return base + Path.resample(page, step: 2)
        }
    }()

    static let bell: Act = {
        let base = still("bell")
        return Act(name: "bell", duration: 4) { t in
            turned(base, 0.34 * calm(t, 4) * CGFloat(sin(t * 10)), around: CGPoint(x: 0, y: 50))
        }
    }()

    // MARK: Volume

    static let louder = wave("louder", from: 7, to: 40), quieter = wave("quieter", from: 40, to: 6)

    private static func wave(_ name: String, from: Double, to: Double) -> Act {
        Act(name: name, duration: 2.8) { t in
            let u = min(t / 2, 1), height = from + (to - from) * u * u * (3 - 2 * u)
            return Path.sample(140) { x in
                let p = Double(x) * 2 - 1
                return CGPoint(x: 64 * p, y: height * cos(p * .pi / 2) * sin(p * 9 + t * 8))
            }
        }
    }

    // MARK: Wheel of fortune

    /// Spins, slows down and stops at a random place.
    static func wheel() -> Act {
        let total = 5 * 2 * Double.pi + Double.random(in: 0..<(2 * .pi))
        return Act(name: "wheel", duration: 3.6) { t in
            let u = 1 - pow(1 - min(t / 3.6, 1), 3), angle = -total * u, turn = 2 * Double.pi, top = Double.pi / 2
            let center = CGPoint(x: 0, y: -8), radius = 50.0
            func on(_ a: Double) -> CGPoint { center + CGPoint(x: radius * cos(a), y: radius * sin(a)) }
            func rim(_ a: Double, _ b: Double) -> [CGPoint] {
                let count = max(2, Int(abs(b - a) * radius / 2))
                return (0...count).map { on(a + (b - a) * Double($0) / Double(count)) }
            }
            // The pointer flicks when a spoke passes.
            let flick = CGFloat(4 * (1 - u) * sin(angle * 6)), pointer = [CGPoint(x: -9 + flick, y: 62), CGPoint(x: 9 + flick, y: 62), on(top)]
            let rest = (angle - top).truncatingRemainder(dividingBy: turn / 6), first = top + turn + (rest < 0 ? rest + turn / 6 : rest)
            var points = Path.resample([pointer[2], pointer[0], pointer[1], pointer[2]], step: 2) + rim(top, first), a = first
            for k in 0..<3 {
                points += Path.resample([on(a), on(a + .pi)], step: 2)
                a += .pi
                if k < 2 { points += rim(a, a + turn / 6); a += turn / 6 }
            }
            return points
        }
    }

    // MARK: Hourglass

    /// `done` goes from 0 to 1.
    static func hourglass(_ done: Double, isRunning: Bool = true) -> Act {
        Act(name: "hourglass", duration: 0.1) { _ in
            func wall(_ y: Double) -> Double { 3 + 29 * pow(min(abs(y), 42) / 42, 1.4) }
            func edge(_ from: Double, _ to: Double, _ side: Double) -> [CGPoint] {
                (0...24).map { let y = from + (to - from) * Double($0) / 24; return CGPoint(x: side * wall(y), y: y) }
            }
            let left = 1 - min(max(done, 0), 1), level = 38 * pow(left, 0.7), pile = 34 * pow(1 - left, 0.7), foot = 30 * min(1, 0.35 + 0.65 * (1 - left))
            var points = [CGPoint(x: -32, y: 52), CGPoint(x: 32, y: 52)] + edge(42, -42, 1)
            points += [CGPoint(x: 32, y: -52), CGPoint(x: -32, y: -52)] + edge(-42, 42, -1) + [CGPoint(x: -32, y: 52)]
            points += edge(42, level, -1) + [CGPoint(x: 0, y: level - 5 * left), CGPoint(x: wall(level), y: level), CGPoint(x: 0, y: level - 5 * left)]
            points += [CGPoint(x: 0, y: -50 + pile), CGPoint(x: foot, y: -50), CGPoint(x: -foot, y: -50), CGPoint(x: 0, y: -50 + pile)]
            return Path.resample(points, step: 2)
        }
    }
}

/// A way across the screen. Afterwards the next scene brings the line home.
struct Trip {
    let duration: Double
    /// Starts together with the drawing.
    var sound: Sounds?
    /// The line's points in screen coordinates, from the time, its home and the whole area.
    let points: (Double, CGPoint, CGRect) -> [CGPoint]

    private static func ease(_ value: Double) -> CGFloat {
        let t = min(max(value, 0), 1)
        return CGFloat(t * t * (3 - 2 * t))
    }

    private static func placed(_ shape: [CGPoint], at p: CGPoint, turnedBy a: CGFloat) -> [CGPoint] {
        shape.map { CGPoint(x: $0.x * cos(a) - $0.y * sin(a), y: $0.x * sin(a) + $0.y * cos(a)) + p }
    }

    /// The magnifying glass looks over the screen until the answer is there.
    static let search: Trip = {
        let glass = (ShapeLibrary.shape("search")?.points ?? []).map { $0 * Scene.iconScale }
        return Trip(duration: 60) { t, home, area in
            let over = CGPoint(x: area.midX + area.width * 0.3 * sin(t * 0.9 + 0.8), y: area.midY + area.height * 0.26 * sin(t * 1.45))
            return placed(glass, at: home + (over - home) * ease(t / 1.6), turnedBy: 0.22 * CGFloat(sin(t * 1.9)))
        }
    }()

    /// A paper plane flies over to `window`, circles and comes back.
    static func plane(to window: CGRect) -> Trip {
        let plane = (ShapeLibrary.shape("plane")?.points ?? []).map { $0 * Scene.iconScale }
        return Trip(duration: 3) { t, home, _ in
            func at(_ time: Double) -> CGPoint {
                let u = min(max(time / 3, 0), 1), out = CGFloat(pow(sin(.pi * u), 2)), a = 2 * Double.pi * 2 * u
                let ring = CGPoint(x: 0.24 * window.width * sin(a), y: 0.2 * window.height * (1 - cos(a)))
                return home + (CGPoint(x: window.midX, y: window.midY - 0.15 * window.height) - home) * out + ring * out
            }
            let way = at(t + 0.03) - at(t - 0.03), heading = way.length > 0.5 ? atan2(way.y, way.x) : 0.71
            // The nose of the drawing points up to the right.
            let start = ease(t / 0.35) * ease((3 - t) / 0.35)
            var bend = heading - 0.71
            while bend > .pi { bend -= 2 * .pi }
            while bend < -.pi { bend += 2 * .pi }
            return placed(plane, at: at(t), turnedBy: bend * start)
        }
    }

    /// A pen writes across a text field.
    static func pen(in field: CGRect) -> Trip {
        let body = Path.resample([(0, 0), (4, 13), (38, 55), (48, 47), (13, 6), (0, 0)].map { CGPoint(x: $0.0, y: $0.1) }, step: 2)
        let start = CGPoint(x: field.minX + 8, y: min(field.midY, field.maxY - 6)), length = min(max(field.width - 30, 30), 230)
        return Trip(duration: 0.8) { t, _, _ in
            let written = Path.sample(110) { u in
                let x = Double(u) * Double(length) * min(max(t / 0.8, 0.02), 1)
                return start + CGPoint(x: x, y: 5 * sin(x * 0.42) + 2.5 * sin(x * 0.17))
            }
            return written + placed(body, at: written[written.count - 1], turnedBy: 0.1 * CGFloat(sin(t * 24)))
        }
    }

    /// Shoots up, bursts and glitters down.
    static let firework = Trip(duration: 2.1, sound: .firework) { t, home, area in
        let room = home.y + 240 < area.maxY - 130
        let way = room ? CGPoint(x: 0, y: 240) : (CGPoint(x: area.midX, y: area.midY) - home).unit * 300
        let burst = home + way, launch = 0.6
        if t < launch {
            let head = ease(t / launch)
            return Path.sample(50) { u in
                let along = max(0, head - 0.3 * (1 - u) * min(1, head * 3))
                let side = CGPoint(x: -way.y, y: way.x).unit * (4 * sin(u * 9 + t * 30))
                return home + way * along + side
            }
        }
        let u = (t - launch) / (2.1 - launch), rays = 14
        let outer = 125 * (1 - pow(1 - u, 3)), inner = 118 * pow(u, 0.9) * (1 - pow(1 - u, 2))
        var points: [CGPoint] = []
        for k in 0...rays {
            let a = 2 * Double.pi * Double(k) / Double(rays) + 0.2, long = k % 2 == 0 ? 1 : 0.74
            func at(_ r: Double) -> CGPoint { burst + CGPoint(x: r * long * cos(a), y: r * long * sin(a) - 46 * u * u) }
            points += [at(inner * 0.55), at(outer), at(inner * 0.55)]
        }
        return Path.resample(points, step: 4)
    }
}
