import AppKit

/// Reads and operates one app through the Accessibility permission. Claude only names a numbered
/// control from the last list; which apps, controls and keys are possible is decided here.
final class Hands {
    enum Step: Equatable {
        /// The number and the name Claude read next to it. `resolved` turns this into `press`.
        case pressNamed(Int, String)
        case press(Int), open(Int), type(Int, String, enter: Bool), key(String), scroll(Int, down: Bool), wait, menu(Int)
    }

    struct Control {
        let item: AXUIElement
        let kind: String, label: String
        /// In screen coordinates. Nil for menu items, which are pressed without opening the menu.
        let frame: NSRect?
        var isSearch = false, isMenu = false
    }

    let bundle: String, name: String
    private let process: pid_t
    private var controls: [Int: Control] = [:]
    /// The row of the song `findPlay` found, for the log.
    private(set) var chosenRow = ""
    private var searched = false
    /// What Loop itself wrote may be replaced without asking.
    private var lastTyped: Set<String> = []
    private var lastText = ""
    /// The control whose menu may be open now.
    private var lastPressed: AXUIElement?
    /// The front window's title, which in Messages and Mail tells who something goes to.
    private var title = ""
    private var place: String { title.isEmpty || title == name ? name : "\(name) (\(title.prefix(60)))" }
    private let queue = DispatchQueue(label: "hands")

    init?(bundle: String, name: String) {
        guard !Hands.isBlocked(bundle),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return nil }
        self.bundle = bundle
        self.name = name
        process = app.processIdentifier
    }

    // MARK: Limits

    /// Apps that could run commands, reveal passwords or change what Loop itself may do.
    static func isBlocked(_ bundle: String) -> Bool {
        let bundle = bundle.lowercased()
        return ["terminal", "iterm", "warp", "ghostty", "kitty", "alacritty", "wezterm", "hyper", "vscode", "vscodium",
                "cursor", "zed", "xcode", "jetbrains", "sublime", "scripteditor", "automator", "shortcuts", "keychain", "password",
                "bitwarden", "dashlane", "lastpass", "keepass", "enpass", "authy", "authenticator", "diskutility", "bootcamp",
                "migrateassistant", "securityagent", "anthropic", "loop-assistant"].contains(where: bundle.contains)
    }

    /// Here even harmless looking controls can change the Mac or its files.
    private var isDelicate: Bool { ["com.apple.systempreferences", "com.apple.finder"].contains(bundle) }

    private static let risks = Set(["send", "delete", "remove", "trash", "erase", "clear", "empty", "discard", "buy", "purchase",
        "pay", "order", "checkout", "subscribe", "unsubscribe", "donate", "post", "publish", "share", "submit", "transfer",
        "confirm", "agree", "accept", "allow", "authorize", "approve", "grant", "sign", "log", "login", "logout", "install",
        "uninstall", "update", "reset", "restore", "replace", "overwrite", "call", "facetime", "invite", "reply", "forward",
        "block", "report", "leave", "disable", "restart", "shut", "ok", "yes", "continue", "get"])

    /// What to ask the user before this step, or nil when it can simply be done.
    func question(before step: Step) -> String? {
        func ask(_ key: String, _ values: String...) -> String {
            String(format: Strings.text(key), arguments: values.map { String($0.prefix(160)) })
        }
        if bundle == "com.apple.calculator" { return nil }
        switch step {
        case .press(let n), .open(let n):
            guard let control = controls[n] else { return nil }
            if control.label.isEmpty { return ask("use.unnamed", place) }
            let moves = ["row", "tab", "link", "cell"].contains(control.kind)
            guard isDelicate && !moves || Hands.isRisky(control.label) && (control.kind != "row" && control.kind != "cell") else { return nil }
            return ask("use.press", control.label, place)
        case .type(let n, let text, let enter):
            // Typing into a field replaces what is in it. Only the address of a page is no loss.
            if let control = controls[n], control.kind == "field", !control.isSearch, !["com.apple.safari", "com.google.chrome"].contains(bundle.lowercased()),
               let old = value(control.item, kAXValueAttribute) as? String, !old.isEmpty, !lastTyped.contains(old) {
                return ask("use.replace", old, text, place)
            }
            // Return can send a message or open an address, except in a search field.
            guard enter, let control = controls[n], !control.isSearch else { return nil }
            return ask("use.enter", text, place)
        case .key("return"), .key("space"): return searched ? nil : ask("use.key", place)
        case .key, .scroll, .wait, .menu, .pressNamed: return nil
        }
    }

    static func isRisky(_ label: String) -> Bool {
        let label = label.lowercased()
        if !risks.isDisjoint(with: label.components(separatedBy: CharacterSet.letters.inverted)) { return true }
        // Words for other languages come from the local texts.
        return Strings.text("use.risks").split(separator: ",").contains { label.contains($0) }
    }

    /// Claude sometimes slips a line and gives a wrong number, so the name decides. Nil if the two do not fit.
    func resolved(_ step: Step) -> Step? {
        if case .menu(let n) = step, controls[n]?.isMenu == true { return .press(n) }
        guard case .pressNamed(let n, let name) = step else { return step }
        // Times contain narrow spaces that Claude writes as normal ones.
        func plain(_ text: String) -> String { text.lowercased().components(separatedBy: .whitespaces).joined(separator: " ") }
        let wanted = plain(name)
        if let label = (controls[n]?.label).map(plain), label == wanted || !wanted.isEmpty && label.count > 12 && label.contains(wanted) { return .press(n) }
        let same = controls.filter { plain($0.value.label) == wanted }
        return same.count == 1 ? same.first.map { .press($0.key) } : nil
    }

    func frame(for step: Step) -> NSRect? {
        switch step {
        case .press(let n), .open(let n), .type(let n, _, _), .scroll(let n, _), .menu(let n): return controls[n]?.frame
        case .key, .wait, .pressNamed: return nil
        }
    }

    static func step(from fields: [String: String]) -> Step? {
        let n = fields["n"].flatMap(Int.init)
        switch fields["do"] {
        case "press":
            guard let n else { return nil }
            return fields["name"].map { .pressNamed(n, String($0.prefix(200))) } ?? .press(n)
        case "menu": return n.map(Step.menu)
        case "open_item": return n.map(Step.open)
        case "type":
            guard let n, let text = fields["text"], (1...2000).contains(text.count) else { return nil }
            return .type(n, text, enter: fields["enter"] == "yes")
        case "key": return fields["key"].flatMap { keys[$0] == nil ? nil : .key($0) }
        case "scroll": return n.map { .scroll($0, down: fields["to"] != "up") }
        case "wait": return .wait
        default: return nil
        }
    }

    // MARK: Looking

    /// Lists what is visible in the app's front window, with a number for everything usable.
    func look(withMenus: Bool, completion: @escaping (String) -> Void) {
        queue.async { [self] in
            let app = AXUIElementCreateApplication(process)
            let window = element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute)
            let title = window.flatMap { value($0, kAXTitleAttribute) as? String } ?? ""
            var (text, found) = read(withMenus: withMenus)
            // Look again until the app has reacted and come to rest.
            for attempt in 0..<6 where !withMenus {
                usleep(130_000)
                let (next, controls) = read(withMenus: false), isStill = next == text
                (text, found) = (next, controls)
                if isStill, next != lastText || attempt >= 3 { break }
            }
            lastText = text
            DispatchQueue.main.async {
                self.title = title
                // Menu entries keep their numbers, so they are only listed once.
                self.controls = found.merging(self.controls.filter { $0.value.isMenu }) { new, _ in new }
                completion(text)
            }
        }
    }

    private static let kinds = [
        kAXButtonRole: "button", kAXMenuButtonRole: "menu button", kAXPopUpButtonRole: "choice", kAXCheckBoxRole: "checkbox",
        kAXRadioButtonRole: "option", kAXTextFieldRole: "field", kAXTextAreaRole: "text area", kAXComboBoxRole: "field",
        "AXLink": "link", kAXRowRole: "row", kAXDisclosureTriangleRole: "toggle", kAXMenuItemRole: "menu item",
        "AXSwitch": "switch", kAXSliderRole: "slider", kAXScrollAreaRole: "scroll area",
        "AXDateTimeArea": "date field",
    ]

    private struct Reading { var lines: [String] = [], controls: [Int: Control] = [:], length = 0, visited = 0, last = "" }

    private func read(withMenus: Bool) -> (String, [Int: Control]) {
        let app = AXUIElementCreateApplication(process)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var reading = Reading()
        let deadline = Date() + 4
        for menu in lastPressed.map(openMenus) ?? [] where reading.controls.count < 80 { readOpen(menu, "", &reading) }
        if let window = element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute)
            ?? (value(app, kAXWindowsAttribute) as? [AXUIElement])?.first {
            walk(window, clip: nil, isInside: false, &reading, deadline)
        }
        if reading.lines.isEmpty { reading.lines.append("(nothing readable)") }
        if withMenus, let bar = element(app, kAXMenuBarAttribute) { readMenus(bar, &reading, Date() + 2) }
        return (reading.lines.joined(separator: "\n"), reading.controls)
    }

    private func walk(_ item: AXUIElement, clip: NSRect?, isInside: Bool, _ out: inout Reading, _ deadline: Date) {
        guard out.visited < 2500, out.length < 7000, Date() < deadline else { return }
        out.visited += 1
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
                     kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute, kAXPlaceholderValueAttribute,
                     kAXSelectedAttribute, kAXHelpAttribute]
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(item, names as CFArray, [], &raw) == .success,
              let values = raw as? [AnyObject], values.count == names.count else { return }
        func text(_ i: Int) -> String {
            (values[i] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " / ") ?? ""
        }
        let role = text(0), subrole = text(1), frame = Hands.frame(values[5], values[6])
        var clip = clip
        if let frame, frame.width > 0, frame.height > 0, role != kAXMenuRole, role != kAXMenuItemRole {
            if let area = clip, !area.intersects(frame) { return }
            if clip == nil || role == kAXScrollAreaRole { clip = clip?.intersection(frame) ?? frame }
        }

        var isInside = isInside
        if subrole == kAXSecureTextFieldSubrole {
            add("password field, not available", &out)
            return
        }
        var kind = Hands.kinds[role]
        if kind == nil, role != kAXWindowRole, role != kAXStaticTextRole, canPress(item) { kind = role == kAXCellRole ? "cell" : "item" }
        if let kind {
            var label = [text(2), text(3)].first { !$0.isEmpty } ?? ""
            let content = text(4)
            if label.isEmpty { label = [text(8), text(10)].first { !$0.isEmpty } ?? "" }
            let isField = kind == "field" || kind == "text area"
            if label.isEmpty, !isField, kind != "scroll area" { label = Hands.words(in: item, limit: 12).joined(separator: ", ") }
            do {
                let isOff = values[7] as? Bool == false, number = out.controls.count + 1
                var line = "\(isOff ? "-" : "\(number)") \(kind) \"\(label.prefix(140))\""
                if isField { line += " contains \"\(content.prefix(kind == "field" ? 300 : 1500))\"" }
                else if let state = values[4] as? NSNumber, ["checkbox", "option", "switch", "slider"].contains(kind) { line += " = \(state)" }
                else if let date = values[4] as? Date { line += " = \(Hands.dates.string(from: date))" }
                else if kind == "choice", !content.isEmpty { line += " = \"\(content.prefix(80))\"" }
                if values[9] as? Bool == true { line += " selected" }
                if isOff { line += " disabled" } else {
                    out.controls[number] = Control(item: item, kind: kind, label: label,
                                                   frame: frame.map { f in clip.map(f.intersection) ?? f },
                                                   isSearch: subrole == kAXSearchFieldSubrole)
                }
                add(line, &out)
            }
            if ["button", "field", "date field", "text area", "link", "checkbox", "option", "switch"].contains(kind) { return }
            if kind == "row" || kind == "cell" || kind == "item" { isInside = !label.isEmpty }
        } else if !isInside {
            let words = [text(4), text(2), text(3)].first { !$0.isEmpty } ?? ""
            if !words.isEmpty, words != out.last { add("- \(words.prefix(400))", &out); out.last = words }
        }
        // Long lists only report the rows on screen.
        let children = (value(item, kAXVisibleRowsAttribute) as? [AXUIElement]).flatMap { $0.isEmpty ? nil : $0 }
            ?? value(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
        if let all = value(item, kAXRowsAttribute) as? [AXUIElement], all.count > children.count + 2 {
            add("- (only the \(children.count) rows on screen of \(all.count) follow)", &out)
        }
        for child in children { walk(child, clip: clip, isInside: isInside, &out, deadline) }
    }

    private func add(_ line: String, _ out: inout Reading) {
        out.lines.append(line)
        out.length += line.count
    }

    private func readMenus(_ bar: AXUIElement, _ out: inout Reading, _ deadline: Date) {
        var number = 1000
        out.lines.append("Menus, for the whole task:")
        // The Apple menu can restart the Mac or sign out, so it is left out.
        for menu in (value(bar, kAXChildrenAttribute) as? [AXUIElement] ?? []).dropFirst() {
            if ["Window", "Help"].contains(value(menu, kAXTitleAttribute) as? String) { continue }
            var stack = Hands.entries(of: menu).reversed().map { ($0, value(menu, kAXTitleAttribute) as? String ?? "", 0) }
            var count = 0
            while let (item, path, depth) = stack.popLast(), count < 40, number < 1300, Date() < deadline {
                guard let title = value(item, kAXTitleAttribute) as? String, !title.isEmpty, !["Services", "Window", "Help"].contains(title) else { continue }
                let label = "\(path) > \(title)", inner = Hands.entries(of: item)
                if !inner.isEmpty {
                    if depth == 0 { stack += inner.reversed().map { ($0, label, 1) } }
                    continue
                }
                count += 1
                number += 1
                let isOff = value(item, kAXEnabledAttribute) as? Bool == false, isOn = !((value(item, kAXMenuItemMarkCharAttribute) as? String) ?? "").isEmpty
                out.controls[number] = Control(item: item, kind: "menu", label: label, frame: nil, isMenu: true)
                out.lines.append("\(number) \(label)\(isOn ? " (on)" : "")\(isOff ? " (off for now)" : "")")
            }
        }
    }

    private static func entries(of item: AXUIElement) -> [AXUIElement] {
        guard let menu = (value(item, kAXChildrenAttribute) as? [AXUIElement])?.first else { return [] }
        return value(menu, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    /// An earlier step can turn a button into another one, and the user was only asked about the old name.
    private func isUnchanged(_ control: Control) -> Bool {
        for name in [kAXTitleAttribute, kAXDescriptionAttribute] {
            guard let text = (value(control.item, name) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " / "), !text.isEmpty else { continue }
            return control.isMenu ? (control.label == text || control.label.hasSuffix("> \(text)")) : control.label == text
        }
        return true
    }

    private static func words(in item: AXUIElement, limit: Int) -> [String] {
        var stack = [item], words: [String] = [], visited = 0
        while let next = stack.popLast(), words.count < limit, visited < 60 {
            visited += 1
            if visited > 1, value(next, kAXRoleAttribute) as? String != kAXImageRole {
                for name in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
                    if let text = value(next, name) as? String, !text.isEmpty {
                        if !words.contains(text) { words.append(text) }
                        break
                    }
                }
            }
            stack += (value(next, kAXChildrenAttribute) as? [AXUIElement] ?? []).reversed()
        }
        return words
    }

    // MARK: Acting

    private static let keys: [String: CGKeyCode] = ["return": 36, "escape": 53, "tab": 48, "space": 49, "up": 126, "down": 125,
                                                    "left": 123, "right": 124, "page_up": 116, "page_down": 121]

    /// Does the step and reports whether it worked. Questions were answered before.
    func perform(_ step: Step, completion: @escaping (Bool) -> Void) {
        let controls = controls
        if case .type(_, let text, _) = step { lastTyped.insert(text) }
        if case .type(let n, _, _) = step { searched = controls[n]?.isSearch == true }
        else if step != .wait, case .key = step {} else if step != .wait { searched = false }
        queue.async { [self] in
            let isDone: Bool
            switch step {
            case .press(let n): isDone = controls[n].map { isUnchanged($0) && press($0) } ?? false
            case .open(let n): isDone = controls[n].map { isUnchanged($0) && click($0, times: 2) } ?? false
            case .type(let n, let text, let enter): isDone = controls[n].map { type(text, into: $0, enter: enter) } ?? false
            case .key(let name): isDone = tap(Hands.keys[name] ?? 53)
            case .scroll(let n, let down): isDone = controls[n].map { scroll($0, down: down) } ?? false
            case .menu(let n): isDone = controls[n].map(showMenu) ?? false
            case .pressNamed: isDone = false
            case .wait: isDone = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (step == .wait ? 1.2 : 0.03)) { completion(isDone) }
        }
    }

    // MARK: Music, without asking Claude for every step

    /// Puts a song into the waiting list through the menu of its More button. `play` is the song's Play button.
    /// Reports what Claude should know, or nil if all went as asked.
    func enqueue(after play: Int, isNext: Bool, completion: @escaping (String?) -> Void) {
        let controls = controls, more = Hands.words("music.more")
        queue.async { [self] in
            var isDone = false, isMoved = false
            let button = (play...play + 3).lazy.compactMap { controls[$0] }.first { more.contains($0.label.lowercased()) }
            if let button, isUnchanged(button) {
                // The answer to this call only comes once the menu is closed again, so it is not waited for.
                AXUIElementSetMessagingTimeout(button.item, 0.3)
                AXUIElementPerformAction(button.item, kAXPressAction as CFString)
                let next = Hands.words("music.playNext"), last = Hands.words("music.playLast"), deadline = Date() + 2
                repeat {
                    let menus = openMenus(near: button.item), items = menus.flatMap { value($0, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
                    func find(_ titles: [String]) -> AXUIElement? {
                        items.first { titles.contains((value($0, kAXTitleAttribute) as? String ?? "").lowercased()) }
                    }
                    let atEnd = isNext ? nil : find(last)
                    isMoved = !isNext && atEnd == nil
                    if let item = atEnd ?? find(next) { isDone = AXUIElementPerformAction(item, kAXPressAction as CFString) == .success }
                    else if !menus.isEmpty { menus.forEach { AXUIElementPerformAction($0, kAXCancelAction as CFString) }; break }
                    else { usleep(80_000) }
                } while !isDone && Date() < deadline
            }
            let note = !isDone ? "The song could not be queued. Do not play it and tell the user."
                : isMoved ? "Music offers no place at the end here, so the song was queued as the next one. Tell the user." : nil
            DispatchQueue.main.async { completion(note) }
        }
    }

    private func readOpen(_ menu: AXUIElement, _ path: String, _ out: inout Reading) {
        if out.lines.isEmpty { out.lines.append("Open menu:") }
        for item in value(menu, kAXChildrenAttribute) as? [AXUIElement] ?? [] where out.controls.count < 120 {
            guard let title = value(item, kAXTitleAttribute) as? String, !title.isEmpty else { continue }
            let label = path.isEmpty ? title : "\(path) > \(title)", inner = value(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
            if !inner.isEmpty, path.isEmpty { inner.forEach { readOpen($0, label, &out) }; continue }
            let number = out.controls.count + 1, isOff = value(item, kAXEnabledAttribute) as? Bool == false
            add("\(isOff ? "-" : "\(number)") menu item \"\(label)\"\(isOff ? " disabled" : "")", &out)
            if !isOff { out.controls[number] = Control(item: item, kind: "menu", label: label, frame: nil, isMenu: true) }
        }
    }

    /// Menus that are open right now, apart from the menu bar.
    private func openMenus(near item: AXUIElement) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(process)
        var places = [app, item]
        if let window = element(app, kAXFocusedWindowAttribute) { places.append(window) }
        var parent = element(item, kAXParentAttribute)
        while let next = parent, places.count < 12 { places.append(next); parent = element(next, kAXParentAttribute) }
        let found = places.flatMap { value($0, kAXChildrenAttribute) as? [AXUIElement] ?? [] }.filter { value($0, kAXRoleAttribute) as? String == kAXMenuRole }
            + (element(item, kAXShownMenuUIElementAttribute).map { [$0] } ?? [])
        return found.enumerated().filter { i, menu in !found[..<i].contains { CFEqual($0, menu) } }.map(\.element)
    }

    private static func words(_ key: String) -> [String] { Strings.text(key).lowercased().components(separatedBy: ",") }

    private func menuItem(_ titles: [String]) -> AXUIElement? {
        guard let bar = element(AXUIElementCreateApplication(process), kAXMenuBarAttribute) else { return nil }
        for menu in (value(bar, kAXChildrenAttribute) as? [AXUIElement] ?? []).dropFirst(2) {
            for item in Hands.entries(of: menu) {
                if let title = value(item, kAXTitleAttribute) as? String, titles.contains(title.lowercased()) { return item }
            }
        }
        return nil
    }

    /// Waits for the page of a song and finds the Play button of the song itself.
    /// Until the page has loaded, the row of the page before may still be selected, so the title has to fit.
    /// Music may show a title in another language than the search. Such a row is only taken after a while.
    func findPlay(_ title: String, completion: @escaping (Int?) -> Void) {
        func plain(_ text: String) -> String { String(text.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)) }
        let title = plain(title)
        queue.async { [self] in
            var hasSelected = false
            let start = Date(), deadline = start + 7, play = Hands.words("music.play")
            while Date() < deadline {
                let (text, found) = read(withMenus: false)
                // The song the page was opened for is the selected row, and its buttons follow it.
                let lines = text.components(separatedBy: "\n")
                if let row = lines.firstIndex(where: { $0.contains(" row \"") && $0.hasSuffix(" selected") && play.contains(where: $0.lowercased().contains) }),
                   !title.isEmpty && plain(lines[row]).contains(title) || Date() > start + 1.5 {
                    for line in lines[(row + 1)...].prefix(4) {
                        guard let n = Int(line.prefix { $0.isNumber }), let control = found[n], play.contains(control.label.lowercased()) else { continue }
                        let chosen = lines[row]
                        return DispatchQueue.main.async {
                            self.controls = found
                            self.chosenRow = chosen
                            completion(n)
                        }
                    }
                }
                // Some pages open without a selection. Selecting the row brings up its buttons.
                if !hasSelected, !title.isEmpty, Date() > start + 0.5, let row = lines.first(where: { line in
                    line.contains(" row \"") && line.components(separatedBy: CharacterSet(charactersIn: ",\"")).contains { plain($0) == title }
                }), let control = Int(row.prefix { $0.isNumber }).flatMap({ found[$0] }) {
                    hasSelected = AXUIElementSetAttributeValue(control.item, kAXSelectedAttribute as CFString, kCFBooleanTrue) == .success
                }
                usleep(120_000)
            }
            DispatchQueue.main.async { completion(nil) }
        }
    }

    /// Music offers Pause only while something plays.
    func waitUntilPlaying(completion: @escaping (Bool) -> Void) {
        queue.async { [self] in
            let deadline = Date() + 4, pause = Hands.words("music.pause")
            var isPlaying = false
            while !isPlaying, Date() < deadline {
                usleep(120_000)
                isPlaying = menuItem(pause) != nil
            }
            DispatchQueue.main.async { completion(isPlaying) }
        }
    }

    private func showMenu(_ control: Control) -> Bool {
        lastPressed = control.item
        AXUIElementSetMessagingTimeout(control.item, 0.5)
        let result = AXUIElementPerformAction(control.item, kAXShowMenuAction as CFString)
        return result == .success || result == .cannotComplete
    }

    private func press(_ control: Control) -> Bool {
        lastPressed = control.item
        if control.kind == "slider" || control.kind == "scroll area" { return false }
        if canPress(control.item) {
            // A button that opens a menu answers only after the menu closes. It was pressed all the same,
            // and a second click would hit whatever the menu shows at that place.
            let result = AXUIElementPerformAction(control.item, kAXPressAction as CFString)
            if result == .success || result == .cannotComplete { return true }
        }
        if control.isMenu { return false }
        if control.kind == "row", AXUIElementSetAttributeValue(control.item, kAXSelectedAttribute as CFString, kCFBooleanTrue) == .success { return true }
        return click(control, times: 1)
    }

    /// A real click, only if the app really is what is under the pointer there.
    private func click(_ control: Control, times: Int) -> Bool {
        guard let frame = control.frame, frame.width > 1, frame.height > 1 else { return false }
        let top = NSScreen.screens.first?.frame.maxY ?? 0, point = CGPoint(x: frame.midX, y: top - frame.midY)
        var hit: AXUIElement?, owner: pid_t = 0
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(process), Float(point.x), Float(point.y), &hit) == .success,
              let hit, AXUIElementGetPid(hit, &owner) == .success, owner == process else { return false }
        let before = CGEvent(source: nil)?.location
        for count in 1...times {
            for kind in [CGEventType.leftMouseDown, .leftMouseUp] {
                let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
                event?.post(tap: .cghidEventTap)
                usleep(25_000)
            }
        }
        if let before { CGWarpMouseCursorPosition(before) }
        return true
    }

    private static let dates: DateFormatter = {
        let form = DateFormatter()
        form.locale = Locale(identifier: "en_US_POSIX")
        form.dateFormat = "yyyy-MM-dd HH:mm"
        return form
    }()

    /// Sets a date, a time or both, and reports whether the app took it.
    private func set(_ text: String, in control: Control) -> Bool {
        let old = value(control.item, kAXValueAttribute) as? Date ?? Date(), parts = text.components(separatedBy: " ")
        let now = Hands.dates.string(from: old).components(separatedBy: " ")
        let day = parts.first { $0.contains("-") } ?? now[0], time = parts.first { $0.contains(":") } ?? now[1]
        guard let date = Hands.dates.date(from: "\(day) \(time)") else { return false }
        AXUIElementSetAttributeValue(control.item, kAXValueAttribute as CFString, date as CFDate)
        usleep(100_000)
        guard let new = value(control.item, kAXValueAttribute) as? Date else { return false }
        // The date behind a time alone does not matter.
        let shown = Hands.dates.string(from: new)
        return parts.allSatisfy(shown.contains)
    }

    private func type(_ text: String, into control: Control, enter: Bool) -> Bool {
        if control.kind == "date field" { return set(text, in: control) }
        if control.kind == "slider", let number = Double(text) {
            return AXUIElementSetAttributeValue(control.item, kAXValueAttribute as CFString, number as CFNumber) == .success
        }
        guard control.kind == "field" || control.kind == "text area" else { return false }
        activate()
        AXUIElementSetAttributeValue(control.item, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        usleep(150_000)
        let old = value(control.item, kAXValueAttribute) as? String ?? ""
        var isTyped = false
        if control.kind == "text area", !old.isEmpty {
            // Never replaces what is already written.
            var end = CFRange(location: (old as NSString).length, length: 0)
            if let range = AXValueCreate(.cfRange, &end) {
                AXUIElementSetAttributeValue(control.item, kAXSelectedTextRangeAttribute as CFString, range)
            }
        } else {
            AXUIElementSetAttributeValue(control.item, kAXValueAttribute as CFString, "" as CFString)
        }
        AXUIElementSetAttributeValue(control.item, kAXSelectedTextAttribute as CFString, text as CFString)
        usleep(80_000)
        isTyped = (value(control.item, kAXValueAttribute) as? String)?.contains(text) == true
        if !isTyped {
            // Some apps only notice real typing. It must arrive in this field and nowhere else.
            guard isFocused(control.item) else { return false }
            write(text)
            usleep(200_000)
        }
        return enter ? isFocused(control.item) && tap(36) : true
    }

    private func isFocused(_ item: AXUIElement) -> Bool {
        let app = AXUIElementCreateApplication(process)
        guard let focus = element(app, kAXFocusedUIElementAttribute) else { return false }
        return CFEqual(focus, item) || value(focus, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole
            && value(item, kAXFocusedAttribute) as? Bool == true
    }

    private func write(_ text: String) {
        let units = Array(text.utf16)
        for start in stride(from: 0, to: units.count, by: 16) {
            let part = Array(units[start..<min(start + 16, units.count)])
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: isDown)
                event?.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part)
                event?.postToPid(process)
            }
            usleep(15_000)
        }
    }

    private func tap(_ key: CGKeyCode) -> Bool {
        activate()
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: isDown) else { return false }
            event.flags = []
            event.postToPid(process)
            usleep(20_000)
        }
        return true
    }

    private func scroll(_ control: Control, down: Bool) -> Bool {
        guard let bar = element(control.item, kAXVerticalScrollBarAttribute),
              let now = value(bar, kAXValueAttribute) as? NSNumber else { return false }
        let next = min(max(now.doubleValue + (down ? 0.15 : -0.15), 0), 1)
        return AXUIElementSetAttributeValue(bar, kAXValueAttribute as CFString, next as CFNumber) == .success
    }

    private func activate() {
        guard let app = NSRunningApplication(processIdentifier: process), !app.isActive else { return }
        app.activate()
        usleep(200_000)
    }

    // MARK: Helpers

    private func canPress(_ item: AXUIElement) -> Bool {
        var names: CFArray?
        return AXUIElementCopyActionNames(item, &names) == .success && (names as? [String])?.contains(kAXPressAction) == true
    }

    private static func frame(_ position: AnyObject, _ size: AnyObject) -> NSRect? {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return NSRect(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y - s.height, width: s.width, height: s.height)
    }

    fileprivate static func value(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success ? value : nil
    }
    private func value(_ item: AXUIElement, _ name: String) -> CFTypeRef? { Hands.value(item, name) }
    private func element(_ item: AXUIElement, _ name: String) -> AXUIElement? {
        guard let found = value(item, name), CFGetTypeID(found) == AXUIElementGetTypeID() else { return nil }
        return (found as! AXUIElement)
    }
}
