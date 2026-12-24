import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = AssistantPanel()
    private let monitor = LoadMonitor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.image = menuBarIcon()
        item.button?.setAccessibilityLabel("DK")
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        monitor.onChange = { [weak self] in self?.pauseChanged($0) }

        // Development helpers.
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
            snapshot(to: arguments[index + 1])
            NSApp.terminate(nil)
        }
        if arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.open() }
        }
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else if panel.isVisible {
            close()
        } else {
            open()
        }
    }

    private func open() {
        guard let button = item.button, let window = button.window else { return }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let area = (window.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        let x = min(max(anchor.midX - panel.frame.width / 2, area.minX + 8), area.maxX - panel.frame.width - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: anchor.minY - 6))
        // Poll first: a pause found here must not close the panel the user just opened.
        monitor.startPolling()
        panel.orderFrontRegardless()
        panel.show(monitor.reason)
        panel.circle.burst()
    }

    private func close() {
        monitor.stopPolling()
        panel.orderOut(nil)
        panel.circle.isAnimating = false
    }

    private func pauseChanged(_ reason: PauseReason?) {
        // Get out of the way when a game or full-screen app comes to the front.
        if reason == .game, panel.isVisible { close() } else { panel.show(reason) }
    }

    private func showMenu() {
        let menu = NSMenu()
        let pause = NSMenuItem(title: Strings.text("menu.pause"), action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        pause.state = monitor.isManuallyPaused ? .on : .off
        menu.addItem(pause)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: Strings.text("menu.quit"), action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: ""))
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func togglePause() { monitor.isManuallyPaused.toggle() }

    private func menuBarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor(srgbRed: 0.95, green: 0.20, blue: 0.16, alpha: 1).set()
            let ring = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 15, height: 15))
            ring.lineWidth = 1.4
            ring.stroke()
            for turn in [0.0, Double.pi] {
                let triangle = NSBezierPath()
                for k in 0..<3 {
                    let a = Double(k) / 3 * 2 * .pi + turn + .pi / 2
                    let p = NSPoint(x: 9 + cos(a) * 7, y: 9 + sin(a) * 7)
                    k == 0 ? triangle.move(to: p) : triangle.line(to: p)
                }
                triangle.close()
                triangle.lineWidth = 0.9
                triangle.stroke()
            }
            NSBezierPath(ovalIn: NSRect(x: 7, y: 7, width: 4, height: 4)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    private func snapshot(to path: String) {
        guard let view = panel.contentView, let layer = view.layer,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 752, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        CATransaction.flush()
        context.cgContext.scaleBy(x: 2, y: 2)
        layer.render(in: context.cgContext)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
