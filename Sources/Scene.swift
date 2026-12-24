import AppKit

/// What the stage should draw: one or more shapes, each drawn by its own line.
struct Scene {
    struct Item: Equatable {
        var shape: String
        var offset = CGPoint.zero
        var scale = Scene.iconScale
        var mirrored = false
        var flipped = false
        /// Own theme and label, for scenes that show several themes at once.
        var theme: Theme?
    }

    enum Entrance { case menuBar, edges }

    static let maxLines = 12
    static let iconScale: CGFloat = 1.2, iconHalfSize = CGSize(width: 74, height: 70)

    var items: [Item]
    var halfSize = Scene.iconHalfSize
    var title: String?
    var detail: String?
    /// Quick moves for values that change while they are on screen.
    var isLive = false
    /// Free space to keep under the drawing. Nil leaves room for the caption.
    var roomBelow: CGFloat?
    /// Where new lines come from.
    var entrance = Entrance.menuBar
    /// Moves the first item for as long as the act lasts.
    var act: Act?

    static func icon(_ shape: String, title: String? = nil, detail: String? = nil, mirrored: Bool = false,
                     flipped: Bool = false) -> Scene {
        if !mirrored, !flipped, let act = Act.icon(shape) {
            var scene = Scene.act(act)
            (scene.title, scene.detail) = (title, detail)
            return scene
        }
        return Scene(items: [Item(shape: shape, mirrored: mirrored, flipped: flipped)], title: title, detail: detail)
    }

    static func act(_ act: Act) -> Scene { Scene(items: [Item(shape: act.name, scale: 1)], act: act) }

    /// One of the wide theme scenes, in the current colors.
    static func place(_ shape: String) -> Scene {
        Scene(items: [Item(shape: shape, scale: 1.1)], halfSize: CGSize(width: 110, height: 54))
    }

    /// Every theme in a grid that fills `size`.
    static func gallery(_ themes: [Theme], in size: CGSize) -> Scene {
        let columns = Int((Double(themes.count) * size.width / size.height * 0.62).squareRoot().rounded(.up))
        let rows = (themes.count + columns - 1) / columns
        let cell = CGSize(width: min(size.width * 0.94 / CGFloat(columns), 380),
                          height: min(size.height * 0.92 / CGFloat(rows), 290))
        let scale = min(cell.width / 235, cell.height / 150, 1.5)
        let items = themes.enumerated().map { i, theme in
            let row = i / columns, inRow = min(columns, themes.count - row * columns)
            return Item(shape: theme.sceneShape,
                        offset: CGPoint(x: (CGFloat(i % columns) - CGFloat(inRow - 1) / 2) * cell.width,
                                        y: (CGFloat(rows - 1) / 2 - CGFloat(row)) * cell.height + 12),
                        scale: scale, theme: theme)
        }
        return Scene(items: items, halfSize: CGSize(width: size.width / 2, height: size.height / 2), entrance: .edges)
    }

    /// Lays out digits and colons in a row, one line per digit and one per dot.
    static func row(_ text: String, isLive: Bool) -> Scene {
        let scale: CGFloat = 1.2
        var x: CGFloat = 0
        var items: [Item] = []
        for character in text {
            if character == ":" {
                items.append(Item(shape: "dot", offset: CGPoint(x: x + 9, y: 13), scale: scale))
                items.append(Item(shape: "dot", offset: CGPoint(x: x + 9, y: -13), scale: scale))
                x += 32
            } else if character.isASCII, character.isNumber {
                items.append(Item(shape: String(character), offset: CGPoint(x: x + 22, y: 0), scale: scale))
                x += 58
            }
        }
        let width = x - 14
        for i in items.indices { items[i].offset.x -= width / 2 }
        return Scene(items: Array(items.prefix(maxLines)),
                     halfSize: CGSize(width: width / 2 + 14, height: 52), isLive: isLive)
    }
}
