import AppKit

/// Asks apps directly to do something, without their windows. Claude picks from this fixed list and fills in
/// the values. The values reach the scripts as arguments and are never part of the code.
final class Direct {
    struct Call: Equatable { let name: String, values: [String: String] }

    enum Result: Equatable {
        /// Something changed. There is nothing more to say.
        case done
        /// For Claude to answer from. Pages and mail were written by others.
        case text(String, isForeign: Bool)
        case failed(String)
    }

    struct Act {
        /// Values that have to be there, and those that may be missing.
        var needs: [String] = [], takes: [String] = []
        var isRead = false, isForeign = false, asks = false
        var help = ""
        /// AppleScript that gets the values in the order of `needs` and `takes`. Nil for what Loop does itself.
        var script: String?
    }

    // MARK: The list

    static let bundles = ["music": "com.apple.Music", "notes": "com.apple.Notes", "safari": "com.apple.Safari",
                          "chrome": "com.google.Chrome", "mail": "com.apple.mail", "messages": "com.apple.MobileSMS",
                          "contacts": "com.apple.AddressBook", "photos": "com.apple.Photos", "textedit": "com.apple.TextEdit"]

    static let acts: [String: Act] = [
        "music.play": music("play"), "music.pause": music("pause"), "music.next": music("next track"),
        "music.previous": music("previous track"),
        "music.now": Act(isRead: true, help: "title, artist and album of the current song", script: tell("Music", """
            if player state is stopped then return "Nothing is playing."
            set t to current track
            return "Now playing (" & (player state as text) & "): title \\"" & (name of t) & "\\", artist \\"" & (artist of t) & "\\", album \\"" & (album of t) & "\\""
            """)),
        "music.volume": Act(needs: ["level"], help: "of the music alone, 0 to 100, or a change such as +15 or -15", script: tell("Music", """
            set wanted to item 1 of argv
            if wanted starts with "+" or wanted starts with "-" then
                set sound volume to my loopLeast(100, sound volume + (wanted as integer))
            else
                set sound volume to (wanted as integer)
            end if
            """)),
        "music.shuffle": Act(needs: ["on"], help: "yes or no", script: tell("Music", "set shuffle enabled to (item 1 of argv is \"yes\")")),
        "music.repeat": Act(needs: ["mode"], help: "off, one or all", script: tell("Music", """
            if item 1 of argv is "one" then
                set song repeat to one
            else if item 1 of argv is "all" then
                set song repeat to all
            else
                set song repeat to off
            end if
            """)),
        "music.favorite": Act(needs: ["on"], help: "yes or no, for the current song", script: tell("Music", "set favorited of current track to (item 1 of argv is \"yes\")")),
        "music.seek": Act(needs: ["seconds"], help: "jumps to that second of the song", script: tell("Music", "set player position to (item 1 of argv as real)")),
        "music.playlists": Act(isRead: true, script: tell("Music", "return my loopListed(name of user playlists)")),
        "music.play_playlist": Act(needs: ["name"], script: tell("Music", "play (first user playlist whose name is (item 1 of argv))")),
        "music.make_playlist": Act(needs: ["name"], script: tell("Music", "make new user playlist with properties {name:item 1 of argv}")),
        "music.add_to_playlist": Act(needs: ["name"], help: "adds the current song; makes the playlist if it does not exist", script: tell("Music", """
            set wanted to item 1 of argv
            set titleNow to name of current track
            set artistNow to artist of current track
            set albumNow to album of current track
            if not (exists user playlist wanted) then make new user playlist with properties {name:wanted}
            if (count of (tracks of user playlist wanted whose name is titleNow and artist is artistNow)) > 0 then return
            set own to (tracks of library playlist 1 whose name is titleNow and artist is artistNow and album is albumNow)
            if own is {} then
                duplicate current track to source "Library"
                repeat 20 times
                    set own to (tracks of library playlist 1 whose name is titleNow and artist is artistNow and album is albumNow)
                    if own is not {} then exit repeat
                    delay 0.25
                end repeat
            end if
            if own is {} then error "The song could not be added to the library, which a playlist needs."
            duplicate (item 1 of own) to user playlist wanted
            """)),
        "music.library": Act(needs: ["query"], isRead: true, help: "finds songs the user has in the library", script: tell("Music", """
            set out to {}
            repeat with t in (search library playlist 1 for (item 1 of argv))
                set end of out to (name of t) & ", " & (artist of t) & ", " & (album of t)
                if (count of out) is 25 then exit repeat
            end repeat
            return my loopListed(out)
            """)),
        "music.lyrics": Act(isRead: true, script: tell("Music", "return lyrics of current track")),

        "notes.search": Act(needs: ["query"], isRead: true, help: "newest first, with ids; an empty query lists the latest", script: tell("Notes", """
            set wanted to item 1 of argv
            set out to {}
            set bins to {}
            repeat with f in folders
                if name of f is in {"Recently Deleted", "\u{CD5C}\u{ADFC} \u{C0AD}\u{C81C}\u{B41C} \u{D56D}\u{BAA9}"} then set end of bins to id of f
            end repeat
            if wanted is "" then
                set found to notes 1 thru (my loopLeast(15, count of notes))
            else
                set found to (notes whose name contains wanted or plaintext contains wanted)
            end if
            repeat with n in found
                -- Notes only answers when this is asked in two steps.
                set m to contents of n
                set place to container of m
                if id of place is not in bins then
                    set preview to ""
                    if not (password protected of n) then set preview to my loopShort(plaintext of n, 120)
                    set end of out to (id of n) & tab & (name of n) & tab & "(" & (modification date of n as string) & "): " & my loopFlat(preview)
                end if
                if (count of out) is 15 then exit repeat
            end repeat
            return my loopListed(out)
            """)),
        "notes.read": Act(needs: ["id"], isRead: true, script: tell("Notes", "return my loopShort(plaintext of note id (item 1 of argv), 6000)")),
        "notes.create": Act(needs: ["title"], takes: ["html"], help: "with title and text", script: tell("Notes", "make new note with properties {body:(item 2 of argv)}")),
        "notes.append": Act(needs: ["id"], takes: ["html"], help: "with id and text", script: tell("Notes", """
            set n to note id (item 1 of argv)
            set old to body of n
            -- Writing the text back would lose pictures, tables and what is checked off in a list.
            if (count of attachments of n) > 0 or old contains "<ul" or old contains "<ol" or old contains "<img" or old contains "<table" or old contains "<object" then
                error "This note has pictures, tables or lists, which this way would damage. Type at the end of the note in the app."
            end if
            set body of n to old & (item 2 of argv)
            """)),
        "notes.show": Act(needs: ["id"], script: tell("Notes", "show note id (item 1 of argv)\nactivate")),
        "notes.delete": Act(needs: ["id"], asks: true, script: tell("Notes", "delete note id (item 1 of argv)")),

        "safari.page": Act(isRead: true, isForeign: true, help: "title, address and text of the open page", script: tell("Safari", """
            set d to front document
            return (name of d) & linefeed & (URL of d) & linefeed & my loopShort(text of d as text, 9000)
            """)),
        "safari.tabs": Act(isRead: true, isForeign: true, script: tell("Safari", tabs)),
        "safari.show_tab": Act(needs: ["number"], script: tell("Safari", "set current tab of front window to tab (item 1 of argv as integer) of front window\nactivate")),
        "safari.close_tab": Act(needs: ["number"], asks: true, script: tell("Safari", "close tab (item 1 of argv as integer) of front window")),
        "safari.close_other_tabs": Act(asks: true, script: tell("Safari", "close (tabs of front window whose index is not (index of current tab of front window))")),
        "safari.reading_list": Act(help: "saves the open page for later", script: tell("Safari", "add reading list item (URL of front document) with title (name of front document)")),
        "chrome.tabs": Act(isRead: true, isForeign: true, script: tell("Google Chrome", tabs.replacingOccurrences(of: "name of t", with: "title of t"))),
        "chrome.close_tab": Act(needs: ["number"], asks: true, script: tell("Google Chrome", "close tab (item 1 of argv as integer) of front window")),

        "mail.unread": Act(isRead: true, isForeign: true, help: "with ids", script: tell("Mail", """
            set out to {}
            repeat with m in (messages of inbox whose read status is false)
                set end of out to (id of m as text) & tab & (subject of m) & tab & "from " & (sender of m) & " (" & (date received of m as string) & ")"
                if (count of out) is 20 then exit repeat
            end repeat
            return my loopListed(out)
            """)),
        "mail.latest": Act(isRead: true, isForeign: true, help: "the newest ones, with ids", script: tell("Mail", """
            set out to {}
            repeat with m in messages 1 thru (my loopLeast(15, count of messages of inbox)) of inbox
                set end of out to (id of m as text) & tab & (subject of m) & tab & "from " & (sender of m) & " (" & (date received of m as string) & ")"
            end repeat
            return my loopListed(out)
            """)),
        "mail.read": Act(needs: ["id"], isRead: true, isForeign: true, script: tell("Mail", "return my loopShort(content of (first message of inbox whose id is (item 1 of argv as integer)), 6000)")),
        "mail.draft": Act(needs: ["subject", "text"], takes: ["to"], help: "opens a new message without sending it", script: tell("Mail", """
            set m to make new outgoing message with properties {subject:(item 1 of argv), content:(item 2 of argv), visible:true}
            if item 3 of argv is not "" then tell m to make new to recipient with properties {address:(item 3 of argv)}
            activate
            """)),
        "mail.send": Act(needs: ["to", "subject", "text"], asks: true, help: "to is an address", script: tell("Mail", """
            set m to make new outgoing message with properties {subject:(item 2 of argv), content:(item 3 of argv), visible:false}
            tell m to make new to recipient with properties {address:(item 1 of argv)}
            send m
            """)),

        "messages.send": Act(needs: ["to", "text"], asks: true, help: "to is a phone number or address from contacts.find", script: tell("Messages", """
            set found to missing value
            repeat with loopWay in {iMessage, SMS}
                try
                    set found to participant (item 1 of argv) of (first account whose service type is (contents of loopWay) and enabled is true)
                    exit repeat
                end try
            end repeat
            if found is missing value then error "Messages cannot reach this number."
            send (item 2 of argv) to found
            """)),
        "contacts.find": Act(needs: ["name"], isRead: true, help: "phone numbers and addresses of people", script: tell("Contacts", """
            set out to {}
            repeat with p in (people whose name contains (item 1 of argv))
                set end of out to (name of p) & ": " & my loopJoined(value of phones of p) & " " & my loopJoined(value of emails of p)
                if (count of out) is 15 then exit repeat
            end repeat
            return my loopListed(out)
            """)),
        "photos.search": Act(needs: ["query"], isRead: true, help: "shows the first match in Photos", script: tell("Photos", """
            set found to search for (item 1 of argv)
            if found is {} then return "No photos found."
            spotlight (item 1 of found)
            activate
            return ((count of found) as text) & " photos found. The first one is open."
            """)),
        "textedit.create": Act(needs: ["text"], script: tell("TextEdit", "make new document with properties {text:item 1 of argv}\nactivate")),

        "system.dark_mode": Act(needs: ["on"], help: "yes or no", script: tell("System Events", "tell appearance preferences to set dark mode to (item 1 of argv is \"yes\")")),
        "system.wifi": Act(needs: ["on"], help: "yes or no"),
        "system.info": Act(isRead: true, help: "battery, free storage, Wi-Fi, dark mode"),
        "system.quit": Act(needs: ["name"], help: "an app by its English name"),
        "system.window": Act(needs: ["name", "to"], help: "name is the app; to is full_screen, normal, minimize or close"),
        "system.new_folder": Act(needs: ["name", "folder"], help: "folder is one of the folders above"),
        "system.screen_off": Act(help: "turns the display off, which also locks the Mac if a password is set to be needed at once"),
    ]

    private static let tabs = """
        set out to {}
        set i to 0
        repeat with t in tabs of front window
            set i to i + 1
            set end of out to (i as text) & ". " & (name of t) & " " & (URL of t)
        end repeat
        return my loopListed(out)
        """

    private static func music(_ what: String) -> Act { Act(script: tell("Music", what)) }

    private static func tell(_ app: String, _ body: String) -> String {
        """
        on loopListed(all)
            set AppleScript's text item delimiters to linefeed
            return all as text
        end loopListed
        on loopJoined(all)
            set AppleScript's text item delimiters to ", "
            return all as text
        end loopJoined
        on loopShort(t, n)
            if t is missing value then return ""
            if length of t > n then return (text 1 thru n of t) & "..."
            return t
        end loopShort
        on loopFlat(t)
            set AppleScript's text item delimiters to {return, linefeed, tab, character id 8232}
            set parts to text items of t
            set AppleScript's text item delimiters to " "
            return parts as text
        end loopFlat
        on loopLeast(a, b)
            if a < b then return a
            return b
        end loopLeast
        on run argv
            with timeout of 45 seconds
                tell application "\(app)"
                    \(body)
                end tell
            end timeout
        end run
        """
    }

    /// What Claude is told about the list.
    static let help: String = acts.keys.sorted().map { name in
        let act = acts[name]!, parts = name.components(separatedBy: ".")
        let values = (act.needs + act.takes).map { $0 == "html" ? "text" : $0 }.map { ",\"\($0)\":\"...\"" }.joined()
        return "{\"app\":\"\(parts[0])\",\"act\":\"\(parts[1])\"\(values)}" + (act.help.isEmpty ? "" : " \(act.help)")
    }.joined(separator: "\n")

    static func call(from fields: [String: String]) -> Call? {
        guard let app = fields["app"], let name = fields["act"], let act = acts["\(app).\(name)"] else { return nil }
        var values = fields
        values["app"] = nil
        values["act"] = nil
        guard values.values.allSatisfy({ $0.count <= 8000 && !$0.contains("\0") }) else { return nil }
        // Only a search may be empty: it lists the latest.
        guard act.needs.allSatisfy({ values[$0]?.isEmpty == false || $0 == "query" && values[$0] != nil && app == "notes" }) else { return nil }
        return Call(name: "\(app).\(name)", values: values)
    }

    // MARK: Doing it

    /// Long ids of notes and mail, by the short names Claude uses.
    private var ids: [String: (id: String, title: String)] = [:]
    private var openTabs: [String] = []
    private let queue = DispatchQueue(label: "direct", qos: .userInitiated)

    /// What the user reads before something is sent, closed or deleted.
    func question(for call: Call) -> String {
        let id = call.values["id"].flatMap { ids[$0] }
        switch call.name {
        case "messages.send", "mail.send":
            return String(format: Strings.text("direct.send"), call.values["to"] ?? "", call.values["text"] ?? "")
        case "notes.delete": return String(format: Strings.text("plan.delete"), id?.title ?? "?")
        case "safari.close_tab", "chrome.close_tab":
            let number = call.values["number"] ?? "?"
            return String(format: Strings.text("direct.closeTab"), openTabs.first { $0.hasPrefix("\(number). ") } ?? number)
        case "safari.close_other_tabs": return Strings.text("direct.closeOthers")
        case "notes.create", "notes.append":
            return String(format: Strings.text("direct.note"), call.values["title"] ?? id?.title ?? "", call.values["text"] ?? "")
        default:
            let values = ["name", "to", "folder", "number", "on", "mode", "level", "subject", "text"].compactMap { call.values[$0] }
            return String(format: Strings.text("direct.do"), call.name.replacingOccurrences(of: "_", with: " "), values.joined(separator: ", "))
        }
    }

    func perform(_ call: Call, completion: @escaping (Result) -> Void) {
        guard let act = Direct.acts[call.name] else { return completion(.failed("Unknown")) }
        let finish = { (result: Result) in DispatchQueue.main.async { completion(result) } }
        guard let script = act.script else { return system(call, finish) }
        var values = call.values
        if let short = values["id"] {
            guard let known = ids[short] else { return finish(.failed("There is no entry \(short). Search first.")) }
            values["id"] = known.id
        }
        values["html"] = Direct.html(title: call.name == "notes.create" ? values["title"] : nil, values["text"] ?? "")
        let list = (act.needs + act.takes).map { values[$0] ?? "" }
        queue.async { [self] in
            let (text, error) = Direct.run("/usr/bin/osascript", ["-e", script, "--"] + list)
            if let error {
                let isRefused = error.contains("-1743")
                return finish(.failed(isRefused ? "macOS does not let Loop control this app. The user can allow it in System Settings, Privacy & Security, Automation."
                                                : String(error.prefix(300))))
            }
            guard act.isRead else { return finish(.done) }
            if call.name.hasSuffix(".tabs") { DispatchQueue.main.async { self.openTabs = text.components(separatedBy: "\n") } }
            DispatchQueue.main.async { completion(.text(text.isEmpty ? "Nothing found." : self.shorten(text), isForeign: act.isForeign)) }
        }
    }

    /// Replaces the ids in front of a tab, which are long, with short ones.
    private func shorten(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            let parts = line.components(separatedBy: "\t")
            guard parts.count > 2 else { return line }
            let short = "i\(ids.count + 1)"
            ids[short] = (parts[0], String(parts[1].prefix(80)))
            return "\(short) \(parts[1]) \(parts[2...].joined(separator: " "))"
        }.joined(separator: "\n")
    }

    private static func html(title: String?, _ text: String) -> String {
        func safe(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        let lines = text.isEmpty ? [] : text.components(separatedBy: "\n").map { "<div>\($0.isEmpty ? "<br>" : safe($0))</div>" }
        return (title.map { "<div><h1>\(safe($0))</h1></div>" } ?? "") + lines.joined()
    }

    private static func run(_ path: String, _ arguments: [String]) -> (String, error: String?) {
        let process = Process(), out = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = out
        process.standardError = errors
        guard (try? process.run()) != nil else { return ("", "could not start") }
        // The user may take a while to answer the question of macOS.
        DispatchQueue.global().asyncAfter(deadline: .now() + 70) { if process.isRunning { process.terminate() } }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let problem = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (text, process.terminationStatus == 0 ? nil : problem.isEmpty ? "It took too long." : problem)
    }

    // MARK: The Mac itself

    private func system(_ call: Call, _ finish: @escaping (Result) -> Void) {
        let name = call.values["name"] ?? ""
        switch call.name {
        case "system.quit":
            guard let app = Direct.running(name) else { return finish(.failed("\(name) is not running.")) }
            finish(app.terminate() ? .done : .failed("It did not quit."))
        case "system.window":
            guard let app = Direct.running(name) else { return finish(.failed("\(name) is not running.")) }
            queue.async { finish(Direct.change(app, to: call.values["to"] ?? "") ? .done : .failed("The window did not change.")) }
        case "system.new_folder":
            guard let folder = Desk.folders[call.values["folder"] ?? ""], !name.contains("/"), !name.hasPrefix("."),
                  let place = FileManager.default.urls(for: folder, in: .userDomainMask).first else { return finish(.failed("Not a known folder or name.")) }
            do {
                try FileManager.default.createDirectory(at: place.appendingPathComponent(name), withIntermediateDirectories: false)
                finish(.done)
            } catch { finish(.failed(error.localizedDescription)) }
        case "system.wifi":
            queue.async {
                guard let port = Direct.wifiPort else { return finish(.failed("There is no Wi-Fi.")) }
                let (text, error) = Direct.run("/usr/sbin/networksetup", ["-setairportpower", port, call.values["on"] == "yes" ? "on" : "off"])
                finish(error == nil && text.isEmpty ? .done : .failed(error ?? text))
            }
        case "system.screen_off":
            queue.asyncAfter(deadline: .now() + 2) { finish(Direct.run("/usr/bin/pmset", ["displaysleepnow"]).error.map(Result.failed) ?? .done) }
        case "system.info":
            queue.async {
                let battery = Direct.run("/usr/bin/pmset", ["-g", "batt"]).0.components(separatedBy: "\t").last ?? "no battery"
                let home = FileManager.default.homeDirectoryForCurrentUser
                let space = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
                func size(_ bytes: Int64?) -> String { bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "?" }
                let wifi = Direct.wifiPort.map { Direct.run("/usr/sbin/networksetup", ["-getairportpower", $0]).0 } ?? "none"
                let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
                finish(.text("Battery: \(battery)\nStorage: \(size(space?.volumeAvailableCapacityForImportantUsage)) free of \(size(space?.volumeTotalCapacity.map(Int64.init)))\n"
                             + "\(wifi)\nDark mode: \(isDark ? "on" : "off")", isForeign: false))
            }
        default: finish(.failed("Unknown"))
        }
    }

    private static func running(_ name: String) -> NSRunningApplication? {
        guard let bundle = Desk.installedApp(name).flatMap(Bundle.init(url:))?.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
    }

    private static let wifiPort: String? = {
        let lines = run("/usr/sbin/networksetup", ["-listallhardwareports"]).0.components(separatedBy: "\n")
        return lines.firstIndex(of: "Hardware Port: Wi-Fi").flatMap { $0 + 1 < lines.count ? lines[$0 + 1].components(separatedBy: ": ").last : nil }
    }()

    private static func change(_ app: NSRunningApplication, to state: String) -> Bool {
        let item = AXUIElementCreateApplication(app.processIdentifier)
        var found: CFTypeRef?
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] where found == nil { AXUIElementCopyAttributeValue(item, name as CFString, &found) }
        guard let found, CFGetTypeID(found) == AXUIElementGetTypeID() else { return false }
        let window = found as! AXUIElement
        func set(_ name: String, _ isOn: Bool) -> Bool {
            AXUIElementSetAttributeValue(window, name as CFString, isOn ? kCFBooleanTrue : kCFBooleanFalse) == .success
        }
        switch state {
        case "full_screen":
            app.activate()
            return set("AXFullScreen", true)
        case "normal": return set("AXFullScreen", false) || set(kAXMinimizedAttribute, false)
        case "minimize": return set(kAXMinimizedAttribute, true)
        case "close":
            var button: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &button)
            guard let button, CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
            return AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
        default: return false
        }
    }

    // MARK: Drawings

    static func icon(for call: Call) -> String {
        switch call.name {
        case "system.wifi": return "wifi"
        case "system.dark_mode": return call.values["on"] == "yes" ? "moon" : "sun"
        case "system.info": return "gear"
        case "system.screen_off": return "moon"
        case "system.new_folder": return "folder"
        case "system.window", "system.quit": return "window"
        default: return Desk.Request.icon(ofApp: call.name.components(separatedBy: ".")[0])
        }
    }

    /// How the line shows that it worked.
    static func scene(for call: Call) -> Scene? {
        switch call.name {
        case "music.play", "music.next", "music.previous", "music.play_playlist": return .act(.spin)
        case "music.pause": return .act(.stop)
        case "music.volume": return .act(call.values["level"]?.hasPrefix("-") == true ? .quieter : .louder)
        case "messages.send", "mail.send": return .icon("plane")
        case "system.wifi", "system.dark_mode", "system.new_folder", "system.screen_off": return nil
        default: return .icon("done")
        }
    }
}
