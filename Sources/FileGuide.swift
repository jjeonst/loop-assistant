import AppKit

/// Shows files in Finder and finds a spot next to them. It never changes files.
enum FileGuide {
    /// The most recent item in Downloads, or nil if there is none or access was denied.
    static func latestDownload() -> URL? {
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first,
              let items = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.addedToDirectoryDateKey], options: .skipsHiddenFiles)
        else { return nil }
        let unfinished = ["download", "crdownload", "part"]
        func added(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate ?? .distantPast
        }
        return items.filter { !unfinished.contains($0.pathExtension) }
            .map { ($0, added($0)) }.max { $0.1 < $1.1 }?.0
    }

    /// Reveals a file, then reports the Finder window showing it.
    static func reveal(_ url: URL, completion: @escaping (Target?) -> Void) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
        waitForFinder(url, attempts: 15, last: nil, completion: completion)
    }

    /// Waits until the front Finder window has stopped moving.
    private static func waitForFinder(_ url: URL, attempts: Int, last: NSRect?, completion: @escaping (Target?) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let isFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
            let current = isFront ? finderWindow() : nil
            if (current != nil && current?.frame == last) || attempts == 0 {
                return completion(current.map { Target(file: url, window: $0.id, process: $0.process) })
            }
            waitForFinder(url, attempts: attempts - 1, last: current?.frame, completion: completion)
        }
    }

    private static func finderWindow() -> (id: CGWindowID, process: pid_t, frame: NSRect)? {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        else { return nil }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows where window[kCGWindowOwnerPID as String] as? pid_t == finder.processIdentifier
            && window[kCGWindowLayer as String] as? Int == 0 {
            guard let id = window[kCGWindowNumber as String] as? CGWindowID, let rect = frame(of: window),
                  rect.width > 200, rect.height > 150 else { continue }
            return (id, finder.processIdentifier, rect)
        }
        return nil
    }

    fileprivate static func frame(of window: [String: Any]) -> NSRect? {
        guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return flip(rect)
    }

    /// Quartz measures from the top of the primary screen, AppKit from the bottom.
    fileprivate static func flip(_ rect: CGRect) -> NSRect {
        NSRect(x: rect.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Where to draw the arrow, and which way it points.
    struct Spot {
        var center: NSPoint
        var pointsLeft: Bool, pointsUp: Bool
        func hasSameDirection(as other: Spot) -> Bool { pointsLeft == other.pointsLeft && pointsUp == other.pointsUp }
    }

    /// The arrow's tip, measured from the middle of the drawing when it points up and to the right.
    private static let tip: NSPoint = {
        let points = ShapeLibrary.shape("point")?.points ?? []
        let tip = points.max { $0.x + $0.y < $1.x + $1.y } ?? NSPoint(x: 42, y: 49)
        return NSPoint(x: tip.x * Scene.iconScale, y: tip.y * Scene.iconScale)
    }()

    /// Puts the arrow's tip right beside the file, or beside its window when the file's own
    /// position is unknown.
    static func spot(for file: NSRect?, in window: NSRect) -> Spot {
        let rect = file ?? window, gap: CGFloat = 8, half = Scene.iconHalfSize
        let area = (NSScreen.screens.first { $0.frame.contains(NSPoint(x: rect.midX, y: rect.midY)) }
                    ?? NSScreen.main)?.visibleFrame ?? window
        // Come from below when there is room for the drawing and its caption, else from above.
        let pointsUp = rect.midY - tip.y - half.height - 60 >= area.minY
        let y = rect.midY + (pointsUp ? -tip.y : tip.y)
        let right = rect.maxX + gap + tip.x, left = rect.minX - gap - tip.x
        if right + half.width + 8 <= area.maxX {
            return Spot(center: NSPoint(x: right, y: y), pointsLeft: true, pointsUp: pointsUp)
        }
        if left - half.width - 8 >= area.minX {
            return Spot(center: NSPoint(x: left, y: y), pointsLeft: false, pointsUp: pointsUp)
        }
        return Spot(center: NSPoint(x: area.maxX - half.width - 8, y: y), pointsLeft: true, pointsUp: pointsUp)
    }

    /// A revealed file and the Finder window it is in.
    final class Target {
        let file: URL
        private let window: CGWindowID, process: pid_t
        private var element: AXUIElement?
        private var searches = 0

        init(file: URL, window: CGWindowID, process: pid_t) {
            self.file = file
            self.window = window
            self.process = process
        }

        /// The window's frame, or nil once it is closed, minimized or on another space.
        var windowFrame: NSRect? {
            var id = UnsafeRawPointer(bitPattern: UInt(window))
            guard let list = CFArrayCreate(nil, &id, 1, nil),
                  let info = (CGWindowListCreateDescriptionFromArray(list) as? [[String: Any]])?.first,
                  info[kCGWindowIsOnscreen as String] as? Bool == true else { return nil }
            return FileGuide.frame(of: info)
        }

        /// The file's own frame. Needs the Accessibility permission; nil without it.
        func fileFrame(in window: NSRect) -> NSRect? {
            guard AXIsProcessTrusted() else { return nil }
            if element.flatMap(Self.frame) == nil {
                element = nil
                guard searches < 8 else { return nil }
                searches += 1
                element = find(in: window)
            }
            guard let rect = element.flatMap(Self.frame), rect.midY > window.minY, rect.midY < window.maxY,
                  rect.maxX > window.minX, rect.minX < window.maxX else { return nil }
            return rect.intersection(window)
        }

        private func find(in window: NSRect) -> AXUIElement? {
            let app = AXUIElementCreateApplication(process)
            AXUIElementSetMessagingTimeout(app, 0.2)
            let windows = Self.value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
            guard let start = windows.first(where: {
                guard let rect = Self.frame($0) else { return false }
                return abs(rect.minX - window.minX) < 3 && abs(rect.maxY - window.maxY) < 3
            }) else { return nil }
            let deadline = Date() + 0.4
            var queue = [start], next = 0
            while next < queue.count, next < 3000, Date() < deadline {
                let item = queue[next]
                next += 1
                if matches(item) { return item }
                // Long lists only need the rows on screen.
                let children = Self.value(item, kAXVisibleRowsAttribute) ?? Self.value(item, kAXChildrenAttribute)
                queue += children as? [AXUIElement] ?? []
            }
            return nil
        }

        /// Development only: every element that belongs to the file.
        func describe() -> String {
            guard AXIsProcessTrusted() else { return "no accessibility permission" }
            guard let window = windowFrame else { return "no window" }
            var lines = ["window \(window)"], queue = Self.value(AXUIElementCreateApplication(process), kAXWindowsAttribute)
                as? [AXUIElement] ?? [], next = 0
            while next < queue.count, next < 4000 {
                let item = queue[next]
                next += 1
                if matches(item) {
                    let parent = Self.value(item, kAXParentAttribute).map { Self.value($0 as! AXUIElement, kAXRoleAttribute) as? String ?? "" }
                    lines.append("\(Self.value(item, kAXRoleAttribute) as? String ?? "") in \(parent ?? "") \(Self.frame(item) ?? .zero)")
                }
                queue += (Self.value(item, kAXVisibleRowsAttribute) ?? Self.value(item, kAXChildrenAttribute)) as? [AXUIElement] ?? []
            }
            return lines.joined(separator: "\n") + "\nused \(fileFrame(in: window).map { "\($0)" } ?? "nil")\nspot \(FileGuide.spot(for: fileFrame(in: window), in: window))"
        }

        private func matches(_ item: AXUIElement) -> Bool {
            if let url = Self.value(item, kAXURLAttribute) as? URL {
                return url.standardizedFileURL.path == file.standardizedFileURL.path
            }
            return Self.value(item, kAXFilenameAttribute) as? String == file.lastPathComponent
        }

        private static func value(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success ? value : nil
        }

        private static func frame(_ item: AXUIElement) -> NSRect? {
            var point = CGPoint.zero, size = CGSize.zero
            guard let p = value(item, kAXPositionAttribute), let s = value(item, kAXSizeAttribute),
                  CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
                  AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size),
                  size.width > 0, size.height > 0 else { return nil }
            return FileGuide.flip(CGRect(origin: point, size: size))
        }
    }
}
