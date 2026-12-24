import AppKit

/// Draws scenes over the desktop. Owns a click-through overlay for the drawing and a
/// small invisible handle that can be clicked and dragged.
final class Stage: NSObject {
    var onClick: (() -> Void)?
    var onMoved: ((NSPoint) -> Void)?
    /// The drawing's frame and the usable screen area, whenever a frame is drawn.
    var onLayout: ((NSRect, NSRect) -> Void)?
    /// Called when the user picks a theme from the gallery, or nil when they click elsewhere.
    var onPick: ((Theme?) -> Void)?
    /// Called once nothing is on screen any more.
    var onClosed: (() -> Void)?
    /// Skips animation: shapes appear in place.
    var isCalm = false

    /// False once Loop is on its way back to the menu bar.
    var isVisible: Bool { isOpen && retiring < lines.count }
    /// Center of the scene, in screen coordinates.
    var center: NSPoint { NSPoint(x: anchor.x + origin.x, y: anchor.y + origin.y) }

    private let overlay = Stage.makePanel()
    private let handle = Stage.makePanel()
    private let canvas = CALayer(), shade = CALayer()
    private let caption = CaptionView()
    private var pendingCaption: (String?, String?)?
    private var strands: [Strand] = []
    private var lines: [Line] { strands.map(\.line) }
    private var retiring = 0                          // lines at the end of the list that are leaving
    private var isOpen = false

    private var origin = NSPoint.zero                 // of the overlay's screen
    private var anchor = NSPoint.zero, exit = NSPoint.zero
    private var halfSize = CGSize.zero
    private var theme = Theme.current
    private(set) var isGallery = false
    private var hovered: Int?
    private var arrival: (() -> Void)?
    private var link: CADisplayLink?

    private var drag: (mouse: NSPoint, moved: Bool)?
    private var pull: Pull?

    /// One line with its own ink. The gradient is masked by the line's outline.
    private final class Strand {
        let line: Line
        let gradient = CAGradientLayer(), ink = CAShapeLayer()
        var item: Scene.Item?
        var axisFrom: Axis, axisTo: Axis
        var label: CaptionView?
        /// The way out, from just inside the visible area to just outside.
        var out: [CGPoint]
        var width: CGFloat = 5.2

        init(out: [CGPoint]) {
            self.out = out
            line = Line(body: out.reversed())
            axisFrom = Axis(center: out[0])
            axisTo = axisFrom
            gradient.mask = ink
        }
    }

    /// While dragged, the drawing keeps its shape. It trails the mouse slightly, leans
    /// into the movement and shivers a little, then calms down.
    private struct Pull {
        var target = NSPoint.zero, offset = NSPoint.zero
        var lean: CGFloat = 0, leanSpeed: CGFloat = 0, energy: CGFloat = 0
        var time: Double
        /// How quickly the drawing catches up, and whether the new place is the user's choice.
        var speed: CGFloat = 24, isByUser = true

        mutating func step(_ now: Double) {
            let dt = CGFloat(min(max(now - time, 0.001), 0.05))
            time = now
            let before = offset
            offset = offset + (target - offset) * (1 - exp(-dt * speed))
            let velocity = (offset - before) * (1 / dt)
            energy += (min(velocity.length / 900, 1) - energy) * (1 - exp(-dt * 7))
            let wanted = min(max(-velocity.x / 9000, -0.09), 0.09)
            leanSpeed += ((wanted - lean) * 260 - leanSpeed * 15) * dt
            lean += leanSpeed * dt
        }

        var isCalm: Bool { (target - offset).length < 0.3 && energy < 0.02 && abs(lean) < 0.002 && abs(leanSpeed) < 0.02 }

        func apply(_ p: CGPoint, at length: CGFloat, around center: CGPoint) -> CGPoint {
            let d = p - center, c = cos(lean), s = sin(lean), t = CGFloat(time.truncatingRemainder(dividingBy: 1000))
            let shiver = CGPoint(x: sin(length * 0.045 + t * 9), y: cos(length * 0.038 + t * 8)) * (2.6 * energy)
            return CGPoint(x: d.x * c - d.y * s, y: d.x * s + d.y * c) + center + offset + shiver
        }
    }

    /// The gradient's direction, so colors stay put while shapes change.
    private struct Axis {
        var center = NSPoint.zero, half = NSPoint(x: 66, y: 60)
        func mix(_ other: Axis, _ t: CGFloat) -> Axis {
            Axis(center: center + (other.center - center) * t, half: half + (other.half - half) * t)
        }
    }

    override init() {
        super.init()
        overlay.ignoresMouseEvents = true
        let view = NSView()
        view.wantsLayer = true
        overlay.contentView = view
        canvas.masksToBounds = true
        shade.backgroundColor = NSColor(white: 0, alpha: 0.45).cgColor
        shade.opacity = 0
        canvas.addSublayer(shade)
        view.layer?.addSublayer(canvas)
        view.addSubview(caption)
        caption.alphaValue = 0

        let grip = GripView()
        grip.stage = self
        handle.contentView = grip
        handle.ignoresMouseEvents = false
    }

    func setTheme(_ theme: Theme) {
        self.theme = theme
        // Lines that are leaving keep the colors they had.
        for strand in strands where strand.item != nil && strand.item?.theme == nil {
            strand.gradient.colors = theme.colors.map(\.cgColor)
        }
    }

    // MARK: Showing scenes

    /// Draws a scene. New lines come out of the menu bar at `icon`. Without a center the
    /// scene stays where it is.
    func show(_ scene: Scene, at newCenter: NSPoint? = nil, icon: NSPoint, arrival: (() -> Void)? = nil) {
        let wanted = newCenter ?? center
        let screen = NSScreen.screens.first { $0.frame.contains(wanted) } ?? NSScreen.main ?? NSScreen.screens[0]
        if !isOpen || overlay.frame != screen.frame { open(on: screen, icon: icon) }

        isGallery = scene.entrance == .edges
        hovered = nil
        setShade(isGallery)
        let target = isGallery ? wanted - origin : clamp(wanted - origin, scene, on: screen)
        let moved = (target - anchor).length > 0.5
        anchor = target
        halfSize = scene.halfSize
        self.arrival = arrival

        let now = CACurrentMediaTime()
        let known = strands.count
        for item in scene.items.dropFirst(known) {
            addStrand(out: isGallery ? edgeExit(toward: item.offset) : menuBarExit)
        }
        retiring = strands.count - scene.items.count
        for (i, item) in scene.items.enumerated() {
            let strand = strands[i]
            guard moved || strand.item != item, let shape = ShapeLibrary.shape(item.shape) else { continue }
            strand.item = item
            strand.width = isGallery ? 5 : 5.2
            strand.out = isGallery ? edgeExit(toward: item.offset) : menuBarExit
            strand.gradient.colors = (item.theme ?? theme).colors.map(\.cgColor)
            strand.axisFrom = strand.axisFrom.mix(strand.axisTo, strand.line.progress)
            strand.axisTo = item.theme == nil
                ? Axis(center: target, half: NSPoint(x: scene.halfSize.width * 0.9, y: scene.halfSize.height * 0.85))
                : Axis(center: target + item.offset, half: NSPoint(x: item.theme?.isUpward == true ? 0 : 96 * item.scale, y: 40 * item.scale))
            setLabel(item, of: strand, at: target)
            let points = shape.points.map { q in
                CGPoint(x: (item.mirrored ? -q.x : q.x) * item.scale, y: (item.flipped ? -q.y : q.y) * item.scale) + item.offset + target
            }
            if isCalm { strand.line.jump(to: points, loop: shape.loop) } else {
                strand.line.go(to: points, loop: shape.loop, snappy: scene.isLive && !moved && i < known,
                               delay: i < known ? 0 : Double(i) * (isGallery ? 0.06 : 0.1), now: now)
            }
        }
        for strand in strands.dropFirst(scene.items.count) where strand.item != nil { leave(strand, now: now) }
        pendingCaption = (scene.title, scene.detail)
        caption.animator().alphaValue = 0
        placeHandle()
        handle.orderFrontRegardless()
        layoutChanged(anchor)
        run()
        if isCalm { settled() }
    }

    /// Sends every line back into the menu bar.
    func hide() {
        guard isVisible else { return }
        handle.orderOut(nil)
        pendingCaption = nil
        caption.animator().alphaValue = 0
        guard !isCalm else { return hideImmediately() }
        let now = CACurrentMediaTime()
        setShade(false)
        strands.forEach { leave($0, now: now) }
        retiring = strands.count
        arrival = nil
        run()
    }

    /// Ends the gallery: the chosen line returns to the menu bar, the others leave the screen.
    func pick(_ index: Int?) {
        guard isGallery else { return }
        if let index { strands[index].out = menuBarExit }
        let theme = index.flatMap { strands[$0].item?.theme }
        handle.orderOut(nil)
        setShade(false)
        let now = CACurrentMediaTime()
        for (i, strand) in strands.enumerated() { leave(strand, now: now, delay: i == index ? 0.7 : 0) }
        retiring = strands.count
        run()
        onPick?(theme)
    }

    func hideImmediately() {
        guard isOpen else { return }
        close()
        onClosed?()
    }

    /// Lets a looping shape come to rest.
    func rest() { lines.forEach { $0.rest() } }

    // MARK: Lines

    private var menuBarExit: [CGPoint] { [exit + NSPoint(x: 0, y: 4), exit + NSPoint(x: 0, y: 66)] }

    /// The point on the screen's edge straight out from the center through `direction`.
    private func edgeExit(toward direction: CGPoint) -> [CGPoint] {
        let size = canvas.bounds.size, d = direction.length < 40 ? CGPoint(x: 0, y: -1) : direction.unit
        let reach = min(size.width / 2 / max(abs(d.x), 0.001), size.height / 2 / max(abs(d.y), 0.001))
        let edge = CGPoint(x: size.width / 2, y: size.height / 2) + d * reach
        return [edge + d * 8, edge + d * 70]
    }

    private func addStrand(out: [CGPoint]) {
        let strand = Strand(out: out)
        strand.gradient.colors = theme.colors.map(\.cgColor)
        canvas.addSublayer(strand.gradient)
        strands.append(strand)
    }

    private func leave(_ strand: Strand, now: Double, delay: Double = 0) {
        strand.item = nil
        // Colors stay where they are instead of jumping back to the previous spot.
        strand.axisFrom = strand.axisFrom.mix(strand.axisTo, strand.line.progress)
        strand.axisTo = strand.axisFrom
        strand.label?.animator().alphaValue = 0
        let out = Path.resample(strand.out)
        if isCalm { strand.line.jump(to: out, loop: nil) } else {
            strand.line.go(to: out, loop: nil, snappy: false, delay: delay, now: now)
        }
    }

    private func setLabel(_ item: Scene.Item, of strand: Strand, at target: CGPoint) {
        strand.label?.removeFromSuperview()
        strand.label = nil
        guard let name = item.theme?.name else { return }
        let label = CaptionView()
        label.set(nil, name)
        label.place(under: target + item.offset, gap: 46 * item.scale + 6)
        label.alphaValue = 0
        overlay.contentView?.addSubview(label)
        strand.label = label
    }

    private func setShade(_ isOn: Bool) { shade.opacity = isOn ? 1 : 0 }

    private func open(on screen: NSScreen, icon: NSPoint) {
        close()
        origin = screen.frame.origin
        overlay.setFrame(screen.frame, display: false)
        let top = screen.visibleFrame.maxY - origin.y
        let inside = screen.frame.contains(NSPoint(x: icon.x, y: screen.frame.midY))
        exit = NSPoint(x: inside ? icon.x - origin.x : screen.frame.width / 2, y: top)
        // Everything above this edge is hidden, so lines seem to come out of the menu bar.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.frame = CGRect(x: 0, y: 0, width: screen.frame.width, height: top)
        shade.frame = canvas.bounds
        shade.opacity = 0
        CATransaction.commit()
        overlay.orderFrontRegardless()
        isOpen = true
    }

    private func close() {
        link?.invalidate()
        link = nil
        for strand in strands {
            strand.gradient.removeFromSuperlayer()
            strand.label?.removeFromSuperview()
        }
        strands = []
        pull = nil
        isGallery = false
        retiring = 0
        drag = nil
        arrival = nil
        caption.alphaValue = 0
        overlay.orderOut(nil)
        handle.orderOut(nil)
        isOpen = false
        pendingCaption = nil
    }

    private func clamp(_ p: NSPoint, _ scene: Scene, on screen: NSScreen) -> NSPoint {
        let area = screen.visibleFrame.offsetBy(dx: -origin.x, dy: -origin.y)
        let below: CGFloat = scene.roomBelow ?? (scene.title == nil ? 8 : 56)
        return NSPoint(x: min(max(p.x, area.minX + scene.halfSize.width + 8), area.maxX - scene.halfSize.width - 8),
                       y: min(max(p.y, area.minY + scene.halfSize.height + below), area.maxY - scene.halfSize.height - 8))
    }

    private func placeHandle() {
        let offset = pull?.target ?? .zero
        handle.setFrame(NSRect(x: center.x + offset.x - halfSize.width, y: center.y + offset.y - halfSize.height,
                               width: halfSize.width * 2, height: halfSize.height * 2), display: false)
    }

    // MARK: Frames

    private func run() {
        guard link == nil else { return }
        link = overlay.contentView?.displayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        var isMoving = drag != nil
        for strand in strands where strand.line.step(now) { isMoving = true }
        if !finishDragIfSettled(now) { isMoving = true }
        draw(now)
        // Settled lines only drift, which needs fewer frames.
        let isSettled = pull == nil && lines.allSatisfy { $0.progress >= 1 }
        let rate: Float = isSettled ? 30 : 60
        if link?.preferredFrameRateRange.preferred != rate {
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        }
        if let first = strands.first?.line, first.progress >= 1, arrival != nil || pendingCaption != nil || retiring == lines.count { settled() }
        removeRetired()
        if !isMoving {
            link?.invalidate()
            link = nil
        }
    }

    private func settled() {
        if let text = pendingCaption {
            pendingCaption = nil
            caption.set(text.0, text.1)
            if text.0 != nil { caption.animator().alphaValue = 1 }
            strands.forEach { $0.label?.animator().alphaValue = 1 }
        }
        let done = arrival
        arrival = nil
        if retiring == lines.count {
            guard lines.allSatisfy({ $0.progress >= 1 }) else { return }
            return hideImmediately()
        }
        done?()
    }

    private func removeRetired() {
        while retiring > 0, strands.count > 1, let last = strands.last, last.line.progress >= 1 {
            strands.removeLast()
            last.gradient.removeFromSuperlayer()
            last.label?.removeFromSuperview()
            retiring -= 1
        }
    }

    private func draw(_ now: Double) {
        guard isOpen else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for strand in strands {
            var points = strand.line.body
            if let pull {
                for i in points.indices { points[i] = pull.apply(points[i], at: CGFloat(i) * 1.8, around: anchor) }
            }
            let path = outline(points, taper: strand.line.taper, width: strand.width)
            let box = path.boundingBoxOfPath.insetBy(dx: -2, dy: -2).integral
            guard !box.isNull, box.width > 0, box.height > 0 else { continue }
            var axis = strand.axisFrom.mix(strand.axisTo, strand.line.progress)
            if let pull { axis.center = axis.center + pull.offset }
            func unit(_ p: NSPoint) -> CGPoint {
                CGPoint(x: (p.x - box.minX) / box.width, y: (p.y - box.minY) / box.height)
            }
            strand.gradient.frame = box
            strand.gradient.startPoint = unit(axis.center - axis.half)
            strand.gradient.endPoint = unit(axis.center + axis.half)
            strand.ink.position = CGPoint(x: -box.minX, y: -box.minY)
            strand.ink.path = path
        }
        CATransaction.commit()
        let middle = anchor + (pull?.offset ?? .zero)
        caption.place(under: middle, gap: halfSize.height + 8)
        layoutChanged(middle)
    }

    private func layoutChanged(_ middle: NSPoint) {
        guard let onLayout, let screen = NSScreen.screens.first(where: { $0.frame == overlay.frame }) else { return }
        onLayout(NSRect(x: middle.x + origin.x - halfSize.width, y: middle.y + origin.y - halfSize.height,
                        width: halfSize.width * 2, height: halfSize.height * 2), screen.visibleFrame)
    }

    /// The line's outline: thinner toward the tail while travelling, even once settled.
    private func outline(_ points: [CGPoint], taper: CGFloat, width: CGFloat) -> CGPath {
        func stroke(_ part: [CGPoint], _ width: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: part)
            return path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
        }
        guard taper >= 0.005 else { return stroke(points, width) }
        let path = CGMutablePath(), count = points.count, parts = strands.count > 6 ? 14 : 40
        for part in 0..<parts {
            let from = part * (count - 1) / parts, to = max(from + 1, (part + 1) * (count - 1) / parts)
            guard to < count else { continue }
            let u = (CGFloat(part) + 0.5) / CGFloat(parts)
            let thin = 0.45 * taper * (1 - pow(min(1, u / 0.4), 0.7))
            path.addPath(stroke(Array(points[from...to]), width * (1 - thin)))
        }
        return path
    }

    /// Development only: draws the lines as they are now, without anything else on screen.
    func writeImage(to url: URL) {
        let size = canvas.bounds.size
        guard isOpen, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        for strand in strands {
            let gradient = strand.gradient, box = gradient.frame
            guard let path = strand.ink.path, let colors = gradient.colors,
                  let fill = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) else { continue }
            func place(_ p: CGPoint) -> CGPoint {
                CGPoint(x: box.minX + p.x * box.width, y: box.minY + p.y * box.height)
            }
            context.saveGState()
            context.addPath(path)
            context.clip()
            context.drawLinearGradient(fill, start: place(gradient.startPoint), end: place(gradient.endPoint),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }
        guard let image = context.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    // MARK: Dragging

    func beginDrag(at mouse: NSPoint) { drag = (mouse, false) }

    func continueDrag(to mouse: NSPoint) {
        guard let d = drag, !isGallery else { return }
        let change = mouse - d.mouse
        if !d.moved, change.length < 4 { return }
        drag = (mouse, true)
        if pull == nil { pull = Pull(time: CACurrentMediaTime()) }
        pull!.speed = 24
        pull!.isByUser = true
        pull!.target = pull!.target + change
        if isCalm { pull!.offset = pull!.target }
        placeHandle()
        run()
    }

    func endDrag(at mouse: NSPoint) {
        guard let d = drag else { return }
        drag = nil
        if isGallery { pick(strand(at: mouse)) } else if !d.moved { onClick?() } else { run() }
    }

    /// Once the drawing has calmed down, the drag becomes its new position.
    private func finishDragIfSettled(_ now: Double) -> Bool {
        pull?.step(now)
        guard let pull else { return true }
        guard drag == nil, pull.isCalm || isCalm else { return false }
        for strand in strands {
            strand.line.translate(by: pull.target)
            strand.axisFrom.center = strand.axisFrom.center + pull.target
            strand.axisTo.center = strand.axisTo.center + pull.target
        }
        anchor = anchor + pull.target
        self.pull = nil
        if pull.isByUser { onMoved?(center) }
        return true
    }

    /// Where the drawing is right now, even in the middle of a move.
    var apparentCenter: NSPoint { center + (pull?.offset ?? .zero) }
    var isDragged: Bool { drag != nil }

    /// Moves the drawing as it is, without redrawing it.
    func glide(to newCenter: NSPoint, speed: CGFloat) {
        guard isVisible, !isGallery, drag == nil else { return }
        let change = newCenter - center
        if (change - (pull?.target ?? .zero)).length < 0.5 { return }
        if pull == nil { pull = Pull(time: CACurrentMediaTime()) }
        pull!.target = change
        pull!.speed = speed
        pull!.isByUser = false
        if isCalm { pull!.offset = change }
        placeHandle()
        run()
    }

    // MARK: Gallery

    fileprivate func hover() {
        guard isGallery else { return }
        let index = strand(at: NSEvent.mouseLocation)
        guard index != hovered else { return }
        hovered = index
        for (i, strand) in strands.enumerated() { strand.width = i == index ? 8 : 5 }
        run()
    }

    private func strand(at mouse: NSPoint) -> Int? {
        let p = mouse - origin - anchor
        return strands.firstIndex { strand in
            guard let item = strand.item else { return false }
            return abs(p.x - item.offset.x) < 108 * item.scale && abs(p.y - item.offset.y + 10) < 64 * item.scale
        }
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        return panel
    }
}

private final class GripView: NSView {
    weak var stage: Stage?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { stage?.beginDrag(at: NSEvent.mouseLocation) }
    override func mouseDragged(with event: NSEvent) { stage?.continueDrag(to: NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { stage?.endDrag(at: NSEvent.mouseLocation) }
    override func mouseMoved(with event: NSEvent) { stage?.hover() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
}

/// Short text under the line. Only the text has a backing, like a subtitle.
private final class CaptionView: NSView {
    private let title = NSTextField(labelWithString: ""), detail = NSTextField(labelWithString: "")

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 320, height: 46))
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        detail.font = .systemFont(ofSize: 12, weight: .medium)
        for label in [title, detail] {
            label.alignment = .center
            label.textColor = .white
            label.lineBreakMode = .byTruncatingMiddle
            label.wantsLayer = true
            label.layer?.backgroundColor = NSColor(white: 0, alpha: 0.6).cgColor
            label.layer?.cornerRadius = 6
            addSubview(label)
        }
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    func set(_ first: String?, _ second: String?) {
        var top = frame.height
        for (label, text) in [(title, first), (detail, second)] {
            label.stringValue = text ?? ""
            label.isHidden = text == nil
            let size = label.intrinsicContentSize, width = min(ceil(size.width) + 14, frame.width)
            top -= ceil(size.height) + 4
            label.frame = NSRect(x: (frame.width - width) / 2, y: top, width: width, height: ceil(size.height))
        }
    }

    func place(under point: NSPoint, gap: CGFloat) {
        setFrameOrigin(NSPoint(x: (point.x - frame.width / 2).rounded(), y: (point.y - gap - frame.height).rounded()))
    }
}
