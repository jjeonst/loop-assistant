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
    /// What to draw once the line is back from a window.
    private var held: Scene?
    /// The line is at a window and comes back by itself.
    private var isAway = false
    /// The app Loop is using right now, and how often Claude has looked at it.
    private var hands: Hands?, rounds = 0
    private let card = PreviewCard()
    /// A song was asked for, so the line plays the DJ.
    private let planner = Planner(), files = Files(), direct = Direct()
    /// Claude has read a page or mail for this question, which could try to give it orders.
    private var hasForeignText = false
    private var isDJ = false
    /// Set while a song is only to wait its turn: as the next one or the last one.
    private var queueAsNext: Bool?
    private var countdown: (end: Date, total: Double, stopsMusic: Bool, activity: NSObjectProtocol)?
    private var countdownTimer: Timer?, isTiming = false
    /// Until when the wheel keeps the answer to itself.
    private var secretUntil = Date.distantPast, secret: (String, [URL])?
    private var previewed = -1
    private var spot = FileGuide.Spot(center: .zero, pointsLeft: false, pointsUp: true)
    private let inbox = NoticeInbox(), slurm = Slurm()
    /// News that wait for a good moment, and the last few for the menu.
    private var waiting: [Notice] = [], recent: [Notice] = [], isNotice = false, noticeTimer: Timer?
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
        connectNotices()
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
        } else if isPointing { finish() } else if hands != nil { stopUsing() } else if isTiming || isNotice { dismiss() }
    }

    // MARK: Chat

    @objc private func startChat() {
        let place = here
        begin()
        let id = turn
        draw(.icon("wave"), at: place) { [weak self] in
            self?.embrace()
            self?.after(0.6, id) {
                $0.draw(.icon("listen"))
                $0.after(10, id) { $0.stage.rest() }
            }
        }
        let front = NSWorkspace.shared.frontmostApplication
        brain.frontApp = front == .current ? nil : front?.bundleURL?.deletingPathExtension().lastPathComponent
        chat.open()
        if stage.isCalm { chat.embrace(animated: false) }
        brain.prepare()
    }

    private func endChat() {
        hands = nil
        isAway = false
        card.close()
        chat.close()
        brain.forget()
    }

    /// Draws a scene with the chat panel under it.
    private func draw(_ scene: Scene, at center: NSPoint? = nil, arrival: (() -> Void)? = nil) {
        var scene = scene
        scene.roomBelow = ChatPanel.room
        if stage.isTracing, isAway { held = scene; return }
        stage.show(scene, at: center, icon: iconPoint, arrival: arrival ?? embrace)
    }

    /// The card grows around the first drawing that arrives, even if a quick question replaced the greeting.
    private func embrace() {
        if chat.isOpen { chat.embrace(animated: !stage.isCalm) }
    }

    private func connectChat() {
        stage.onLayout = { [weak self] in self?.chat.follow($0, in: $1) }
        chat.onCancel = { [weak self] in self?.dismiss() }
        chat.onSubmit = { [weak self] in self?.ask($0) }
        brain.onMissed = { [weak self] in
            self?.log("MISSED \($0) | \($1)")
            if !CommandLine.arguments.contains("--trace") { Missed.add($0, $1) }
        }
        brain.onOrder = { [weak self] in self?.follow($0) }
        brain.onText = { [weak self] in
            guard let self, self.chat.isOpen else { return }
            let wait = self.secretUntil.timeIntervalSinceNow
            if wait > 0 {
                // The text arrives in pieces; only the longest one counts.
                if self.secret == nil {
                    self.after(wait + 0.05, self.turn) { me in
                        guard let (text, pages) = me.secret else { return }
                        me.secret = nil
                        me.chat.show(question: me.question, answer: text, sources: pages)
                    }
                }
                self.secret = ($0, $1)
                return
            }
            self.secret = nil
            self.chat.show(question: self.question, answer: $0, sources: $1)
            self.log("SAID \($0.replacingOccurrences(of: "\n", with: " "))")
            if !$1.isEmpty { self.fetchPreview(of: $1) }
        }
        brain.onSearch = { [weak self] in
            guard let self, self.chat.isOpen else { return }
            self.stage.travel(.search)
            self.chat.show(question: self.question, answer: Strings.text("chat.searching"))
        }
        brain.onDone = { [weak self] in
            // An answer without a drawing still ends the thinking loop.
            self?.log("DONE")
            self?.stage.rest()
        }
        brain.onFailure = { [weak self] failure in
            guard let self, self.chat.isOpen else { return }
            self.endUse()
            self.draw(.icon("failed"))
            self.chat.show(question: self.question, answer: Strings.text("chat.\(failure.rawValue)"))
        }
    }

    private func ask(_ text: String) {
        guard !brain.isBusy else { return }
        log("ASK")
        secretUntil = .distantPast
        secret = nil
        queueAsNext = nil
        rounds = 0
        hasForeignText = false
        turn += 1
        hands = nil
        isAway = false
        card.close()
        question = text
        chat.clearInput()
        chat.show(question: text, answer: nil)
        // A new question calls the line back right away.
        var thinking = Scene.icon("think")
        thinking.roomBelow = ChatPanel.room
        stage.show(thinking, icon: iconPoint, arrival: embrace)
        brain.ask(text)
    }

    /// Orders were checked by `Brain`.
    private func follow(_ order: Brain.Order) {
        guard chat.isOpen else { return }
        log("ORDER \(order)")
        switch order {
        case .steps(let steps): return take(steps)
        case .plan(let steps): return plan(steps)
        case .files(let order): return files(order)
        case .direct(let calls): return direct(calls)
        case .queue(let song, let isNext):
            queueAsNext = isNext
            return use("Music", song: song, plays: true)
        case .use(let app, let song, let plays, let page): return use(app, song: song, plays: plays, page: page)
        default: break
        }
        let plays = isDJ && hands != nil && [.shape("music"), .shape("done"), .shape("play")].contains(order)
        // Work that took several rounds deserves a firework.
        var isProud = hands != nil && rounds >= 2
        if [.shape("failed"), .shape("question"), .shape("knot"), .shape("bubble")].contains(order) { isProud = false }
        endUse()
        if plays { return draw(.act(.spin)) }
        if isProud, case .shape(let name) = order {
            held = nil
            isAway = true
            let id = turn
            return stage.travel(.firework) { [weak self] in self?.after(0, id) { $0.returnFromWindow(as: name) } }
        }
        if order == .shape("wheel") {
            secretUntil = Date() + (stage.isCalm ? 0 : 4.6)
            chat.show(question: question, answer: "...")
            return draw(.act(.wheel()))
        }
        switch order {
        case .shape(let name): draw(.icon(name))
        case .place(let name): draw(.place(name))
        case .digits(let value): draw(.row(value, isLive: false))
        case .stopwatch: startStopwatch()
        case .dismiss:
            draw(.icon("wave"))
            let id = turn
            // Once the farewell can be read.
            whenIdle(id) { $0.after(0.9, id) { $0.dismiss() } }
        case .watch(let job): watch(job)
        case .timer(let seconds, let stopsMusic):
            guard stopsMusic else { return startCountdown(Double(seconds)) }
            draw(.icon("music"))
            // The timer replaces the chat, so the user is asked about Music right away.
            allow("com.apple.Music", "Music", turn) { $0.startCountdown(Double(seconds), stopsMusic: true) }
        case .volume(let volume):
            switch volume.apply() {
            case true?: draw(.act(.louder))
            case false?: draw(.act(.quieter))
            case nil:
                draw(.icon("failed"))
                Missed.add(question, "The sound output has no volume control.")
                let id = turn
                whenIdle(id) { $0.chat.show(question: $0.question, answer: Strings.text("volume.none")) }
            }
        case .latestDownload: showLatestDownload()
        case .themes: chooseTheme()
        case .open(let request): open(request)
        case .search, .use, .steps, .queue, .plan, .files, .direct: break
        }
    }

    /// Opens something on the Mac, moves beside it and draws around its window. For the weather,
    /// Claude also explains it.
    private func open(_ request: Desk.Request) {
        let id = turn
        draw(.icon(request.icon))
        if case .picture(let query) = request {
            return Lookup.picture(query) { [weak self] found in
                guard let self, self.turn == id, self.chat.isOpen else { return }
                if let found { self.catchCard(found, icon: request.icon) } else { self.say(Strings.text("picture.none"), as: "failed", id) }
            }
        }
        Desk.open(request) { [weak self] opened in
            guard let self, self.turn == id, self.chat.isOpen else { return }
            guard let opened else { return self.explain(Strings.text("screen.failed"), id) }
            if let window = opened.window {
                self.held = nil
                self.isAway = true
                let home = { [weak self] in self?.after(0.3, id) { $0.returnFromWindow(as: request.icon) } ?? () }
                self.stage.glide(to: Desk.spot(beside: window), speed: 7)
                if let prey = opened.prey {
                    self.stage.lasso(window, onCatch: prey.show, move: prey.move, arrival: home)
                } else if case .directions = request {
                    self.stage.travel(.plane(to: self.stage.local(window))) { [weak self] in self?.after(0, id) { $0.returnFromWindow(as: request.icon) } }
                } else { self.stage.trace(window, arrival: home) }
                // The opened app has the keyboard now; take it back for the next question.
                self.chat.focus()
            }
            if case .weather = request { self.explain(opened.text ?? Strings.text("screen.unread"), id) }
            else { self.after(0.8, id) { $0.say(opened.note, as: request.icon, id) } }
        }
    }

    // MARK: Pictures

    /// Shows the page an answer is based on, once per question.
    private func fetchPreview(of pages: [URL]) {
        guard previewed != turn else { return }
        previewed = turn
        let id = turn
        Lookup.preview(of: pages) { [weak self] found in
            guard let self, let found, self.turn == id, self.chat.isOpen else { return }
            self.catchCard(found, icon: "search")
        }
    }

    private func catchCard(_ content: PreviewCard.Content, icon: String) {
        let id = turn, middle = NSPoint(x: chat.frame.midX, y: chat.frame.midY)
        guard let area = (NSScreen.screens.first { $0.frame.contains(middle) } ?? NSScreen.main)?.visibleFrame else { return }
        card.prepare(content, beside: chat.frame, in: area)
        let last = stage.scene
        held = last
        isAway = true
        stage.lasso(card.frame, move: { [weak self] in self?.card.place(at: $0 ?? 0) }) { [weak self] in
            self?.after(0.3, id) { $0.returnFromWindow(as: icon) }
        }
    }

    // MARK: Calendar and reminders

    private func plan(_ steps: [Planner.Step]) {
        guard let first = steps.first else { return }
        let id = turn, isEvent = planner.isEvent(first), icon = isEvent ? "calendar" : "done"
        draw(.icon(isEvent ? "calendar" : "note"))
        rounds += 1
        guard rounds <= 6 else { return whenIdle(id) { $0.say(Strings.text("use.tooLong"), as: "knot", id) } }
        planner.open(events: isEvent) { [weak self] isAllowed in
            self?.whenIdle(id) { me in
                guard isAllowed else { return me.say(Strings.text("plan.noAccess"), as: "failed", id) }
                if case .list(let isEvent, let from, let to) = first {
                    return me.planner.list(isEvent: isEvent, from: from, to: to) { entries in
                        me.whenIdle(id) {
                            $0.log("ENTRIES \(entries.components(separatedBy: "\n").count)")
                            $0.brain.answerPlan(entries)
                        }
                    }
                }
                me.carryOut(steps[...], [], icon, id)
            }
        }
    }

    private func carryOut(_ steps: ArraySlice<Planner.Step>, _ results: [String], _ icon: String, _ id: Int) {
        guard let step = steps.first else { return say(results.joined(separator: "\n"), as: icon, id) }
        let go = { [weak self] in
            guard let self else { return }
            let isKept: Bool
            if case .delete = step { isKept = false } else { isKept = true }
            guard let text = self.planner.perform(step) else {
                Missed.add(self.question, "Could not carry out \(step)")
                return self.say((results + [Strings.text("plan.failed")]).joined(separator: "\n"), as: "failed", id)
            }
            var key = isKept ? "plan.saved" : "plan.deleted"
            if case .done = step { key = "plan.done" }
            self.log("PLANNED \(key) \(text)")
            self.carryOut(steps.dropFirst(), results + [String(format: Strings.text(key), text)], icon, id)
        }
        guard step.isDelicate else { return go() }
        guard let text = planner.question(for: step) else { return say(Strings.text("plan.failed"), as: "failed", id) }
        log("CONFIRM \(text)")
        chat.confirm(question: question, text, yes: Strings.text("use.do")) { [weak self] in
            guard let self, self.turn == id else { return }
            if $0 { go() } else { self.say(Strings.text("use.stopped"), as: "done", id) }
        }
    }

    // MARK: Asking apps

    private func direct(_ calls: [Direct.Call]) {
        guard let first = calls.first else { return }
        let id = turn
        rounds += 1
        guard rounds <= 8 else { return whenIdle(id) { $0.say(Strings.text("use.tooLong"), as: "knot", id) } }
        draw(.icon(Direct.icon(for: first)))
        whenIdle(id) { $0.next(calls[...], [], id) }
    }

    /// One after the other. Claude hears about it when there is something to read or something went wrong.
    private func next(_ calls: ArraySlice<Direct.Call>, _ texts: [String], _ id: Int) {
        guard let call = calls.first else {
            return texts.isEmpty ? log("DIRECT finished") : brain.answerPlan(texts.joined(separator: "\n\n"))
        }
        guard let bundle = Direct.bundles[call.name.components(separatedBy: ".")[0]] else { return confirm(call, calls, texts, id) }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
            return brain.answerPlan("This app is not installed.", mayUseApps: !hasForeignText)
        }
        allow(bundle, url.deletingPathExtension().lastPathComponent, id) { $0.confirm(call, calls, texts, id) }
    }

    private func confirm(_ call: Direct.Call, _ calls: ArraySlice<Direct.Call>, _ texts: [String], _ id: Int) {
        let act = Direct.acts[call.name]
        guard act?.asks == true || hasForeignText && act?.isRead != true else { return perform(call, calls, texts, id) }
        let text = direct.question(for: call)
        log("CONFIRM \(text)")
        chat.confirm(question: question, text, yes: Strings.text("use.do")) { [weak self] in
            guard let self, self.turn == id else { return }
            self.log("ANSWER \($0)")
            guard $0 else { return self.say(Strings.text("use.stopped"), as: "done", id) }
            self.chat.show(question: self.question, answer: "...")
            self.perform(call, calls, texts, id)
        }
    }

    private func perform(_ call: Direct.Call, _ calls: ArraySlice<Direct.Call>, _ texts: [String], _ id: Int) {
        let wasAsked = Direct.acts[call.name]?.asks == true || hasForeignText
        direct.perform(call) { [weak self] result in
            guard let self, self.turn == id, self.chat.isOpen else { return }
            switch result {
            case .done:
                self.log("DIRECT done \(call.name)")
                if let scene = Direct.scene(for: call) { self.draw(scene) }
                if wasAsked { self.chat.show(question: self.question, answer: Strings.text("direct.done")) }
                self.next(calls.dropFirst(), texts, id)
            case .text(let text, let isForeign):
                self.log("DIRECT text \(call.name) \(text.count)")
                if isForeign { self.hasForeignText = true }
                self.next(calls.dropFirst(), texts + [text], id)
            case .failed(let reason):
                self.log("DIRECT failed \(call.name) \(reason)")
                let note = "\(call.name) did not work: \(reason)\nNothing after it was done. If the app can do it another way, use the app. Otherwise tell the user."
                self.brain.answerPlan((texts + [note]).joined(separator: "\n\n"), mayUseApps: !self.hasForeignText)
            }
        }
    }

    // MARK: Files

    private func files(_ order: Files.Order) {
        let id = turn
        rounds += 1
        guard rounds <= 6 else { return whenIdle(id) { $0.say(Strings.text("use.tooLong"), as: "knot", id) } }
        switch order {
        case .show(let name):
            whenIdle(id) { me in
                guard let file = me.files.url(for: name) else { return me.say(Strings.text("screen.failed"), as: "failed", id) }
                me.point(to: file)
            }
        case .list(let folder, let name, let sort):
            stage.travel(.search)
            allow("com.apple.finder", "Finder", id) { me in
                me.files.list(folder: folder, name: name, by: sort) { entries in
                    me.whenIdle(id) {
                        $0.log("ENTRIES \(entries.components(separatedBy: "\n").count)")
                        $0.brain.answerPlan(entries)
                    }
                }
            }
        }
    }

    // MARK: Using apps

    /// Works inside an app, one checked step at a time. The first time, the user has to allow the app.
    private func use(_ name: String, song: String?, plays: Bool = false, page: Desk.Request? = nil) {
        let id = turn, icon = Desk.Request.icon(ofApp: name)
        isDJ = false
        guard AXIsProcessTrusted() else {
            askForAccessibility()
            return say(Strings.text("use.noAccess"), as: "failed", id)
        }
        guard let app = Desk.installedApp(name), let bundle = Bundle(url: app)?.bundleIdentifier else {
            return explain(Strings.text("screen.failed"), id)
        }
        let title = app.deletingPathExtension().lastPathComponent
        guard !Hands.isBlocked(bundle) else { return say(String(format: Strings.text("use.blocked"), title), as: "failed", id) }
        draw(.icon(icon))
        allow(bundle, title, id) { $0.startUsing(app, bundle, title, song, plays, page, id) }
    }

    /// Goes on if the user has allowed Loop to use this app, now or earlier.
    private func allow(_ bundle: String, _ title: String, _ id: Int, _ action: @escaping (AppDelegate) -> Void) {
        let allowed = UserDefaults.standard.stringArray(forKey: "apps") ?? []
        if allowed.contains(bundle) || CommandLine.arguments.contains("--allow-apps") { return action(self) }
        whenIdle(id) { me in
            me.chat.confirm(question: me.question, String(format: Strings.text("use.allow"), title), yes: Strings.text("use.yes")) {
                guard me.turn == id else { return }
                guard $0 else { return me.say(Strings.text("use.stopped"), as: "done", id) }
                UserDefaults.standard.set(allowed + [bundle], forKey: "apps")
                action(me)
            }
        }
    }

    private func startUsing(_ app: URL, _ bundle: String, _ title: String, _ song: String?, _ plays: Bool, _ page: Desk.Request?, _ id: Int) {
        isDJ = plays && song != nil && bundle == "com.apple.Music"
        draw(isDJ ? .act(.scratch) : .icon(Desk.Request.icon(ofApp: title)))
        Desk.open(app, song: song, said: question, page: page) { [weak self] opened in
            guard let self, self.turn == id, self.chat.isOpen else { return }
            guard opened != nil, let hands = Hands(bundle: bundle, name: title) else {
                return self.explain(Strings.text("screen.failed"), id)
            }
            self.hands = hands
            self.rounds = 0
            if let window = opened?.window { self.stage.glide(to: Desk.spot(beside: window), speed: 9) }
            if self.isDJ, let title = opened?.song { return self.playSong(hands, title, id) }
            if song != nil, opened?.song == nil {
                self.log("SEARCH PAGE")
                return self.report("The song was not found directly, so this is the search page of Music for it. Take only a song whose title and "
                                   + "artist both fit what the user said. If there is none, tell the user. Never take another song instead."
                                   + (queueAsNext == nil ? "" : " Queue the song, do not play it."), id)
            }
            self.report(song == nil ? "Opened." : "Opened the page of the song, which is the selected row.", id)
        }
    }

    /// Presses Play on the song's page without asking Claude. If that fails, Claude takes over.
    private func playSong(_ hands: Hands, _ title: String, _ id: Int) {
        hands.findPlay(title) { [weak self] n in
            guard let self, self.turn == id, self.hands === hands else { return }
            self.log("PLAY \(n ?? 0) \(hands.chosenRow)")
            guard let n, let frame = hands.frame(for: .press(n)) else {
                // A song that is playing already has no Play button.
                if self.queueAsNext == nil, !title.isEmpty {
                    return self.direct.perform(Direct.Call(name: "music.now", values: [:])) { [weak self] result in
                        guard let self, self.turn == id, self.hands === hands else { return }
                        guard case .text(let now, _) = result, now.hasPrefix("Now playing (playing)"),
                              now.lowercased().contains("title \"\(title.lowercased())\"") else { return self.report("Opened.", id) }
                        self.log("ALREADY PLAYING")
                        self.whenIdle(id) { me in
                            me.endUse()
                            me.draw(.act(.spin))
                        }
                    }
                }
                return self.report(self.queueAsNext == nil ? "Opened." : "Opened. Queue the song, do not play it.", id)
            }
            if let isNext = self.queueAsNext {
                return self.stage.trace(frame, isQuick: true) { [weak self] in
                    hands.enqueue(after: n, isNext: isNext) { note in
                        guard let self, self.turn == id, self.hands === hands else { return }
                        self.log("QUEUED \(note ?? "as asked")")
                        if let note { return self.report(note, id) }
                        self.whenIdle(id) { me in
                            me.endUse()
                            me.draw(.icon("music"))
                        }
                    }
                }
            }
            self.stage.trace(frame, isQuick: true) { [weak self] in
                if CommandLine.arguments.contains("--no-play") { return }
                hands.perform(.press(n)) { _ in
                    hands.waitUntilPlaying { isPlaying in
                        guard let self, self.turn == id, self.hands === hands else { return }
                        self.log("PLAYING \(isPlaying)")
                        guard isPlaying else { return self.report("Play was pressed, but nothing plays yet.", id) }
                        self.direct.perform(Direct.Call(name: "music.now", values: [:])) { [weak self] result in
                            guard let self, self.turn == id, self.hands === hands else { return }
                            if case .text(let now, _) = result, !title.isEmpty, !now.lowercased().contains(title.lowercased()) {
                                self.log("OTHER SONG")
                                return self.report("Music now plays something else than \"\(title)\", unless it is the same title in "
                                                   + "another language. If it is the wrong song, play the right one.", id)
                            }
                            self.whenIdle(id) { me in
                                me.endUse()
                                me.draw(.act(.spin))
                            }
                        }
                    }
                }
            }
        }
    }

    /// Carries out steps that all belong to the screen Claude has just seen.
    private func take(_ steps: [Hands.Step]) {
        let id = turn
        whenIdle(id) { me in
            guard me.hands != nil else { return }
            me.rounds += 1
            guard me.rounds <= 15 else {
                me.endUse()
                Missed.add(me.question, "Took more than 15 rounds.")
                return me.say(Strings.text("use.tooLong"), as: "knot", id)
            }
            me.next(steps[...], id)
        }
    }

    private func next(_ steps: ArraySlice<Hands.Step>, _ id: Int) {
        guard let hands, let asked = steps.first else { return report("Done.", id) }
        if case .press = asked { return report("Nothing was pressed. Every press needs the name too.", id) }
        guard let step = hands.resolved(asked) else { return report("The number and name of \(asked) do not fit together. Nothing was pressed.", id) }
        let carryOut = { [weak self] in
            // Typing goes to the app in front, so the chat gives the keyboard back.
            switch step { case .type, .key: self?.chat.release(); default: break }
            hands.perform(step) { isDone in
                guard let self, self.turn == id, self.hands === hands else { return }
                if isDone { self.next(steps.dropFirst(), id) } else { self.report("The step \(step) did not work. Try another way.", id) }
            }
        }
        if let text = hands.question(before: step) {
            if let frame = hands.frame(for: step) { stage.trace(frame, isQuick: true) {} }
            log("CONFIRM \(text)")
            return chat.confirm(question: question, text, yes: Strings.text("use.do")) { [weak self] in
                guard let self, self.turn == id, self.hands === hands else { return }
                self.log("ANSWER \($0)")
                if $0 { carryOut() } else { self.report("The user said no to this step.", id) }
            }
        }
        // The line shows what is about to be pressed, and keeps circling it while Claude thinks.
        guard let frame = hands.frame(for: step), step != .wait else { return carryOut() }
        if case .type = step { return stage.travel(.pen(in: stage.local(frame)), arrival: carryOut) }
        stage.trace(frame, isQuick: true, arrival: carryOut)
    }

    private func report(_ result: String, _ id: Int) {
        guard let hands else { return }
        hands.look(withMenus: rounds == 0) { [weak self] screen in
            self?.whenIdle(id) { me in
                guard me.hands === hands else { return }
                me.log("LOOK \(screen.count) characters, \(result)")
                let send = { (song: String) in
                    me.brain.report("App: \(hands.name). Round \(me.rounds) of 15. \(result)\n\(song)\(screen)")
                }
                guard hands.bundle == "com.apple.Music" else { return send("") }
                me.direct.perform(Direct.Call(name: "music.now", values: [:])) {
                    guard me.turn == id, me.hands === hands else { return }
                    if case .text(let song, _) = $0 { send(song + "\n") } else { send("") }
                }
            }
        }
    }

    /// The work is over; the line may go home and the chat gets the keyboard back.
    private func endUse() {
        guard hands != nil else { return }
        hands = nil
        held = nil
        chat.focus()
    }

    private func stopUsing() {
        turn += 1
        brain.cancel()
        endUse()
        chat.show(question: question, answer: Strings.text("use.stopped"))
        draw(.icon("done"))
    }

    private func whenIdle(_ id: Int, _ action: @escaping (AppDelegate) -> Void) {
        // Never in the middle of an answer, whose text would replace a question to the user.
        guard brain.isBusy else {
            return DispatchQueue.main.async { [weak self] in
                if let self, self.turn == id { action(self) }
            }
        }
        after(0.05, id) { $0.whenIdle(id, action) }
    }

    /// Development only.
    private func log(_ text: String) {
        if CommandLine.arguments.contains("--trace") { FileHandle.standardError.write(Data((String(format: "[%.2f] ", CACurrentMediaTime().truncatingRemainder(dividingBy: 1000)) + text + "\n").utf8)) }
    }

    private func returnFromWindow(as icon: String) {
        isAway = false
        var scene = held ?? .icon(icon)
        held = nil
        scene.roomBelow = ChatPanel.room
        stage.show(scene, icon: iconPoint, arrival: embrace)
    }

    /// Loop's own words, which are not sent to Claude.
    private func say(_ note: String?, as icon: String, _ id: Int) {
        guard !brain.isBusy else { return after(0.1, id) { $0.say(note, as: icon, id) } }
        if CommandLine.arguments.contains("--trace") {
            FileHandle.standardError.write(Data("NOTE \(note == nil ? "none" : "shown")\n".utf8))
        }
        draw(.icon(icon))
        if let note { chat.show(question: question, answer: note) }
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
    private func begin(quietly: Bool = false) {
        turn += 1
        endChat()
        isPointing = false
        isTiming = false
        isNotice = false
        stopwatchTimer?.invalidate()
        if !stage.isVisible {
            monitor.startPolling()
            if !quietly, monitor.reason != .game { Sounds.appear.play() }
        }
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
                return self.stage.show(self.pointScene(file, isFound: false), at: self.here, icon: self.iconPoint)
            }
            self.spot = FileGuide.spot(for: target.fileFrame(in: window), in: window)
            if CommandLine.arguments.contains("--trace") {
                FileHandle.standardError.write(Data((target.describe() + "\n").utf8))
            }
            self.stage.show(self.pointScene(file), at: self.spot.center, icon: self.iconPoint)
            self.follow(target, id, last: window)
        }
    }

    private func pointScene(_ file: URL, isFound: Bool = true) -> Scene {
        // Without a place to point at, an arrow would only mislead.
        guard isFound else { return .icon("folder", title: Strings.text("found.title"), detail: file.lastPathComponent) }
        return .icon("point", title: Strings.text("found.title"), detail: file.lastPathComponent,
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

    // MARK: Timer

    private func startCountdown(_ seconds: Double, stopsMusic: Bool = false) {
        endCountdown()
        // Keeps the timer punctual while Loop is out of sight.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "A timer is running")
        countdown = (Date() + seconds, seconds, stopsMusic, activity)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.updateCountdown() }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        countdownTimer = timer
        showCountdown()
    }

    private var countdownScene: (act: Act, left: String)? {
        guard let countdown else { return nil }
        let left = max(0, countdown.end.timeIntervalSinceNow), whole = Int(left.rounded(.up))
        let text = whole >= 3600 ? String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
            : String(format: "%d:%02d", whole / 60, whole % 60)
        return (.hourglass(1 - left / countdown.total), text)
    }

    @objc private func showCountdown() {
        let place = here
        begin()
        guard let (act, left) = countdownScene else { return }
        isTiming = true
        var scene = Scene.act(act)
        scene.title = left
        stage.show(scene, at: place, icon: iconPoint)
    }

    private func updateCountdown() {
        guard let countdown, let (act, left) = countdownScene else { return }
        guard countdown.end.timeIntervalSinceNow <= 0 else {
            if isTiming { stage.update(act, title: left) }
            return
        }
        endCountdown()
        if countdown.stopsMusic {
            // Quietly, since the user may be asleep.
            direct.perform(Direct.Call(name: "music.pause", values: [:])) { _ in }
            if isTiming { finish() }
            return
        }
        Sounds.timer.play()
        if chat.isOpen {
            // Do not interrupt a conversation.
            chat.show(question: nil, answer: Strings.text("timer.done"))
            if hands == nil, !isAway { draw(.icon("bell")) }
            return
        }
        let place = here
        begin(quietly: true)
        isTiming = true
        stage.show(.icon("bell", title: Strings.text("timer.done")), at: place, icon: iconPoint)
    }

    @objc private func endCountdown() {
        countdownTimer?.invalidate()
        if let countdown { ProcessInfo.processInfo.endActivity(countdown.activity) }
        countdown = nil
    }

    @objc private func cancelCountdown() {
        endCountdown()
        if isTiming, stage.isVisible { finish() }
    }

    // MARK: News from other programs

    private func connectNotices() {
        inbox.onNotices = { [weak self] in self?.receive($0) }
        slurm.onNotice = { [weak self] in self?.receive([$0]) }
        inbox.onChange = { [weak self] in self?.slurm.resume() }
        inbox.start()
        slurm.resume()
    }

    private func watch(_ job: Slurm.Job) {
        draw(.icon("listen"))
        let id = turn, name = job.ids.isEmpty ? job.host : "\(job.host) \u{00B7} \(job.ids)"
        whenIdle(id) { me in
            me.chat.confirm(question: me.question, String(format: Strings.text("notice.watch"), name), yes: Strings.text("use.yes")) {
                guard me.turn == id else { return }
                guard $0 else { return me.say(Strings.text("use.stopped"), as: "done", id) }
                me.slurm.add(job)
                me.say(Strings.text("notice.watching"), as: "done", id)
            }
        }
    }

    private func receive(_ notices: [Notice]) {
        log("NOTICE \(notices.map(\.text))")
        recent = (recent + notices).suffix(5)
        waiting += notices
        showNotices()
    }

    /// Never during a game, an answer or anything else Loop is busy with. Until then a dot in the menu bar stands for them.
    private func showNotices() {
        noticeTimer?.invalidate()
        noticeTimer = nil
        guard let first = waiting.first(where: \.isFailure) ?? waiting.first else { return }
        let isTalking = chat.isOpen && hands == nil && !isAway && !brain.isBusy && !chat.isAsking
        guard monitor.reason != .game, !stage.isVisible || isTalking || isNotice else {
            item.button?.image = menuBarIcon(hasNews: true)
            let timer = Timer(timeInterval: 5, repeats: false) { [weak self] _ in self?.showNotices() }
            timer.tolerance = 2
            RunLoop.main.add(timer, forMode: .common)
            noticeTimer = timer
            return
        }
        let text = waiting.count == 1 ? first.text : String(format: Strings.text("notice.more"), first.text, waiting.count - 1)
        waiting = []
        item.button?.image = menuBarIcon()
        let shape = first.isFailure ? "knot" : "done"
        if first.isFailure { Sounds.failed.play() }
        if isTalking {
            turn += 1
            let id = turn
            let tell = { (me: AppDelegate) in
                me.chat.show(question: nil, answer: [text, first.detail].compactMap { $0 }.joined(separator: "\n"))
            }
            if first.isFailure || stage.isCalm {
                draw(.icon(shape))
                return tell(self)
            }
            isAway = true
            tell(self)
            return stage.travel(.firework) { [weak self] in self?.after(0, id) { $0.returnFromWindow(as: shape) } }
        }
        let place = here
        begin(quietly: true)
        isNotice = true
        let id = turn, scene = Scene.icon(shape, title: text, detail: first.detail)
        guard !first.isFailure, !stage.isCalm else {
            stage.show(scene, at: place, icon: iconPoint)
            return leaveLater(id)
        }
        stage.show(.icon("star"), at: place, icon: iconPoint) { [weak self] in
            self?.after(0, id) { me in
                me.stage.travel(.firework) { [weak me] in
                    me?.after(0, id) {
                        $0.stage.show(scene, icon: $0.iconPoint)
                        $0.leaveLater(id)
                    }
                }
            }
        }
    }

    /// Stays until the user has been at the Mac for a few seconds.
    private func leaveLater(_ id: Int) {
        after(9, id) { me in
            let anyInput = CGEventType(rawValue: ~0)!
            if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) < 9 { me.dismiss() } else { me.leaveLater(id) }
        }
    }

    @objc private func forgetJobs() { slurm.forgetAll() }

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
        if countdown != nil {
            add("menu.timer", #selector(showCountdown), to: menu)
            add("menu.endTimer", #selector(cancelCountdown), to: menu)
        }
        if stopwatch != nil { add("menu.endStopwatch", #selector(endStopwatch), to: menu) }
        if !recent.isEmpty {
            let entry = NSMenuItem(title: Strings.text("menu.notices"), action: nil, keyEquivalent: ""), list = NSMenu()
            for notice in recent.reversed() {
                list.addItem(NSMenuItem(title: [notice.text, notice.detail].compactMap { $0 }.joined(separator: "  "), action: nil, keyEquivalent: ""))
            }
            entry.submenu = list
            menu.addItem(entry)
        }
        if !slurm.jobs.isEmpty { add("menu.forgetJobs", #selector(forgetJobs), to: menu) }
        menu.addItem(.separator())

        add("menu.theme", #selector(chooseTheme), to: menu)
        add("menu.pause", #selector(togglePause), to: menu)
        menu.items.last?.state = monitor.isManuallyPaused ? .on : .off
        add("menu.sounds", #selector(toggleSounds), to: menu)
        menu.items.last?.state = Sounds.isOn ? .on : .off
        if UserDefaults.standard.stringArray(forKey: "apps")?.isEmpty == false { add("menu.apps", #selector(forgetApps), to: menu) }
        if !Missed.isEmpty {
            add("menu.missed", #selector(showMissed), to: menu)
            add("menu.clearMissed", #selector(clearMissed), to: menu)
        }
        if !AXIsProcessTrusted() { add("menu.accessibility", #selector(askForAccessibility), to: menu) }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: Strings.text("menu.quit"), action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: ""))
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    /// Loop asks again before it uses any app.
    @objc private func forgetApps() { UserDefaults.standard.removeObject(forKey: "apps") }

    @objc private func showMissed() { NSWorkspace.shared.open(Missed.file) }
    @objc private func clearMissed() { Missed.clear() }

    @objc private func toggleSounds() { Sounds.isOn.toggle() }
    @objc private func togglePause() { monitor.isManuallyPaused.toggle() }

    /// Every theme comes in from the edges of the screen. The picked one goes home.
    @objc private func chooseTheme() {
        begin()
        guard let area = item.button?.window?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        stage.show(.gallery(Theme.all, in: area.size), at: NSPoint(x: area.midX, y: area.midY), icon: iconPoint)
    }

    private func menuBarIcon(hasNews: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 2.5, y: 4.5))
            path.curve(to: NSPoint(x: 9, y: 9), controlPoint1: NSPoint(x: 4, y: 12), controlPoint2: NSPoint(x: 7, y: 17))
            path.curve(to: NSPoint(x: 15.5, y: 13), controlPoint1: NSPoint(x: 11, y: 1), controlPoint2: NSPoint(x: 13, y: 5))
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            path.stroke()
            if hasNews { NSBezierPath(ovalIn: NSRect(x: 13, y: 0.5, width: 4.5, height: 4.5)).fill() }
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
            if let name = value("--act"), let act = ([.scratch, .spin, .stop, .louder, .quieter, .wheel(), .hourglass(0.4)] as [Act]).first(where: { $0.name == name }) ?? Act.icon(name) {
                self.startChat()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.draw(.act(act)) }
            }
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
            if let bundle = value("--look") {
                let hands = Hands(bundle: bundle, name: "")
                if hands == nil { FileHandle.standardError.write(Data("not available\nEND\n".utf8)) }
                let started = Date()
                hands?.look(withMenus: true) {
                    let time = String(format: "%.2f", Date().timeIntervalSince(started))
                    FileHandle.standardError.write(Data(("\($0)\ntook \(time) \(hands!.bundle)\nEND\n").utf8))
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
                for i in 0..<180 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.15) {
                        self.stage.writeImage(to: URL(fileURLWithPath: folder)
                            .appendingPathComponent(String(format: "%03d.png", i)))
                        self.card.writeImage(to: URL(fileURLWithPath: folder)
                            .appendingPathComponent(String(format: "card%03d.png", i)))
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

// Called by a script or by Claude Code.
if CommandLineTool.run(CommandLine.arguments) { exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
