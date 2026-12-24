import Foundation

/// One continuous stroke, centered on zero, with y pointing up.
struct Shape {
    /// For closed shapes the line keeps travelling around: how much of the loop it
    /// covers, and how fast it moves in points per second.
    struct Loop { let coverage: CGFloat, speed: CGFloat }

    let points: [CGPoint]
    let loop: Loop?
}

/// Every shape Loop can draw, by name. Add an entry here and any scene can use it.
enum ShapeLibrary {
    static func shape(_ name: String) -> Shape? { all[name] }

    private static let all: [String: Shape] = {
        var shapes: [String: Shape] = [:]
        // Definitions use y pointing down, like SVG.
        func add(_ name: String, _ points: [CGPoint], loop: Shape.Loop? = nil, rounding: CGFloat = 2.4) {
            let even = Path.resample(points.map { CGPoint(x: $0.x, y: -$0.y) }, step: 1.5)
            shapes[name] = Shape(points: loop == nil ? Path.soften(even, sigma: rounding) : even, loop: loop)
        }
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let turn = CGFloat.pi * 2

        // Actions
        add("wave", Path.svg("M-50 36C-40 0 -22 -46 -8 -8C4 30 20 24 50 -24"))
        add("listen", Path.arc(0, 0, 40, -60, 300), loop: .init(coverage: 0.86, speed: 26))
        add("think", Path.sample(200) { u in
            let a = u * turn - .pi / 2, k = 1 + sin(a) * sin(a)
            return p(54 * cos(a) / k, 66 * sin(a) * cos(a) / k)
        }, loop: .init(coverage: 0.72, speed: 95))
        add("search", Path.arc(-8, -10, 32, 45, 405) + [p(50, 48)])
        add("point", Path.svg("M-45 47L42 -49L-8 -42C10 -18 24 -10 48 -3C47 -20 48 -36 42 -49"))
        add("several", Path.sample(200) { u in
            p(-48 + 96 * u - 17 * sin(u * turn * 3), -20 * cos(u * turn * 3))
        })
        // Places and things
        add("pin", Path.svg("M0 48C-12 24 -34 8 -34 -14C-34 -34 -18 -48 0 -48C18 -48 34 -34 34 -14C34 8 12 24 0 48V0")
            + Path.arc(0, -14, 14, 90, -270), rounding: 1.4)
        add("route", Path.arc(-34, 32, 11, 270, -90)
            + Path.svg("M-34 21C-34 -8 -4 -4 0 4C6 18 34 14 34 -14V-20") + Path.arc(34, -32, 12, 90, 450), rounding: 1.6)
        add("calendar", Path.svg("M-42 -16H42V42H-42V-32H-20V-44V-32H20V-44V-32H42V-16"), rounding: 1.4)
        add("note", Path.svg("M-32 -46H32V46H-32V-46V-22H14H-32V0H14H-32V22H0"), rounding: 1.4)
        add("gear", Path.sample(320) { u in
            let a = u * turn, r = 38 + 7 * tanh(3 * sin(a * 8))
            return p(r * sin(a), r * cos(a))
        } + Path.arc(0, 0, 14, 90, -270), rounding: 1.2)
        add("play", Path.svg("M-28 -40L42 0L-28 40V-40"))
        add("music", Path.svg("M74 70C74 60 48 60 48 71C48 82 74 82 74 70V20L138 8V60C138 50 112 50 112 61C112 72 138 72 138 60")
            .map { $0 - p(93, 42) }, rounding: 1)
        add("window", Path.svg("M-48 -18H48V36H-48V-36H48V-18"), rounding: 1.6)
        add("picture", Path.svg("M-46 34V-34H46V34H-46L-16 -4L4 20L20 4L46 34"), rounding: 1.2)
        add("globe", Path.arc(0, 0, 43, 180, 540) + [p(43, 0)] + Path.arc(0, 0, 43, 0, 90)
            + Path.svg("M0 -43C-26 -26 -26 26 0 43C26 26 26 -26 0 -43"), rounding: 1.2)
        add("chart", Path.svg("M-48 34L-20 2L2 18L44 -32H22H44V-10"), rounding: 1.2)
        add("speaker", Path.svg("M18 -22C32 -9 32 9 18 22L-4 36V-36L-26 -14H-46V14H-26L-4 36"), rounding: 1.4)
        add("wifi", Path.arc(0, 36, 74, 225, 315) + Path.arc(0, 36, 49, 315, 225) + Path.arc(0, 36, 24, 225, 315)
            + [p(0, 36)], rounding: 1.6)
        add("bolt", Path.svg("M12 -48L-28 8H-2L-12 48L30 -12H4L12 -48"), rounding: 1.2)
        add("disk", Path.svg("M-38 -28C-38 -46 38 -46 38 -28C38 -10 -38 -10 -38 -28V28C-38 46 38 46 38 28V-28"), rounding: 1.4)
        // Topics
        add("book", Path.svg("M0 36C-14 25 -32 24 -48 30V-30C-32 -37 -14 -36 0 -26C14 -36 32 -37 48 -30V30C32 24 14 25 0 36V-26"), rounding: 1.4)
        add("bulb", Path.svg("M-14 26C-14 12 -34 4 -34 -16C-34 -36 -18 -48 0 -48C18 -48 34 -36 34 -16C34 4 14 12 14 26H-14V38C-8 48 8 48 14 38V26"), rounding: 1.4)
        add("person", Path.svg("M-42 44C-42 16 -22 9 -8 5C-28 -6 -26 -46 0 -46C26 -46 28 -6 8 5C22 9 42 16 42 44H-42"), rounding: 1.4)
        add("heart", Path.svg("M0 42C-20 24 -46 6 -46 -16C-46 -44 -10 -46 0 -20C10 -46 46 -44 46 -16C46 6 20 24 0 42"), rounding: 1.2)
        add("bowl", Path.svg("M-46 -2H46C46 26 26 40 0 40C-26 40 -46 26 -46 -2H0C-14 -16 12 -24 0 -42"), rounding: 1.4)
        add("cup", Path.svg("M-36 -20H22V16C22 40 -36 40 -36 16V-20H22C48 -22 48 14 22 12"), rounding: 1.4)
        add("mail", Path.svg("M-46 -30H46V30H-46V-30L0 8L46 -30"), rounding: 1.2)
        add("bubble", Path.svg("M-14 26L-30 44V26C-56 24 -50 -36 -26 -36H26C56 -36 56 26 26 26H-14"), rounding: 1.4)
        add("flag", Path.svg("M-32 48V-44C-12 -56 10 -30 40 -42V6C10 18 -12 -8 -32 4"), rounding: 1.2)
        add("star", (0...10).map { k in
            let a = CGFloat(k) * turn / 10, r: CGFloat = k % 2 == 0 ? 48 : 21
            return p(r * sin(a), 3 - r * cos(a))
        }, rounding: 1.2)
        add("plane", Path.svg("M46 -40L-46 0L-12 12L46 -40L-2 18L14 42L46 -40"), rounding: 0.8)
        // Weather
        add("sun", Path.sample(240) { u in
            let a = u * turn, r = 37 + 11 * cos(a * 10)
            return p(r * sin(a), r * cos(a))
        }, rounding: 1.4)
        add("cloud", Path.svg("M-34 26C-56 26 -58 -2 -36 -5C-36 -30 -4 -38 6 -18C20 -30 42 -18 37 1C56 4 54 26 36 26H-34"))
        add("umbrella", Path.svg("M0 -42C-30 -42 -50 -22 -50 2C-42 -8 -26 -8 -17 2C-10 -8 10 -8 17 2C26 -8 42 -8 50 2C50 -22 30 -42 0 -42V34C0 50 -20 50 -20 36"),
            rounding: 1.4)
        var flake: [CGPoint] = [p(0, 0)]
        for k in 0..<6 {
            let a = CGFloat(k) * turn / 6
            func q(_ r: CGFloat, _ side: CGFloat) -> CGPoint { p(r * sin(a) + side * cos(a), r * cos(a) - side * sin(a)) }
            flake += [q(28, 0), q(40, 11), q(28, 0), q(47, 0), q(28, 0), q(40, -11), q(28, 0), p(0, 0)]
        }
        add("snow", flake, rounding: 0.8)
        add("folder", Path.svg("M-50 36V-34H-16L-6 -22H50V36H-50"))
        add("undo", Path.arc(0, 0, 38, 110, -180) + [p(-38, 18), p(-54, -4), p(-22, -4), p(-38, 18)])
        add("knot", Path.sample(120) { u in p(-50 + 100 * u + 44 * sin(u * turn), 24 - 25 * (1 - cos(u * turn))) })
        add("bell", [p(-44, 28), p(-30, 12)] + Path.arc(0, -12, 28, 180, 360) + [p(30, 12), p(44, 28)]
            + Path.arc(0, 28, 12, 0, 180) + [p(-44, 28)])
        add("clock", Path.arc(0, 0, 44, -90, 270) + [p(0, 0), p(24, 14)])
        add("done", [p(-42, 0), p(-12, 32), p(45, -36)])
        add("failed", Path.svg("M-42 -40L26 28C60 62 60 -62 26 -28L-42 40"))
        add("question", Path.arc(0, -20, 26, 180, 450) + [p(0, 38)])
        add("moon", Path.arc(0, 0, 44, -45, -315) + Path.arc(22, 0, 32.4, 73.8, 286.2))

        // Digits
        add("0", Path.sample(60) { u in p(18 * sin(u * turn), -30 * cos(u * turn)) })
        add("1", [p(-10, -18), p(4, -30), p(4, 30)])
        add("2", Path.arc(0, -13, 17, 190, 385) + [p(-17, 30), p(18, 30)])
        add("3", Path.arc(-2, -15, 15, 200, 450) + Path.arc(-2, 15, 15, -90, 160))
        add("4", [p(8, 30), p(8, -30), p(-18, 12), p(20, 12)])
        add("5", [p(16, -30), p(-12, -30), p(-14, -3)] + Path.arc(0, 11, 19, 225, 500))
        add("6", Path.svg("M12 -30C-6 -22 -18 -6 -18 12") + Path.arc(0, 12, 18, 180, -180))
        add("7", [p(-17, -30), p(17, -30), p(-4, 30)])
        add("8", Path.sample(90) { u in p(16 * sin(u * turn * 2), -30 * cos(u * turn)) })
        add("9", Path.arc(0, -12, 18, 0, 360) + Path.svg("M18 -12C18 8 6 24 -6 30"))
        add("dot", [p(0, -2), p(0, 2)])

        // Theme scenes, drawn in a 200 x 90 box
        let scenes = [
            "miami": "M8 62H60C60 39.9 77.9 22 100 22C122.1 22 140 39.9 140 62H186C198 62 196 78 178 78S150 72 132 78S96 84 78 78S44 72 26 78",
            "seattle": "M8 76H44Q56 56 56 36L40 32Q60 24 60 6Q60 24 80 32L64 36Q64 56 76 76H94L138 30L148 37L157 30L192 76",
            "sandiego": "M8 68C44 68 58 18 94 18C122 18 122 50 104 50C86 50 90 24 118 34C142 44 152 68 192 68",
            "newyork": "M8 78V54H24V38H40V58H54V32H64V24H72V6V24H80V32H90V56H106V28L122 18V62H138V42H156V54H170V34H182V78",
            "buffalo": "M12 58C16 48 18 34 34 31C52 26 62 32 76 26C92 18 98 7 116 9C130 10 138 18 146 24C143 14 148 7 159 6C154 12 155 20 160 27C169 35 176 44 178 52C174 59 166 58 160 57C158 66 152 73 146 76C146 66 141 60 134 59L132 82H120L117 60C100 64 84 62 70 56L66 82H54L51 60C42 56 36 46 34 31",
            "sanfrancisco": "M8 62Q36 56 52 14V78V14Q100 78 148 14V78V14Q164 56 192 62H8",
            "canyon": "M8 38H40L46 54H58L64 74H92L98 52H104L108 28H136L140 52H148L154 74H168L174 46H192",
            "vegas": "M8 70H80L100 8L120 70L67.7 31.5H132.3L80 70H192",
            "losangeles": "M8 78H90C95 62 97 48 97 34C86 24 68 26 58 42C68 18 86 18 97 32C90 14 76 6 60 12C78 2 94 12 99 30C104 12 120 2 138 12C122 6 108 14 101 32C112 18 130 18 140 42C130 26 112 24 102 34C104 48 106 62 104 78H192",
            "neworleans": "M74 70C74 60 48 60 48 71C48 82 74 82 74 70V20L138 8V60C138 50 112 50 112 61C112 72 138 72 138 60",
            "arizona": "M8 78H90V58H80C66 58 60 52 60 42V30C60 21 73 21 73 30V40C73 45 76 46 80 46H90V16C90 3 110 3 110 16V38H120C125 38 127 36 127 32V22C127 13 140 13 140 22V34C140 45 134 50 122 50H110V78H192",
            "texas": "M10 54C30 74 60 74 74 62C76 40 80 14 92 14C98 14 100 20 104 20C108 20 110 14 116 14C126 14 128 40 130 62C144 74 172 74 190 54C176 62 150 65 130 62C110 56 94 56 74 62",
            "yosemite": "M8 84H74C84 78 87 64 88 47C74 51 63 42 70 33C60 25 70 12 83 16C86 3 114 3 117 16C130 12 140 25 130 33C137 42 126 51 112 47C113 64 116 78 126 84H192",
            "detroit": "M10 64C10 52 22 48 44 46C58 28 72 22 100 22C126 22 138 32 152 46C176 48 190 52 190 64H164C164 81 138 81 138 64C138 47 164 47 164 64H62C62 81 36 81 36 64C36 47 62 47 62 64H10",
            "alaska": "M8 60C20 8 36 10 44 44S66 78 78 36S100 4 112 40S134 76 146 34S172 14 192 30",
        ]
        for (name, path) in scenes { add("scene.\(name)", Path.svg(path).map { $0 - p(100, 45) }, rounding: 1) }
        return shapes
    }()
}
