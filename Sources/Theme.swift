import AppKit

/// Three colors along the line, paired with a scene from the shape library.
struct Theme: Equatable {
    let id: String
    let colors: [NSColor]
    /// Colors run from the bottom to the top of the scene instead of diagonally.
    let isUpward: Bool
    var sceneShape: String { "scene.\(id)" }
    var name: String { Strings.text("theme.\(id)") }

    private init(_ id: String, _ hex: Int..., upward: Bool = false) {
        self.id = id
        isUpward = upward
        colors = hex.map {
            NSColor(srgbRed: CGFloat($0 >> 16 & 255) / 255, green: CGFloat($0 >> 8 & 255) / 255,
                    blue: CGFloat($0 & 255) / 255, alpha: 1)
        }
    }

    static let all = [
        Theme("miami", 0x8A45E6, 0xFF3F8E, 0xFF963D),
        Theme("seattle", 0x3F6485, 0x4F9C86, 0x9FB0C0),
        Theme("sandiego", 0x0A8FB5, 0x2CC6C0, 0xF2B25E),
        Theme("newyork", 0x3A57B8, 0x8C5BD6, 0xFFC247),
        Theme("buffalo", 0x1F55C4, 0xC9D6EE, 0xD5132F),
        Theme("sanfrancisco", 0xE8432A, 0xF08C70, 0xB9C7D4),
        Theme("canyon", 0x9C2F23, 0xDB622B, 0xF0A55A),
        Theme("vegas", 0xFF2E88, 0xFFA51F, 0x22B0F0),
        Theme("losangeles", 0xF28FAB, 0xF9C48C, 0x7AA6E8),
        Theme("neworleans", 0x7436B0, 0xD9A91F, 0x1E9E5A),
        Theme("arizona", 0x2E8B57, 0xC9A13B, 0xD9603B),
        Theme("alaska", 0x1FB58A, 0x2FBFD2, 0x8057E0),
        Theme("texas", 0x8C5532, 0xC4935A, 0x4460D8),
        Theme("yosemite", 0x7D5238, 0x3F7D45, 0x8DB84F, upward: true),
        Theme("detroit", 0x6B7A8C, 0x3BA7C9, 0xF2545B),
    ]

    static var current: Theme {
        get { all.first { $0.id == UserDefaults.standard.string(forKey: "theme") } ?? all[0] }
        set { UserDefaults.standard.set(newValue.id, forKey: "theme") }
    }
}
