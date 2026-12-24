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

    /// True while the line is away from its place, drawing around a window.
    private(set) var isTracing = false
    /// The act on stage, and since when it has been moving.
    private var act: (act: Act, start: Double?)?
    private var trip: (trip: Trip, home: CGPoint, start: Double?, arrival: () -> Void)?
    /// What was drawn last.
    private(set) var scene: Scene?
    private var caught: (lasso: Lasso, start: Double?, onCatch: (() -> Void)?, move: (CGFloat?) -> Void, arrival: () -> Void)?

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
    private var activity: NSObjectProtocol?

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
            strand.setColors(of: theme)
        }
    }

    // MARK: Showing scenes

    /// Draws a scene. New lines come out of the menu bar at `icon`. Without a center the
    /// scene stays where it is.
    func show(_ scene: Scene, at newCenter: NSPoint? = nil, icon: NSPoint, arrival: (() -> Void)? = nil) {
        let wanted = newCenter ?? center
        let screen = NSScreen.screens.first { $0.frame.contains(wanted) } ?? NSScreen.main ?? NSScreen.screens[0]
        if !isOpen || overlay.frame != screen.frame { open(on: screen, icon: icon) }

        comeBack()
        self.scene = scene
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
            let still = scene.act.map { Shape(points: $0.points(0), loop: nil) } ?? ShapeLibrary.shape(item.shape)
            guard moved || strand.item != item, let shape = still else { continue }
            if i == 0 { act = scene.act.map { ($0, nil) } }
            strand.item = item
            strand.width = isGallery ? 5 : 5.2
            strand.out = isGallery ? edgeExit(toward: item.offset) : menuBarExit
            strand.setColors(of: item.theme ?? theme)
            strand.axisFrom = strand.axisFrom.mix(strand.axisTo, strand.line.progress)
            strand.axisTo = item.theme == nil
                ? Strand.Axis(center: target, half: NSPoint(x: scene.halfSize.width * 0.9, y: scene.halfSize.height * 0.85))
                : Strand.Axis(center: target + item.offset, half: NSPoint(x: item.theme?.isUpward == true ? 0 : 96 * item.scale, y: 40 * item.scale))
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

    /// The line leaves its place and draws around `window`, to show what is meant.
    /// The next scene brings it back.
    func trace(_ window: NSRect, isQuick: Bool = false, arrival: @escaping () -> Void) {
        let area = canvas.bounds.insetBy(dx: 9, dy: 9)
        let frame = window.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -5, dy: -5).intersection(area)
        guard !isCalm, isVisible, !isGallery, drag == nil, caught == nil, let strand = strands.first,
              frame.width > 12, frame.height > 12 else { return arrival() }
        leavePlace(strand, toward: frame)
        let from = anchor + (pull?.target ?? .zero)
        let outline = Lasso.outline(of: frame, isMirrored: from.x < frame.midX, count: max(60, Int((frame.width + frame.height) / 2)))
        strand.line.go(to: outline, loop: isQuick ? .init(coverage: 0.82, speed: 170) : nil, snappy: isQuick,
                       delay: 0, now: CACurrentMediaTime(), pace: isQuick ? 0.55 : 1)
        self.arrival = arrival
        run()
    }

    /// The line swings like a lasso, flies off the screen, catches something and pulls it to `frame`.
    /// `move` gets how far the catch is from its place, and nil once it has arrived for good.
    /// `onCatch` comes just before the pulling starts.
    func lasso(_ frame: NSRect, onCatch: @escaping () -> Void = {}, move: @escaping (CGFloat?) -> Void, arrival: @escaping () -> Void) {
        let hand = anchor + (pull?.target ?? .zero) + NSPoint(x: 0, y: -44)
        let throwing = Lasso(hand: hand, frame: frame.offsetBy(dx: -origin.x, dy: -origin.y), in: canvas.bounds)
        // On a second display beside this one the catch would be seen waiting.
        let start = frame.offsetBy(dx: throwing.distance, dy: 0)
        let isSeen = NSScreen.screens.contains { $0.frame != overlay.frame && $0.frame.intersects(start) }
        guard !isCalm, isVisible, !isGallery, drag == nil, !isTracing, !isSeen, let strand = strands.first else {
            move(nil)
            return trace(frame, arrival: arrival)
        }
        leavePlace(strand, toward: throwing.frame)
        move(throwing.distance)
        caught = (throwing, nil, onCatch, move, arrival)
        self.arrival = nil
        strand.line.go(to: throwing.points(at: 0), loop: nil, snappy: true, delay: 0, now: CACurrentMediaTime())
        run()
    }

    /// A frame on screen, seen from the overlay.
    func local(_ frame: NSRect) -> NSRect { frame.offsetBy(dx: -origin.x, dy: -origin.y) }

    /// Sends the line across the screen. The next scene brings it back.
    func travel(_ way: Trip, arrival: @escaping () -> Void = {}) {
        guard !isCalm, isVisible, !isGallery, drag == nil, caught == nil, let strand = strands.first else { return arrival() }
        let home = anchor + (pull?.target ?? .zero)
        leavePlace(strand, toward: canvas.bounds)
        trip = (way, home, nil, arrival)
        self.arrival = nil
        strand.line.go(to: way.points(0, home, canvas.bounds), loop: nil, snappy: true, delay: 0, now: CACurrentMediaTime(), pace: 0.7)
        run()
    }

    private func proceed(_ now: Double) {
        guard let (way, home, start, arrival) = trip, let line = strands.first?.line, line.progress >= 1 else { return }
        let from = start ?? now
        trip?.start = from
        if start == nil { way.sound?.play() }
        line.jump(to: way.points(min(now - from, way.duration), home, canvas.bounds), loop: nil)
        guard now - from >= way.duration else { return }
        trip = nil
        arrival()
    }

    /// Changes a drawing that is already in place, without any travelling.
    func update(_ act: Act, title: String?) {
        guard isVisible, !isTracing, strands.first?.item?.shape == act.name, strands.first?.line.progress ?? 0 >= 1 else { return }
        strands.first?.line.jump(to: act.points(0).map { $0 + anchor }, loop: nil)
        caption.set(title, nil)
        run()
    }

    private func perform(_ now: Double) {
        proceed(now)
        guard let (current, start) = act, let line = strands.first?.line, line.progress >= 1, !isCalm else { return }
        let from = start ?? now
        act?.start = from
        line.jump(to: current.points(min(now - from, current.duration)).map { $0 + anchor }, loop: nil)
        if now - from >= current.duration { act = nil }
    }

    private func pullIn(_ now: Double) {
        guard let (lasso, start, onCatch, move, arrival) = caught, let line = strands.first?.line else { return }
        guard let start else {
            if line.progress >= 1 { caught?.start = now }
            return
        }
        line.jump(to: lasso.points(at: now - start), loop: nil)
        guard now - start < Lasso.duration else {
            caught = nil
            move(nil)
            return arrival()
        }
        if let onCatch, now - start > Lasso.swing + Lasso.flight - 0.12 {
            caught?.onCatch = nil
            onCatch()
            Sounds.catch.play()
        }
        move(lasso.offset(at: now - start))
    }

    private func leavePlace(_ strand: Strand, toward frame: NSRect) {
        if !isTracing, let pull { strand.line.translate(by: pull.offset) }
        isTracing = true
        act = nil
        trip = nil
        strand.item = nil
        strand.axisFrom = strand.axisFrom.mix(strand.axisTo, strand.line.progress)
        strand.axisTo = Strand.Axis(center: NSPoint(x: frame.midX, y: frame.midY),
                                    half: NSPoint(x: max(frame.width * 0.45, 20), y: max(frame.height * 0.45, 12)))
    }

    /// Whatever the lasso holds must not stay outside the screen.
    private func letGo() {
        let move = caught?.move
        caught = nil
        move?(nil)
    }

    /// From here on the line moves together with its place again.
    private func comeBack() {
        letGo()
        trip = nil
        guard isTracing else { return }
        isTracing = false
        if let pull { strands.first?.line.translate(by: pull.offset * -1) }
    }

    /// Sends every line back into the menu bar.
    func hide() {
        guard isVisible else { return }
        letGo()
        act = nil
        trip = nil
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
        strand.setColors(of: theme)
        canvas.addSublayer(strand.layer)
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
        // macOS slows down apps in the background, which would make everything here stutter.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                                                         reason: "Loop is on screen")
    }

    private func close() {
        link?.invalidate()
        link = nil
        strands.forEach { $0.remove() }
        strands = []
        letGo()
        act = nil
        trip = nil
        pull = nil
        isTracing = false
        isGallery = false
        retiring = 0
        drag = nil
        arrival = nil
        caption.alphaValue = 0
        overlay.orderOut(nil)
        handle.orderOut(nil)
        isOpen = false
        activity.map(ProcessInfo.processInfo.endActivity)
        activity = nil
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
        lastTick = CACurrentMediaTime()
        link = overlay.contentView?.displayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }

    /// Development only: when the last frame was drawn, to find stutters.
    private var lastTick = 0.0
    private static let isTraced = CommandLine.arguments.contains("--trace")

    @objc private func tick() {
        let now = CACurrentMediaTime()
        defer {
            if Stage.isTraced {
                let gap = Int((now - lastTick) * 1000), work = Int((CACurrentMediaTime() - now) * 1000)
                if gap > 50 && gap < 3000 || work > 12 {
                    FileHandle.standardError.write(Data("STUTTER gap \(gap) work \(work) ms\n".utf8))
                }
                lastTick = now
            }
        }
        var isMoving = drag != nil
        for strand in strands where strand.line.step(now) { isMoving = true }
        if caught != nil || (act != nil || trip != nil) && !isCalm { isMoving = true }
        pullIn(now)
        perform(now)
        if !finishDragIfSettled(now) { isMoving = true }
        draw(now)
        // Settled lines only drift, which needs fewer frames.
        let isSettled = pull == nil && caught == nil && act == nil && trip == nil && lines.allSatisfy { $0.progress >= 1 }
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
            last.remove()
            retiring -= 1
        }
    }

    private func draw(_ now: Double) {
        guard isOpen else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for strand in strands {
            var points = strand.line.body
            if let pull, !isTracing {
                for i in points.indices { points[i] = pull.apply(points[i], at: CGFloat(i) * 1.8, around: anchor) }
            }
            var axis = strand.axisFrom.mix(strand.axisTo, strand.line.progress)
            if let pull, !isTracing { axis.center = axis.center + pull.offset }
            strand.draw(points, axis: axis, isSimple: strands.count > 6 || isTracing)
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

    /// Development only: draws the lines as they are now, without anything else on screen.
    func writeImage(to url: URL) {
        let size = canvas.bounds.size
        guard isOpen, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        strands.forEach { $0.render(in: context) }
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
        for strand in strands where !isTracing {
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
final class CaptionView: NSView {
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
