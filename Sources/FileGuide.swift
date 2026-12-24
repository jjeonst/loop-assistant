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

    /// Reveals a file, then reports the frame of the Finder window showing it.
    static func reveal(_ url: URL, completion: @escaping (NSRect?) -> Void) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
        waitForFinder(attempts: 15, last: nil, completion: completion)
    }

    /// Waits until the front Finder window has stopped moving.
    private static func waitForFinder(attempts: Int, last: NSRect?, completion: @escaping (NSRect?) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let isFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
            let current = isFront ? finderWindow() : nil
            if (current != nil && current == last) || attempts == 0 { return completion(current) }
            waitForFinder(attempts: attempts - 1, last: current, completion: completion)
        }
    }

    private static func finderWindow() -> NSRect? {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
              let primary = NSScreen.screens.first else { return nil }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows where window[kCGWindowOwnerPID as String] as? pid_t == finder.processIdentifier
            && window[kCGWindowLayer as String] as? Int == 0 {
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 200, rect.height > 150
            else { continue }
            // Quartz measures from the top of the primary screen, AppKit from the bottom.
            return NSRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }

    /// A place beside the window, or over its lower right corner when there is no room.
    static func spot(beside window: NSRect) -> (center: NSPoint, pointsLeft: Bool) {
        let middle = NSPoint(x: window.midX, y: window.midY), reach: CGFloat = 74
        let area = (NSScreen.screens.first { $0.frame.contains(middle) } ?? NSScreen.main)?.visibleFrame ?? window
        if window.maxX + reach * 2 <= area.maxX { return (NSPoint(x: window.maxX + reach, y: middle.y), true) }
        if window.minX - reach * 2 >= area.minX { return (NSPoint(x: window.minX - reach, y: middle.y), false) }
        return (NSPoint(x: min(window.maxX, area.maxX) - reach, y: max(window.minY, area.minY) + reach * 1.6), true)
    }
}
