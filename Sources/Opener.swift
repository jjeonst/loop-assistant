import AppKit

/// Opens something without showing it yet, so the lasso can bring its window in.
enum Opener {
    /// A window waiting out of sight. It is shown when the lasso catches it, and in any case at the end.
    final class Catch {
        var frame: NSRect { mover.frame }
        private let mover: WindowMover, app: NSRunningApplication
        private var isShown = false, isBack = false

        fileprivate init(_ mover: WindowMover, _ app: NSRunningApplication) {
            self.mover = mover
            self.app = app
        }

        func move(by distance: CGFloat?) {
            // Until it is caught, the window stays in its hiding place.
            if let distance { return isShown ? mover.shift(by: distance) : () }
            isBack = true
            mover.finish()
            show()
        }

        func show() {
            guard !isShown else { return }
            isShown = true
            Opener.show(app)
        }

        /// The user may have sent Loop away in the meantime. The window must never stay hidden.
        deinit { if !isBack { move(by: nil) } }
    }

    private static let queue = DispatchQueue(label: "opener", qos: .userInteractive)

    /// Calls back with nil when the app is already in front of the user or has no window to catch.
    /// It is up to the caller to open the item normally then.
    static func bring(_ url: URL, completion: @escaping (Catch?) -> Void) {
        let program = url.pathExtension == "app" ? url : NSWorkspace.shared.urlForApplication(toOpen: url)
        guard AXIsProcessTrusted(), let program, let bundle = Bundle(url: program)?.bundleIdentifier else { return completion(nil) }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
        if let running, running.isActive, WindowReader.frontWindow(of: bundle) != nil { return completion(nil) }

        queue.async {
            // Hiding the app does not work: many apps come back by themselves, with the window in place.
            let before = running.map { WindowMover.windows(of: $0.processIdentifier) } ?? []
            let old = before.first.flatMap(WindowMover.init(window:))
            old?.stash()

            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            if url == program { NSWorkspace.shared.openApplication(at: url, configuration: configuration) }
            else { NSWorkspace.shared.open(url, configuration: configuration, completionHandler: nil) }

            let isFolder = url.hasDirectoryPath && url != program
            let mover = wait(for: bundle, before, old, patience: isFolder ? 1.2 : 0.4)
            if let old, mover !== old { old.finish() }
            let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
            DispatchQueue.main.async {
                guard let mover, let app else {
                    app.map(show)
                    return completion(nil)
                }
                completion(Catch(mover, app))
            }
        }
    }

    /// The new window if one opens, or else the app's front window after a moment.
    private static func wait(for bundle: String, _ before: [AXUIElement], _ old: WindowMover?, patience: Double) -> WindowMover? {
        let started = Date()
        var app: NSRunningApplication?
        while Date().timeIntervalSince(started) < 8 {
            app = app ?? NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
            let windows = app.map { WindowMover.windows(of: $0.processIdentifier, timeout: 0.05) } ?? []
            if let new = windows.first(where: { window in !before.contains { CFEqual($0, window) } }), let mover = WindowMover(window: new) {
                // Faster than the eye.
                mover.stash()
                log("new window \(mover.frame)")
                return mover
            }
            if let first = windows.first, !before.isEmpty, Date().timeIntervalSince(started) > patience {
                log("same window")
                if let old, old.isSame(as: first) { return old }
                let mover = WindowMover(window: first)
                mover?.stash()
                return mover
            }
            usleep(3_000)
        }
        return nil
    }

    /// Development only.
    private static func log(_ text: String) {
        if CommandLine.arguments.contains("--trace") { FileHandle.standardError.write(Data("OPENER \(text)\n".utf8)) }
    }

    private static func show(_ app: NSRunningApplication) {
        app.unhide()
        guard let url = app.bundleURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}
