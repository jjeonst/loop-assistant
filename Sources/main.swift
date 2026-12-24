import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let stage = Stage()
    private let monitor = LoadMonitor()
    private let brain = Brain()
    private let chat = ChatPanel()
    private var question = ""
    private var stopwatch: Stopwatch?
    private var stopwatchTimer: Timer?
    private var isPointing = false
    private var spot = FileGuide.Spot(center: .zero, pointsLeft: false, pointsUp: true)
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
        stage.onMoved = { [weak self] in
            // A drag away from a file is only temporary.
            if self?.isPointing == false { UserDefaults.standard.set(NSStringFromPoint($0), forKey: "center") }
        }
        connectChat()
        addEditMenu()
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
        startChat()
    }

    private func dismiss() {
        turn += 1
        endChat()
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

    // MARK: Chat

    @objc private func startChat() {
        let place = here
        begin()
        let id = turn
        draw(.icon("wave"), at: place) { [weak self] in
            self?.chat.embrace(animated: self?.stage.isCalm == false)
            self?.after(0.6, id) {
                $0.draw(.icon("listen"))
                $0.after(10, id) { $0.stage.rest() }
            }
        }
        chat.open()
        if stage.isCalm { chat.embrace(animated: false) }
        brain.prepare()
    }

    private func endChat() {
        chat.close()
        brain.forget()
    }

    /// Draws a scene with the chat panel under it.
    private func draw(_ scene: Scene, at center: NSPoint? = nil, arrival: (() -> Void)? = nil) {
        var scene = scene
        scene.roomBelow = ChatPanel.room
        stage.show(scene, at: center, icon: iconPoint, arrival: arrival)
    }

    private func connectChat() {
        stage.onLayout = { [weak self] in self?.chat.follow($0, in: $1) }
        chat.onCancel = { [weak self] in self?.dismiss() }
        chat.onSubmit = { [weak self] in self?.ask($0) }
        brain.onOrder = { [weak self] in self?.follow($0) }
        brain.onText = { [weak self] in
            guard let self, self.chat.isOpen else { return }
            self.chat.show(question: self.question, answer: $0, sources: $1)
        }
        brain.onSearch = { [weak self] in
            guard let self, self.chat.isOpen else { return }
            self.draw(.icon("search"))
            self.chat.show(question: self.question, answer: Strings.text("chat.searching"))
        }
        brain.onDone = { [weak self] in
            // An answer without a drawing still ends the thinking loop.
            self?.stage.rest()
        }
        brain.onFailure = { [weak self] failure in
            guard let self, self.chat.isOpen else { return }
            self.draw(.icon("failed"))
            self.chat.show(question: self.question, answer: Strings.text("chat.\(failure.rawValue)"))
        }
    }

    private func ask(_ text: String) {
        guard !brain.isBusy else { return }
        turn += 1
        question = text
        chat.clearInput()
        chat.show(question: text, answer: nil)
        draw(.icon("think"))
        brain.ask(text)
    }

    /// Orders were checked by `Brain`. None of them changes a file.
    private func follow(_ order: Brain.Order) {
        guard chat.isOpen else { return }
        switch order {
        case .shape(let name): draw(.icon(name))
        case .place(let name): draw(.place(name))
        case .digits(let value): draw(.row(value, isLive: false))
        case .stopwatch: startStopwatch()
        case .latestDownload: showLatestDownload()
        case .themes: chooseTheme()
        case .open(let request): open(request)
        }
    }

    /// Opens something on the Mac, moves beside it and, for the weather, lets Claude explain it.
    private func open(_ request: Desk.Request) {
        let id = turn
        draw(.icon("point"))
        Desk.open(request) { [weak self] opened in
            guard let self, self.turn == id, self.chat.isOpen else { return }
            guard let opened else { return self.explain(Strings.text("screen.failed"), id) }
            if let window = opened.window {
                self.stage.glide(to: Desk.spot(beside: window), speed: 7)
                // The opened app has the keyboard now; take it back for the next question.
                self.chat.focus()
            }
            if case .weather = request { self.explain(opened.text ?? Strings.text("screen.unread"), id) }
            else { self.after(0.8, id) { $0.draw(.icon("done")) } }
        }
    }

    /// The first, short answer may still be arriving.
    private func explain(_ screen: String, _ id: Int) {
        if CommandLine.arguments.contains("--trace") {
            FileHandle.standardError.write(Data("SENT \(screen)\nEND\n".utf8))
        }
        guard brain.isBusy else { return brain.explain(screen) }
        after(0.1, id) { $0.explain(screen, id) }
    }

    /// Copy, paste and the like only work in the chat field when the app has an Edit menu.
    private func addEditMenu() {
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                     ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        let main = NSMenu(), entry = NSMenuItem()
        entry.submenu = edit
        main.addItem(entry)
        NSApp.mainMenu = main
    }

    /// Starts a new action and makes sure the load monitor is watching.
    private func begin() {
        turn += 1
        endChat()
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
            endChat()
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

    /// Shows a file in Finder, then slithers over and points at it.
    private func point(to file: URL) {
        begin()
        let id = turn
        FileGuide.reveal(file) { [weak self] target in
            guard let self, self.turn == id else { return }
            self.isPointing = true
            self.spot.pointsUp = true
            guard let target, let window = target.windowFrame else {
                return self.stage.show(self.pointScene(file), at: self.here, icon: self.iconPoint)
            }
            self.spot = FileGuide.spot(for: target.fileFrame(in: window), in: window)
            if CommandLine.arguments.contains("--trace") {
                FileHandle.standardError.write(Data((target.describe() + "\n").utf8))
            }
            self.stage.show(self.pointScene(file), at: self.spot.center, icon: self.iconPoint)
            self.follow(target, id, last: window)
        }
    }

    private func pointScene(_ file: URL) -> Scene {
        .icon("point", title: Strings.text("found.title"), detail: file.lastPathComponent,
              mirrored: spot.pointsLeft, flipped: !spot.pointsUp)
    }

    /// Keeps pointing at the file while its window moves, and comes back after a drag.
    private func follow(_ target: FileGuide.Target, _ id: Int, last: NSRect, isMoving: Bool = false) {
        after(isMoving ? 0.03 : 0.15, id) { me in
            guard !me.stage.isDragged else { return me.follow(target, id, last: last) }
            // The window was closed, minimized or left on another space.
            guard let window = target.windowFrame else { return me.dismiss() }
            let spot = FileGuide.spot(for: target.fileFrame(in: window), in: window)
            let moves = window != last
            if spot.hasSameDirection(as: me.spot) {
                me.stage.glide(to: spot.center, speed: moves || isMoving ? 24 : 9)
            } else if !moves {
                // There is only room on the other side now.
                me.spot = spot
                me.stage.show(me.pointScene(target.file), at: spot.center, icon: me.iconPoint)
            }
            me.follow(target, id, last: window, isMoving: moves)
        }
    }

    /// Lets Loop see where a file is inside a Finder window. macOS shows its own dialog.
    @objc private func askForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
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
        add("menu.chat", #selector(startChat), to: menu)
        add("menu.latest", #selector(showLatestDownload), to: menu)
        add("menu.stopwatch", #selector(startStopwatch), to: menu)
        if stopwatch != nil { add("menu.endStopwatch", #selector(endStopwatch), to: menu) }
        menu.addItem(.separator())

        add("menu.theme", #selector(chooseTheme), to: menu)
        add("menu.pause", #selector(togglePause), to: menu)
        menu.items.last?.state = monitor.isManuallyPaused ? .on : .off
        if !AXIsProcessTrusted() { add("menu.accessibility", #selector(askForAccessibility), to: menu) }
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

    /// `--ask <question>`, `--brain <program>`, `--open`, `--point <file>`, `--stopwatch`, `--themes`, `--pick <number>`, `--drag`, `--drag-away`, `--allow-accessibility`, `--trace`, `--read <bundle id>`,
    /// `--hide-after <seconds>`,
    /// `--record <folder>`
    private func runDevelopmentCommand() {
        let arguments = CommandLine.arguments
        func value(_ flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            if let path = value("--brain") { self.brain.executable = URL(fileURLWithPath: path) }
            if let text = value("--ask") {
                self.startChat()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.ask(text) }
            }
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
            if arguments.contains("--allow-accessibility") {
                self.askForAccessibility()
                Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { timer in
                    guard AXIsProcessTrusted() else { return }
                    timer.invalidate()
                    FileHandle.standardError.write(Data("allowed\n".utf8))
                }
            }
            if arguments.contains("--drag-away") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) {
                    let from = self.stage.center
                    self.stage.beginDrag(at: from)
                    self.stage.continueDrag(to: NSPoint(x: from.x - 260, y: from.y + 120))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.stage.endDrag(at: .zero) }
                }
            }
            if let bundle = value("--read") {
                let text = WindowReader.frontWindow(of: bundle).map { "\($0.frame)\n" + WindowReader.text(of: $0) } ?? "no window"
                FileHandle.standardError.write(Data((text + "\nEND\n").utf8))
            }
            if arguments.contains("--trace") {
                Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                    let p = self.stage.apparentCenter
                    FileHandle.standardError.write(Data("\(Int(p.x)) \(Int(p.y)) \(self.stage.isVisible)\n".utf8))
                }
            }
            if let folder = value("--record") {
                for i in 0..<100 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.15) {
                        self.stage.writeImage(to: URL(fileURLWithPath: folder)
                            .appendingPathComponent(String(format: "%03d.png", i)))
                        self.chat.writeImage(to: URL(fileURLWithPath: folder)
                            .appendingPathComponent(String(format: "chat%03d.png", i)))
                    }
                }
            }
            if let seconds = value("--hide-after").flatMap(Double.init) {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { self.dismiss() }
            }
        }
    }
}

// Writing to a chat process that just ended must not end Loop too.
signal(SIGPIPE, SIG_IGN)

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
