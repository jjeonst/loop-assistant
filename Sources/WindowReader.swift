import AppKit

/// Finds an app's front window and reads the text shown in it. This is used for the Weather
/// app only; `Hands` reads the apps the user has allowed.
enum WindowReader {
    struct Window {
        let id: CGWindowID
        let process: pid_t
        let frame: NSRect
    }

    static func frontWindow(of bundle: String) -> Window? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return nil }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows where window[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier
            && window[kCGWindowLayer as String] as? Int == 0 {
            guard let id = window[kCGWindowNumber as String] as? CGWindowID, let frame = FileGuide.frame(of: window),
                  frame.width > 200, frame.height > 150 else { continue }
            return Window(id: id, process: app.processIdentifier, frame: frame)
        }
        return nil
    }

    /// Visible text in reading order. Needs the Accessibility permission; empty without it.
    static func text(of window: Window, limit: Int = 3000) -> String {
        guard AXIsProcessTrusted() else { return "" }
        let app = AXUIElementCreateApplication(window.process)
        AXUIElementSetMessagingTimeout(app, 0.3)
        let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        var stack = Array(windows.prefix(1)), lines: [String] = [], length = 0, visited = 0
        let deadline = Date() + 2
        while let item = stack.popLast(), visited < 3000, length < limit, Date() < deadline {
            visited += 1
            for name in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
                guard let text = (value(item, name) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !text.isEmpty, text.count < 400, lines.last != text else { continue }
                lines.append(text)
                length += text.count
                break
            }
            stack += (value(item, kAXChildrenAttribute) as? [AXUIElement] ?? []).reversed()
        }
        return String(lines.joined(separator: "\n").prefix(limit))
    }

    private static func value(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success ? value : nil
    }
}
