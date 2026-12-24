import AppKit

/// Moves another app's window sideways, for the lasso. The window always ends up exactly
/// where it was, also when the lasso is interrupted.
final class WindowMover {
    let frame: NSRect
    private let window: AXUIElement, home: CGPoint
    private let queue = DispatchQueue(label: "window"), lock = NSLock()
    private var wanted: CGFloat?, last: CGFloat?, isDone = false

    /// Nil if the window cannot be moved, for example because it fills the screen.
    init?(window: AXUIElement) {
        var canMove: DarwinBoolean = false
        guard let box = WindowMover.box(of: window),
              AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &canMove) == .success, canMove.boolValue
        else { return nil }
        self.window = window
        home = box.origin
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        frame = NSRect(x: box.minX, y: top - box.maxY, width: box.width, height: box.height)
    }

    func isSame(as other: AXUIElement) -> Bool { CFEqual(window, other) }

    /// The app's normal windows, front one first. This also works while the app is hidden.
    static func windows(of process: pid_t, timeout: Float = 0.4) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(process)
        AXUIElementSetMessagingTimeout(app, timeout)
        var list: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &list)
        return (list as? [AXUIElement] ?? []).filter { window in
            var kind: CFTypeRef?, small: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXSubroleAttribute as CFString, &kind)
            AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &small)
            guard kind as? String == kAXStandardWindowSubrole, small as? Bool != true, let box = box(of: window) else { return false }
            return box.width > 200 && box.height > 150
        }
    }

    private static func box(of window: AXUIElement) -> CGRect? {
        var place: CFTypeRef?, extent: CFTypeRef?, point = CGPoint.zero, size = CGSize.zero
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &place) == .success, let place,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &extent) == .success, let extent,
              CFGetTypeID(place) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID(),
              AXValueGetValue(place as! AXValue, .cgPoint, &point), AXValueGetValue(extent as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: point, size: size)
    }

    /// Slow apps skip steps instead of falling behind.
    func shift(by distance: CGFloat) {
        lock.lock()
        let isIdle = wanted == nil && distance != last
        if !isDone, distance != last { wanted = distance }
        last = distance
        lock.unlock()
        guard isIdle else { return }
        queue.async { [self] in
            lock.lock()
            let next = isDone ? nil : wanted
            wanted = nil
            lock.unlock()
            if let next { place(CGPoint(x: home.x + next, y: home.y)) }
        }
    }

    /// Puts the window into the lower left corner, where macOS leaves only a few points of it on screen.
    func stash() {
        let screen = NSScreen.screens.first { $0.frame.intersects(frame) }?.frame ?? frame
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        queue.sync { place(CGPoint(x: screen.minX - frame.width + 1, y: top - screen.minY - 1)) }
    }

    func finish() {
        lock.lock()
        isDone = true
        wanted = nil
        lock.unlock()
        queue.sync { place(home) }
    }

    private func place(_ point: CGPoint) {
        var point = CGPoint(x: point.x.rounded(), y: point.y)
        guard let value = AXValueCreate(.cgPoint, &point) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
    }

    deinit { if !isDone { place(home) } }
}
