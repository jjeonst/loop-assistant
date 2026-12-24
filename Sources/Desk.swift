import AppKit
import CoreLocation

/// Opens things on the Mac for the user. Everything here only shows something: nothing is
/// changed, sent or deleted. Addresses are built here, except for web pages, which must be https and can only be
/// opened right after a question, before Claude has read anything from an app or a page.
enum Desk {
    enum Request: Equatable {
        case weather(String), map(String, nearby: Bool), directions(from: String, to: String)
        case app(String), folder(String), settings(String)
        case youtube(String), google(String), page(URL), picture(String)

        /// Things that come as an answer are pulled in from outside. The rest is shown where it is.
        var isFetched: Bool {
            switch self { case .youtube, .google, .page, .app, .folder: return true; default: return false }
        }

        /// The shape the line takes for it.
        var icon: String {
            switch self {
            case .weather: return "cloud"
            case .map(let place, _):
                let place = place.lowercased()
                if ["restaurant", "food"].contains(where: place.contains) { return "bowl" }
                return ["cafe", "coffee"].contains(where: place.contains) ? "cup" : "pin"
            case .directions: return "route"
            case .app(let name): return Desk.appIcons[name.lowercased()] ?? "window"
            case .folder(let name): return ["pictures": "picture", "movies": "play", "music": "music"][name] ?? "folder"
            case .settings(let name): return Desk.paneIcons[name] ?? "gear"
            case .youtube: return "play"
            case .page: return "globe"
            case .google: return "search"
            case .picture: return "picture"
            }
        }
        static func icon(ofApp name: String) -> String { Request.app(name).icon }
    }

    /// A request from Claude's order, or nil if it is not one Loop knows.
    static func request(from fields: [String: String]) -> Request? {
        func field(_ name: String, _ limit: Int = 120) -> String? {
            guard let text = fields[name]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  (1...limit).contains(text.count) else { return nil }
            return text
        }
        switch fields["open"] {
        case "weather": return field("place").map(Request.weather)
        case "map": return field("place").map { .map($0, nearby: fields["near"] == "here") }
        case "directions": return field("to").map { .directions(from: field("from") ?? "", to: $0) }
        case "app": return field("name").map(Request.app)
        case "folder": return field("name").flatMap { folders[$0] == nil ? nil : .folder($0) }
        case "settings": return field("name").flatMap { panes[$0] == nil ? nil : .settings($0) }
        case "youtube": return field("query").map(Request.youtube)
        case "google": return field("query").map(Request.google)
        case "picture": return field("query").map(Request.picture)
        case "page":
            guard let text = field("address", 300), let url = URL(string: text), url.scheme == "https", url.user == nil,
                  url.host?.contains(".") == true else { return nil }
            return .page(url)
        default: return nil
        }
    }

    static let folders: [String: FileManager.SearchPathDirectory] = [
        "downloads": .downloadsDirectory, "desktop": .desktopDirectory, "documents": .documentDirectory,
        "pictures": .picturesDirectory, "movies": .moviesDirectory, "music": .musicDirectory,
    ]
    fileprivate static let appIcons = [
        "calendar": "calendar", "notes": "note", "textedit": "note", "stickies": "note", "reminders": "done",
        "mail": "mail", "messages": "bubble", "photos": "picture", "preview": "picture", "music": "music",
        "podcasts": "music", "safari": "globe", "google chrome": "globe", "chrome": "globe", "maps": "pin",
        "weather": "cloud", "clock": "clock", "contacts": "person", "facetime": "person", "books": "book",
        "dictionary": "book", "stocks": "chart", "activity monitor": "chart", "numbers": "chart", "tv": "play",
        "quicktime player": "play", "finder": "folder", "system settings": "gear",
    ]
    fileprivate static let paneIcons = [
        "wifi": "wifi", "network": "globe", "display": "sun", "sound": "speaker", "battery": "bolt",
        "notifications": "bell", "wallpaper": "picture", "focus": "moon", "storage": "disk",
    ]
    static let panes = [
        "wifi": "com.apple.wifi-settings-extension", "bluetooth": "com.apple.BluetoothSettings",
        "display": "com.apple.Displays-Settings.extension", "sound": "com.apple.Sound-Settings.extension",
        "battery": "com.apple.Battery-Settings.extension", "notifications": "com.apple.Notifications-Settings.extension",
        "keyboard": "com.apple.Keyboard-Settings.extension", "wallpaper": "com.apple.Wallpaper-Settings.extension",
        "trackpad": "com.apple.Trackpad-Settings.extension", "network": "com.apple.Network-Settings.extension",
        "appearance": "com.apple.Appearance-Settings.extension", "focus": "com.apple.Focus-Settings.extension",
        "printer": "com.apple.Print-Scan-Settings.extension", "storage": "com.apple.settings.Storage",
        "software_update": "com.apple.Software-Update-Settings.extension",
        "about_this_mac": "com.apple.SystemProfiler.AboutExtension",
    ]

    private static let weatherApp = "com.apple.weather"

    struct Opened {
        var window: NSRect?
        /// The title of the song whose page was opened.
        var song: String?
        /// Set when the window is still out of sight and waits for the lasso.
        var prey: Opener.Catch?
        /// Text on screen that Claude may explain, from the Weather app.
        var text: String?
        /// Something Loop says itself. Claude does not get to see it.
        var note: String?
    }

    /// Stands for the current location in a request.
    private static let here = "here"

    /// Opens the request and reports where it appeared, or nil if it could not be opened.
    static func open(_ request: Request, completion: @escaping (Opened?) -> Void) {
        switch request {
        case .weather(let place): openWeather(place, completion)
        case .map(here, _): showHere(completion)
        case .map(let place, let nearby):
            guard nearby else { return show(link("maps", "", "", ["q": place]), completion) }
            Locator.shared.find { spot in
                var query = ["q": place]
                if let spot { query["sll"] = "\(spot.coordinate.latitude),\(spot.coordinate.longitude)" }
                show(link("maps", "", "", query), completion)
            }
        case .directions(let from, let to):
            show(link("maps", "", "", from.isEmpty ? ["daddr": to] : ["saddr": from, "daddr": to]), completion)
        case .youtube(let query): fetch(link("https", "www.youtube.com", "/results", ["search_query": query]), completion)
        case .page(let url): fetch(url, completion)
        case .google(let query): fetch(link("https", "www.google.com", "/search", ["q": query]), completion)
        case .settings(let name): show(URL(string: "x-apple.systempreferences:\(panes[name] ?? "")"), completion)
        case .folder(let name):
            fetch(folders[name].flatMap { FileManager.default.urls(for: $0, in: .userDomainMask).first }, completion)
        case .app(let name): fetch(installedApp(name), completion)
        case .picture: completion(nil)
        }
    }

    /// Opens an app that Loop is going to use, on the page of a song if one is given.
    static func open(_ app: URL, song: String?, said: String, page: Request?, completion: @escaping (Opened?) -> Void) {
        switch page {
        case .settings(let name): return show(URL(string: "x-apple.systempreferences:\(panes[name] ?? "")"), completion)
        case .folder(let name): return show(folders[name].flatMap { FileManager.default.urls(for: $0, in: .userDomainMask).first }, completion)
        default: break
        }
        guard let song, app.lastPathComponent == "Music.app" else { return show(app, completion) }
        Lookup.song(song, said: said) { page, title in
            guard let page else { return show(Lookup.searchPage(song) ?? app, completion) }
            show(page) {
                var opened = $0
                opened?.song = title
                completion(opened)
            }
        }
    }

    private static func link(_ scheme: String, _ host: String, _ path: String, _ query: [String: String]) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = host
        parts.path = path
        parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A plus sign would otherwise be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }

    /// Only apps in the usual folders, found by name.
    static func installedApp(_ name: String) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let wanted = name.lowercased().replacingOccurrences(of: ".app", with: "")
        if wanted == "finder" { return URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app") }
        var apps: [URL] = []
        for folder in ["/Applications", "/System/Applications", "/System/Applications/Utilities", "\(home)/Applications",
                       "/System/Cryptexes/App/System/Applications"] {
            apps += (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder),
                                                                  includingPropertiesForKeys: nil)) ?? []
        }
        apps = apps.filter { $0.pathExtension == "app" }
        func names(_ app: URL) -> [String] {
            [app.deletingPathExtension().lastPathComponent, FileManager.default.displayName(atPath: app.path)]
                .map { $0.lowercased().replacingOccurrences(of: ".app", with: "") }
        }
        return apps.first { names($0).contains(wanted) }
            ?? (wanted.count > 2 ? apps.first { names($0).contains { $0.contains(wanted) } } : nil)
    }

    // MARK: Showing

    /// Like `show`, but keeps the window out of sight for the lasso where possible.
    private static func fetch(_ url: URL?, _ completion: @escaping (Opened?) -> Void) {
        guard let url else { return completion(nil) }
        Opener.bring(url) { prey in
            if let prey { completion(Opened(window: prey.frame, prey: prey)) } else { show(url, completion) }
        }
    }

    private static func show(_ url: URL?, _ completion: @escaping (Opened?) -> Void) {
        guard let url else { return completion(nil) }
        let configuration = NSWorkspace.OpenConfiguration()
        let done: (NSRunningApplication?, Error?) -> Void = { app, _ in
            DispatchQueue.main.async {
                guard let bundle = app?.bundleIdentifier else { return completion(nil) }
                waitForWindow(of: bundle, attempts: 50, last: nil) { completion(Opened(window: $0?.frame)) }
            }
        }
        if url.pathExtension == "app" {
            NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: done)
        } else { NSWorkspace.shared.open(url, configuration: configuration, completionHandler: done) }
    }

    /// Waits until the app's front window has stopped moving.
    private static func waitForWindow(of bundle: String, attempts: Int, last: NSRect?,
                                      completion: @escaping (WindowReader.Window?) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            let window = WindowReader.frontWindow(of: bundle)
            if (window != nil && window?.frame == last) || attempts == 0 { return completion(window) }
            waitForWindow(of: bundle, attempts: attempts - 1, last: window?.frame, completion: completion)
        }
    }

    // MARK: Current location

    private static func showHere(_ completion: @escaping (Opened?) -> Void) {
        Locator.shared.find { location in
            guard let location else {
                // Maps may still know, and shows it with a blue dot.
                return show(installedApp("Maps")) { completion($0.map { Opened(window: $0.window, note: Strings.text("here.off")) }) }
            }
            let spot = "\(location.coordinate.latitude),\(location.coordinate.longitude)"
            show(link("maps", "", "", ["ll": spot, "q": Strings.text("here.label"), "z": "16"])) { opened in
                geocoder.cancelGeocode()
                geocoder.reverseGeocodeLocation(location) { marks, _ in
                    let mark = marks?.first
                    var parts: [String] = []
                    for part in [mark?.administrativeArea, mark?.locality, mark?.subLocality, mark?.thoroughfare] {
                        if let part, !parts.contains(part) { parts.append(part) }
                    }
                    let note = parts.isEmpty ? Strings.text("here.shown")
                        : String(format: Strings.text("here.found"), parts.joined(separator: " "))
                    completion(opened.map { Opened(window: $0.window, note: note) })
                }
            }
        }
    }

    // MARK: Weather

    private static let geocoder = CLGeocoder()

    private static func openWeather(_ place: String, _ completion: @escaping (Opened?) -> Void) {
        if place == here {
            return Locator.shared.find {
                guard let spot = $0?.coordinate else { return completion(Opened(text: Strings.text("screen.noLocation"))) }
                openWeather(at: spot, completion)
            }
        }
        geocoder.cancelGeocode()
        geocoder.geocodeAddressString(place) { marks, _ in
            guard let spot = marks?.first?.location?.coordinate else { return completion(nil) }
            openWeather(at: spot, completion)
        }
    }

    private static func openWeather(at spot: CLLocationCoordinate2D, _ completion: @escaping (Opened?) -> Void) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: weatherApp),
              let url = link("https", "weather.apple.com", "/", ["lat": "\(spot.latitude)", "lng": "\(spot.longitude)"])
        else { return completion(nil) }
        let before = WindowReader.frontWindow(of: weatherApp).flatMap { report(in: WindowReader.text(of: $0)) }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, error in
            DispatchQueue.main.async {
                guard error == nil else { return completion(nil) }
                waitForWindow(of: weatherApp, attempts: 50, last: nil) { window in
                    guard let window else { return completion(Opened()) }
                    waitForReport(before: before, last: nil, started: Date()) {
                        completion(Opened(window: window.frame, text: $0))
                    }
                }
            }
        }
    }

    /// Waits until the app shows the new place and has stopped loading.
    private static func waitForReport(before: String?, last: String?, started: Date, completion: @escaping (String?) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let now = WindowReader.frontWindow(of: weatherApp).flatMap { report(in: WindowReader.text(of: $0)) }
            let waited = Date().timeIntervalSince(started)
            func place(_ text: String?) -> Substring? { text?.split(separator: ",").first }
            // The same place may have been open already, so do not wait for a change forever.
            let isNew = place(now) != place(before) || waited > 3
            if now != nil, now == last, isNew { return completion(now) }
            if waited > 8 { return completion(isNew ? now : nil) }
            waitForReport(before: before, last: now, started: started, completion: completion)
        }
    }

    /// The part about the place being shown. The app's list of saved places, which includes the
    /// current location, comes before it and is never passed on.
    static func report(in text: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        guard let title = lines.first, !title.isEmpty,
              let start = lines.lastIndex(where: { $0.hasPrefix(title + ", ") }), start > 0,
              !lines[start...].contains(where: { $0.contains("My Location") }) else { return nil }
        let report = lines[start...].joined(separator: "\n")
        return report.count > 40 ? String(report.prefix(1800)) : nil
    }

    /// A place for the drawing and its card beside a window, or over its lower right corner.
    static func spot(beside window: NSRect) -> NSPoint {
        let area = (NSScreen.screens.first { $0.frame.contains(NSPoint(x: window.midX, y: window.midY)) }
                    ?? NSScreen.main)?.visibleFrame ?? window
        let half: CGFloat = 180, gap: CGFloat = 14
        let y = min(window.maxY, area.maxY) - Scene.iconHalfSize.height - 8
        if window.maxX + gap + half * 2 + 8 <= area.maxX { return NSPoint(x: window.maxX + gap + half, y: y) }
        if window.minX - gap - half * 2 - 8 >= area.minX { return NSPoint(x: window.minX - gap - half, y: y) }
        return NSPoint(x: min(window.maxX, area.maxX) - half - gap,
                       y: max(window.minY, area.minY) + ChatPanel.room + Scene.iconHalfSize.height)
    }
}
