import Foundation

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    var length: CGFloat { hypot(x, y) }
    var unit: CGPoint { let l = length; return l > 0 ? self * (1 / l) : CGPoint(x: 1, y: 0) }
}

/// Helpers for paths stored as lists of points.
enum Path {
    static func sample(_ count: Int, _ f: (CGFloat) -> CGPoint) -> [CGPoint] {
        (0...count).map { f(CGFloat($0) / CGFloat(count)) }
    }

    static func arc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ from: CGFloat, _ to: CGFloat) -> [CGPoint] {
        sample(60) { u in
            let a = (from + (to - from) * u) * .pi / 180
            return CGPoint(x: x + r * cos(a), y: y + r * sin(a))
        }
    }

    static func bezier(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ count: Int = 40) -> [CGPoint] {
        sample(count) { t in
            let u = 1 - t
            return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t)
        }
    }

    /// Distance from the start to every point.
    static func lengths(_ p: [CGPoint]) -> [CGFloat] {
        var result: [CGFloat] = [0]
        result.reserveCapacity(p.count)
        for i in p.indices.dropFirst() { result.append(result[i - 1] + (p[i] - p[i - 1]).length) }
        return result
    }

    static func point(_ p: [CGPoint], _ lengths: [CGFloat], at distance: CGFloat) -> CGPoint {
        var low = 0, high = lengths.count - 1
        let s = min(max(distance, 0), lengths[high])
        while high - low > 1 {
            let middle = (low + high) / 2
            if lengths[middle] <= s { low = middle } else { high = middle }
        }
        let span = lengths[high] - lengths[low]
        return span > 0 ? p[low] + (p[high] - p[low]) * ((s - lengths[low]) / span) : p[low]
    }

    static func slice(_ p: [CGPoint], _ lengths: [CGFloat], from: CGFloat, to: CGFloat) -> [CGPoint] {
        var result = [point(p, lengths, at: from)]
        for i in p.indices where lengths[i] > from && lengths[i] < to { result.append(p[i]) }
        result.append(point(p, lengths, at: to))
        return result
    }

    static func resample(_ p: [CGPoint], step: CGFloat = 1.8) -> [CGPoint] {
        let l = lengths(p), total = l[l.count - 1]
        return sample(max(2, Int((total / step).rounded()))) { point(p, l, at: $0 * total) }
    }

    /// Rounds corners. End points stay where they are.
    static func soften(_ p: [CGPoint], sigma: CGFloat = 2.4) -> [CGPoint] {
        let reach = Int((sigma * 2.5).rounded(.up))
        return p.indices.map { i in
            var sum = CGPoint.zero, weight: CGFloat = 0
            let m = min(reach, i, p.count - 1 - i)
            for j in -m...m {
                let w = exp(-CGFloat(j * j) / (2 * sigma * sigma))
                sum = sum + p[i + j] * w
                weight += w
            }
            return sum * (1 / weight)
        }
    }

    static func normals(_ p: [CGPoint]) -> [CGPoint] {
        p.indices.map { i in
            let d = (p[min(p.count - 1, i + 5)] - p[max(0, i - 5)]).unit
            return CGPoint(x: -d.y, y: d.x)
        }
    }

    /// Parses the absolute SVG commands M L H V C S Q into points.
    static func svg(_ text: String) -> [CGPoint] {
        var result: [CGPoint] = [], control: CGPoint?
        let scanner = Scanner(string: text)
        scanner.charactersToBeSkipped = CharacterSet(charactersIn: " ,")
        let commands = CharacterSet(charactersIn: "MLHVCSQ")
        while let command = scanner.scanCharacters(from: commands)?.last {
            var n: [CGFloat] = []
            while let value = scanner.scanDouble() { n.append(CGFloat(value)) }
            var i = 0
            func next() -> CGPoint { defer { i += 2 }; return CGPoint(x: n[i], y: n[i + 1]) }
            let size = ["H": 1, "V": 1, "C": 6, "S": 4, "Q": 4][command] ?? 2
            while i + size <= n.count {
                let here = result.last ?? .zero
                switch command {
                case "H": result.append(CGPoint(x: n[i], y: here.y)); i += 1; control = nil
                case "V": result.append(CGPoint(x: here.x, y: n[i])); i += 1; control = nil
                case "C", "S":
                    let first = command == "C" ? next() : here * 2 - (control ?? here)
                    let second = next(), end = next()
                    result += bezier(here, first, second, end).dropFirst()
                    control = second
                case "Q":
                    let c = next(), end = next()
                    result += bezier(here, here + (c - here) * (2 / 3), end + (c - end) * (2 / 3), end).dropFirst()
                    control = nil
                default: result.append(next()); control = nil
                }
            }
        }
        return result
    }
}
