import AppKit
import CoreLocation

/// Opens things on the Mac for the user. Everything here only shows something: nothing is
/// changed, sent or deleted. Addresses are built here, so Claude cannot supply its own.
enum Desk {
    enum Request: Equatable {
        case weather(String), map(String), directions(from: String, to: String)
        case app(String), folder(String), settings(String)
        case youtube(String), google(String)
    }

    /// A request from Claude's order, or nil if it is not one Loop knows.
    static func request(from fields: [String: String]) -> Request? {
        func field(_ name: String) -> String? {
            guard let text = fields[name]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  (1...120).contains(text.count) else { return nil }
            return text
        }
        switch fields["open"] {
        case "weather": return field("place").map(Request.weather)
        case "map": return field("place").map(Request.map)
        case "directions": return field("to").map { .directions(from: field("from") ?? "", to: $0) }
        case "app": return field("name").map(Request.app)
        case "folder": return field("name").flatMap { folders[$0] == nil ? nil : .folder($0) }
        case "settings": return field("name").flatMap { panes[$0] == nil ? nil : .settings($0) }
        case "youtube": return field("query").map(Request.youtube)
        case "google": return field("query").map(Request.google)
        default: return nil
        }
    }

    static let folders: [String: FileManager.SearchPathDirectory] = [
        "downloads": .downloadsDirectory, "desktop": .desktopDirectory, "documents": .documentDirectory,
        "pictures": .picturesDirectory, "movies": .moviesDirectory, "music": .musicDirectory,
    ]
    static let panes = [
        "wifi": "com.apple.wifi-settings-extension", "bluetooth": "com.apple.BluetoothSettings",
        "display": "com.apple.Displays-Settings.extension", "sound": "com.apple.Sound-Settings.extension",
        "battery": "com.apple.Battery-Settings.extension", "notifications": "com.apple.Notifications-Settings.extension",
        "keyboard": "com.apple.Keyboard-Settings.extension", "wallpaper": "com.apple.Wallpaper-Settings.extension",
    ]

    private static let weatherApp = "com.apple.weather"

    struct Opened {
        var window: NSRect?
        /// Text on screen that Claude may explain. Only the Weather app is ever read.
        var text: String?
    }

    /// Opens the request and reports where it appeared, or nil if it could not be opened.
    static func open(_ request: Request, completion: @escaping (Opened?) -> Void) {
        switch request {
        case .weather(let place): openWeather(place, completion)
        case .map(let place): show(link("maps", "", "", ["q": place]), completion)
        case .directions(let from, let to):
            show(link("maps", "", "", from.isEmpty ? ["daddr": to] : ["saddr": from, "daddr": to]), completion)
        case .youtube(let query): show(link("https", "www.youtube.com", "/results", ["search_query": query]), completion)
        case .google(let query): show(link("https", "www.google.com", "/search", ["q": query]), completion)
        case .settings(let name): show(URL(string: "x-apple.systempreferences:\(panes[name] ?? "")"), completion)
        case .folder(let name):
            show(folders[name].flatMap { FileManager.default.urls(for: $0, in: .userDomainMask).first }, completion)
        case .app(let name): show(installedApp(name), completion)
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
    private static func installedApp(_ name: String) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let wanted = name.lowercased().replacingOccurrences(of: ".app", with: "")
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

    private static func show(_ url: URL?, _ completion: @escaping (Opened?) -> Void) {
        guard let url else { return completion(nil) }
        let configuration = NSWorkspace.OpenConfiguration()
        let done: (NSRunningApplication?, Error?) -> Void = { app, _ in
            DispatchQueue.main.async {
                guard let bundle = app?.bundleIdentifier else { return completion(nil) }
                waitForWindow(of: bundle, attempts: 20, last: nil) { completion(Opened(window: $0?.frame)) }
            }
        }
        if url.pathExtension == "app" {
            NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: done)
        } else { NSWorkspace.shared.open(url, configuration: configuration, completionHandler: done) }
    }

    /// Waits until the app's front window has stopped moving.
    private static func waitForWindow(of bundle: String, attempts: Int, last: NSRect?,
                                      completion: @escaping (WindowReader.Window?) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let window = WindowReader.frontWindow(of: bundle)
            if (window != nil && window?.frame == last) || attempts == 0 { return completion(window) }
            waitForWindow(of: bundle, attempts: attempts - 1, last: window?.frame, completion: completion)
        }
    }

    // MARK: Weather

    private static let geocoder = CLGeocoder()

    private static func openWeather(_ place: String, _ completion: @escaping (Opened?) -> Void) {
        geocoder.cancelGeocode()
        geocoder.geocodeAddressString(place) { marks, _ in
            guard let spot = marks?.first?.location?.coordinate,
                  let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: weatherApp),
                  let url = link("https", "weather.apple.com", "/", ["lat": "\(spot.latitude)", "lng": "\(spot.longitude)"])
            else { return completion(nil) }
            let before = WindowReader.frontWindow(of: weatherApp).flatMap { report(in: WindowReader.text(of: $0)) }
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, error in
                DispatchQueue.main.async {
                    guard error == nil else { return completion(nil) }
                    waitForWindow(of: weatherApp, attempts: 20, last: nil) { window in
                        guard let window else { return completion(Opened()) }
                        waitForReport(before: before, last: nil, started: Date()) {
                            completion(Opened(window: window.frame, text: $0))
                        }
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
