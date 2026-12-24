import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let stage = Stage()
    private let monitor = LoadMonitor()
    private var stopwatch: Stopwatch?
    private var stopwatchTimer: Timer?
    private var isPointing = false
    /// Changes with every new action, so delayed steps of an older one are dropped.
    private var turn = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.image = menuBarIcon()
        item.button?.setAccessibilityLabel("Loop")
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        monitor.onChange = { [weak self] in self?.pauseChanged($0) }
        stage.onClick = { [weak self] in self?.lineClicked() }
        stage.onClosed = { [weak self] in self?.monitor.stopPolling() }
        stage.onPick = { [weak self] theme in
            self?.turn += 1
            guard let self, let theme else { return }
            Theme.current = theme
            self.stage.setTheme(theme)
        }
        stage.onMoved = { UserDefaults.standard.set(NSStringFromPoint($0), forKey: "center") }
        runDevelopmentCommand()
    }

    // MARK: Actions

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true { showMenu() }
        else if stage.isVisible { dismiss() } else { summon() }
    }

    private func summon() {
        if stopwatch != nil { return showStopwatch() }
        begin()
        let id = turn
        stage.show(.icon("wave", title: Strings.text("greeting")), at: home, icon: iconPoint) { [weak self] in
            self?.after(1.2, id) { $0.listen() }
        }
    }

    private func listen() {
        let id = turn
        stage.show(.icon("listen", title: Strings.text("greeting"), detail: Strings.text("subtitle")), icon: iconPoint)
        // Nothing to answer yet, so stop turning after a while.
        after(10, id) { $0.stage.rest() }
    }

    private func dismiss() {
        turn += 1
        stopwatchTimer?.invalidate()
        stage.hide()
    }

    private func finish() {
        begin()
        let id = turn
        stage.show(.icon("done"), icon: iconPoint) { [weak self] in
            self?.after(0.7, id) { $0.dismiss() }
        }
    }

    private func lineClicked() {
        if stopwatch != nil {
            stopwatch?.toggle()
            showStopwatch()
        } else if isPointing { finish() }
    }

    /// Starts a new action and makes sure the load monitor is watching.
    private func begin() {
        turn += 1
        isPointing = false
        stopwatchTimer?.invalidate()
        if !stage.isVisible { monitor.startPolling() }
        stage.isCalm = monitor.reason != nil || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func after(_ seconds: Double, _ id: Int, _ action: @escaping (AppDelegate) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.turn == id, self.stage.isVisible else { return }
            action(self)
        }
    }

    private func pauseChanged(_ reason: PauseReason?) {
        stage.isCalm = reason != nil || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reason != nil { stage.rest() }
        // Get out of the way when a game or full-screen app comes to the front.
        if reason == .game, stage.isVisible {
            turn += 1
            stopwatchTimer?.invalidate()
            stage.hideImmediately()
        }
    }

    // MARK: Positions

    private var iconPoint: NSPoint {
        guard let button = item.button, let window = button.window else { return .zero }
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        return NSPoint(x: rect.midX, y: rect.minY)
    }

    /// Stay where Loop is, or start from home when it is hidden or showing the gallery.
    private var here: NSPoint? { stage.isVisible && !stage.isGallery ? nil : home }

    /// Where the user last left Loop, or just below the menu bar icon.
    private var home: NSPoint {
        if let saved = UserDefaults.standard.string(forKey: "center").map(NSPointFromString),
           NSScreen.screens.contains(where: { $0.visibleFrame.contains(saved) }) { return saved }
        return NSPoint(x: iconPoint.x, y: iconPoint.y - 120)
    }

    // MARK: Files

    @objc private func showLatestDownload() {
        // The first read can wait on a permission prompt, so keep it off the main thread.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let file = FileGuide.latestDownload()
            DispatchQueue.main.async {
                guard let self else { return }
                if let file { return self.point(to: file) }
                self.begin()
                self.stage.show(.icon("failed", title: Strings.text("found.none"),
                                      detail: Strings.text("found.noneDetail")),
                                at: self.here, icon: self.iconPoint)
            }
        }
    }

    /// Shows a file in Finder, then slithers over and points at that window.
    private func point(to file: URL) {
        begin()
        let id = turn
        FileGuide.reveal(file) { [weak self] window in
            guard let self, self.turn == id else { return }
            let spot = window.map(FileGuide.spot)
            self.isPointing = true
            self.stage.show(.icon("point", title: Strings.text("found.title"), detail: file.lastPathComponent,
                                  mirrored: spot?.pointsLeft ?? false),
                            at: spot?.center ?? self.here, icon: self.iconPoint)
        }
    }

    // MARK: Stopwatch

    @objc private func startStopwatch() {
        if stopwatch == nil { stopwatch = Stopwatch() }
        showStopwatch()
    }

    @objc private func endStopwatch() {
        stopwatch = nil
        if stage.isVisible { finish() }
    }

    private func showStopwatch() {
        let place = here
        begin()
        updateStopwatch(at: place)
    }

    private func updateStopwatch(at center: NSPoint? = nil) {
        guard let stopwatch else { return }
        stage.show(.row(stopwatch.text, isLive: true), at: center, icon: iconPoint)
        guard stopwatch.isRunning else { return }
        // Wake up once per second, right after the value changes.
        let wait = 1 - stopwatch.elapsed.truncatingRemainder(dividingBy: 1) + 0.01
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in self?.updateStopwatch() }
        RunLoop.main.add(timer, forMode: .common)
        stopwatchTimer = timer
    }

    // MARK: Menu

    private func showMenu() {
        let menu = NSMenu()
        func add(_ key: String, _ action: Selector, to menu: NSMenu) {
            let entry = NSMenuItem(title: Strings.text(key), action: action, keyEquivalent: "")
            entry.target = self
            menu.addItem(entry)
        }
        add("menu.latest", #selector(showLatestDownload), to: menu)
        add("menu.stopwatch", #selector(startStopwatch), to: menu)
        if stopwatch != nil { add("menu.endStopwatch", #selector(endStopwatch), to: menu) }
        menu.addItem(.separator())

        add("menu.theme", #selector(chooseTheme), to: menu)
        add("menu.pause", #selector(togglePause), to: menu)
        menu.items.last?.state = monitor.isManuallyPaused ? .on : .off
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: Strings.text("menu.quit"), action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: ""))
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func togglePause() { monitor.isManuallyPaused.toggle() }

    /// Every theme comes in from the edges of the screen. The picked one goes home.
    @objc private func chooseTheme() {
        begin()
        guard let area = item.button?.window?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        stage.show(.gallery(Theme.all, in: area.size), at: NSPoint(x: area.midX, y: area.midY), icon: iconPoint)
    }

    private func menuBarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 2.5, y: 4.5))
            path.curve(to: NSPoint(x: 9, y: 9), controlPoint1: NSPoint(x: 4, y: 12), controlPoint2: NSPoint(x: 7, y: 17))
            path.curve(to: NSPoint(x: 15.5, y: 13), controlPoint1: NSPoint(x: 11, y: 1), controlPoint2: NSPoint(x: 13, y: 5))
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: Development

    /// `--open`, `--point <file>`, `--stopwatch`, `--themes`, `--pick <number>`, `--drag`, `--hide-after <seconds>`,
    /// `--record <folder>`
    private func runDevelopmentCommand() {
        let arguments = CommandLine.arguments
        func value(_ flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            if arguments.contains("--open") { self.summon() }
            if arguments.contains("--stopwatch") { self.startStopwatch() }
            if let path = value("--point") { self.point(to: URL(fileURLWithPath: path)) }
            if arguments.contains("--themes") { self.chooseTheme() }
            if let index = value("--pick").flatMap(Int.init) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { self.stage.pick(index) }
            }
            if arguments.contains("--drag") {
                let steps = 40, from = self.home
                for i in 0...steps {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(i) * 0.016) {
                        let mouse = NSPoint(x: from.x + CGFloat(i) * 12, y: from.y - CGFloat(i) * 5)
                        if i == 0 { self.stage.beginDrag(at: mouse) } else { self.stage.continueDrag(to: mouse) }
                        if i == steps { self.stage.endDrag(at: mouse) }
                    }
                }
            }
            if let folder = value("--record") {
                for i in 0..<60 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.15) {
                        self.stage.writeImage(to: URL(fileURLWithPath: folder)
                            .appendingPathComponent(String(format: "%02d.png", i)))
                    }
                }
            }
            if let seconds = value("--hide-after").flatMap(Double.init) {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { self.dismiss() }
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
