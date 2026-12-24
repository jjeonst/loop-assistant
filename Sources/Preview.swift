import AppKit
import LinkPresentation
import WebKit

/// A picture or web page shown as a card beside the chat. The lasso brings it in.
final class PreviewCard: NSObject {
    struct Content { let image: NSImage, title: String, page: URL }

    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let view = CardView()
    private(set) var frame = NSRect.zero

    override init() {
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.contentView = view
    }

    /// Works out the card's place beside `chat`. It stays invisible until it is moved in.
    func prepare(_ content: Content, beside chat: NSRect, in area: NSRect) {
        let size = content.image.size, strip = CardView.strip
        let scale = min(380 / max(size.width, 1), min(420, area.height - strip - 40) / max(size.height, 1))
        let width = max(size.width * scale, 220), height = max(size.height * scale, 90) + strip
        let onLeft = chat.minX - 24 - width >= area.minX + 8
        let x = onLeft ? chat.minX - 24 - width : min(chat.maxX + 24, area.maxX - width - 8)
        frame = NSRect(x: x.rounded(), y: max(min(chat.maxY, area.maxY - 14) - height, area.minY + 14).rounded(),
                       width: width.rounded(), height: height.rounded())
        view.show(content)
    }

    func place(at offset: CGFloat) {
        panel.setFrame(frame.offsetBy(dx: offset, dy: 0), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func close() { panel.orderOut(nil) }

    /// Development only.
    func writeImage(to url: URL) {
        guard panel.isVisible, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// A click opens the page.
private final class CardView: NSView {
    static let strip: CGFloat = 46
    private let picture = NSImageView(), title = NSTextField(labelWithString: ""), host = NSTextField(labelWithString: "")
    private var page: URL?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(white: 0.07, alpha: 0.95).cgColor
        picture.imageScaling = .scaleProportionallyUpOrDown
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .white
        host.font = .systemFont(ofSize: 11)
        host.textColor = NSColor(white: 1, alpha: 0.6)
        for label in [title, host] { label.lineBreakMode = .byTruncatingTail }
        [picture, title, host].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    func show(_ content: PreviewCard.Content) {
        picture.image = content.image
        title.stringValue = content.title
        // The real address, so a page cannot pretend to be another one.
        host.stringValue = (content.page.host ?? "").replacingOccurrences(of: "www.", with: "", options: .anchored)
        page = content.page
        needsLayout = true
    }

    override func layout() {
        super.layout()
        picture.frame = NSRect(x: 0, y: Self.strip, width: bounds.width, height: bounds.height - Self.strip)
        title.frame = NSRect(x: 12, y: 22, width: bounds.width - 24, height: 17)
        host.frame = NSRect(x: 12, y: 7, width: bounds.width - 24, height: 14)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) { if event.clickCount == 1, let page { NSWorkspace.shared.open(page) } }
}

/// Loads a page out of sight, without cookies or anything else kept, and takes a picture of its top.
private final class PageSnapshot: NSObject, WKNavigationDelegate {
    private static var current: PageSnapshot?
    private let web: WKWebView
    private var completion: ((NSImage?) -> Void)?

    static func take(of page: URL, completion: @escaping (NSImage?) -> Void) {
        current?.finish(nil)
        current = PageSnapshot(page, completion)
    }

    private init(_ page: URL, _ completion: @escaping (NSImage?) -> Void) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 860, height: 780), configuration: configuration)
        self.completion = completion
        super.init()
        web.navigationDelegate = self
        web.load(URLRequest(url: page, timeoutInterval: 8))
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in self?.finish(nil) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.web.takeSnapshot(with: nil) { image, _ in self?.finish(image) }
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(nil) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(nil) }
    /// Only web pages; nothing may open another app or start a download.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.scheme == "https" && !action.shouldPerformDownload ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let status = (response.response as? HTTPURLResponse)?.statusCode ?? 200
        if response.isForMainFrame, status >= 400 { decisionHandler(.cancel); return finish(nil) }
        decisionHandler(response.canShowMIMEType ? .allow : .cancel)
    }

    private func finish(_ image: NSImage?) {
        guard let completion else { return }
        self.completion = nil
        web.stopLoading()
        if PageSnapshot.current === self { PageSnapshot.current = nil }
        completion(image)
    }
}

/// Looks up pictures and page previews without a browser window.
enum Lookup {
    /// A picture from Wikipedia.
    static func picture(_ query: String, completion: @escaping (PreviewCard.Content?) -> Void) {
        load("https://en.wikipedia.org/w/api.php", [
            "action": "query", "generator": "search", "gsrsearch": query, "gsrlimit": "4", "prop": "pageimages|info",
            "piprop": "thumbnail", "pithumbsize": "800", "inprop": "url", "format": "json",
        ]) { data in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let pages = ((json?["query"] as? [String: Any])?["pages"] as? [String: [String: Any]])?.values
                .sorted { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) } ?? []
            for page in pages {
                guard let title = page["title"] as? String, let link = (page["fullurl"] as? String).flatMap(URL.init),
                      let source = ((page["thumbnail"] as? [String: Any])?["source"] as? String).flatMap(URL.init),
                      source.scheme == "https", source.host?.hasSuffix(".wikimedia.org") == true else { continue }
                return fetch(source) { completion($0.flatMap(NSImage.init(data:)).map { .init(image: $0, title: title, page: link) }) }
            }
            completion(nil)
        }
    }

    /// The picture a page describes itself with, or a view of the page when that is only a logo.
    static func preview(of pages: [URL], completion: @escaping (PreviewCard.Content?) -> Void) {
        guard let page = pages.first else { return completion(nil) }
        let next = { preview(of: Array(pages.dropFirst()), completion: completion) }
        guard page.scheme == "https", let host = page.host, host.contains("."), !host.hasSuffix(".local"),
              host.rangeOfCharacter(from: .letters) != nil else { return next() }
        let provider = LPMetadataProvider()
        provider.timeout = 6
        provider.startFetchingMetadata(for: page) { data, _ in
            let snapshot = {
                PageSnapshot.take(of: page) { image in
                    if let image { completion(.init(image: image, title: data?.title ?? host, page: page)) } else { next() }
                }
            }
            guard let data, let source = data.imageProvider, source.canLoadObject(ofClass: NSImage.self) else {
                return DispatchQueue.main.async(execute: snapshot)
            }
            source.loadObject(ofClass: NSImage.self) { image, _ in
                DispatchQueue.main.async {
                    guard let image = image as? NSImage, image.size.width >= 300,
                          image.size.width > image.size.height * 1.2 else { return snapshot() }
                    completion(.init(image: image, title: data.title ?? host, page: page))
                }
            }
        }
    }

    /// The page of a song in the Music app, and its title. Claude sometimes swaps a title it does not know for one
    /// it does, so when words of the user are missing in its choice, a song with the user's own words comes first.
    static func song(_ query: String, said: String, completion: @escaping (URL?, String) -> Void) {
        let words = ownWords(said)
        guard words.contains(where: { !query.lowercased().contains($0) }) else { return song(query, completion: completion) }
        song(words.joined(separator: " ")) { page, title in
            let name = ownWords(core(title))
            if page != nil, !name.isEmpty, name.allSatisfy(words.contains), name.contains(where: { !query.lowercased().contains($0) }) {
                return completion(page, title)
            }
            song(query, completion: completion)
        }
    }

    /// The same song has other numbers and titles in other countries, and Music shows nothing for a number that
    /// belongs to another country. So this looks for the song among what the artist has in this one.
    private static func available(_ songs: [[String: Any]], in region: String, from all: [[String: Any]], _ query: String,
                                  completion: @escaping ([String: Any]?) -> Void) {
        let usual = songs.first { $0["isStreamable"] as? Bool != false } ?? songs.first
        guard region != "US" else { return completion(usual) }
        func lookup(_ fields: [String: String], _ found: @escaping ([[String: Any]]) -> Void) {
            load("https://itunes.apple.com/lookup", fields.merging(["country": region]) { $1 }) { data in
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
                found((json?["results"] as? [[String: Any]] ?? []).filter { $0["trackId"] != nil && $0["isStreamable"] as? Bool != false })
            }
        }
        func byArtist() {
            let wanted = words(query)
            // Without a fitting song, the title may be one that is only used in this country.
            guard let artist = songs.first ?? all.first(where: { words($0["artistName"] as? String ?? "").allSatisfy(wanted.contains) }),
                  let id = artist["artistId"] as? Int else { return completion(usual) }
            let singer = words(artist["artistName"] as? String ?? "")
            let title = songs.first?["trackName"] as? String ?? wanted.filter { !singer.contains($0) }.joined(separator: " ")
            func list(_ orders: [String]) {
                // Rather the search page of Music than a remix nobody asked for.
                guard let order = orders.first else { return completion(nil) }
                lookup(["id": String(id), "entity": "song", "limit": "200", "sort": order]) { here in
                    if here.isEmpty { return completion(usual) }
                    let versions: Set = ["remix", "ver", "version", "mixed", "mix", "live", "instrumental", "sped", "slowed", "acapella", "inst"]
                    let asked = words(title + " " + query)
                    let song = ranked(here, for: title).first {
                        words($0["trackName"] as? String ?? "").allSatisfy { !versions.contains($0) || asked.contains($0) }
                    }
                    if let song { completion(song) } else { list(Array(orders.dropFirst())) }
                }
            }
            list(["popular", "recent"])
        }
        let same = songs.filter { core($0["trackName"] as? String ?? "") == core(songs[0]["trackName"] as? String ?? "") }
        guard !same.isEmpty else { return byArtist() }
        lookup(["id": same.prefix(20).compactMap { $0["trackId"] as? Int }.map(String.init).joined(separator: ",")]) { here in
            let ids = here.compactMap { $0["trackId"] as? Int }
            if let song = same.first(where: { ids.contains($0["trackId"] as? Int ?? 0) }) {
                // With the title and number of this country.
                return completion(here.first { $0["trackId"] as? Int == song["trackId"] as? Int })
            }
            byArtist()
        }
    }

    /// The first result is often just a popular song of the same artist, so title and artist both have to fit.
    /// Nothing is better than a wrong song.
    static func ranked(_ songs: [[String: Any]], for query: String) -> [[String: Any]] {
        let wanted = words(query), all = wanted.joined()
        var fits: [(song: [String: Any], score: Double)] = []
        for (place, song) in songs.enumerated() {
            guard let title = song["trackName"] as? String, let artist = song["artistName"] as? String else { continue }
            let name = words(core(title)), joined = name.joined()
            guard !name.isEmpty, name.allSatisfy(wanted.contains) || all.hasSuffix(joined) || all.hasPrefix(joined) else { continue }
            let known = words(title) + words(artist), together = known.joined()
            // What is left of the query should be the artist.
            let rest = wanted.filter { !name.contains($0) && !joined.contains($0) }
            let fitting = rest.filter { known.contains($0) || $0.count > 3 && together.contains($0) }
            guard rest.isEmpty || fitting.count * 2 >= rest.count else { continue }
            // A cover may carry the artist in its title, so the artist counts more than anything else.
            let singer = words(artist), alone = singer.joined()
            let isBy = wanted.filter { singer.contains($0) || $0.count > 3 && alone.contains($0) }.count
            let extra = words(title).filter { !wanted.contains($0) }.count, others = singer.filter { !wanted.contains($0) }.count
            let score = Double(isBy + fitting.count - rest.count) * 10 + Double(joined.count) / 10 - Double(extra) * 2
                - Double(others) / 2 - Double(place) / 100
            fits.append((song, score))
        }
        return fits.sorted { $0.score > $1.score }.map(\.song)
    }

    /// A title without additions such as "(feat. ...)" or "[English ver.]".
    static func core(_ title: String) -> String {
        let end = title.dropFirst().firstIndex { "([".contains($0) } ?? title.endIndex
        return String(title[..<end])
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { !"'\u{2019}.".contains($0) }.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    /// The search page of the Music app, for songs the catalog search does not find.
    static func searchPage(_ query: String) -> URL? {
        var parts = URLComponents(string: "music://music.apple.com/\((Locale.current.region?.identifier ?? "US").lowercased())/search")
        parts?.queryItems = [URLQueryItem(name: "term", value: query)]
        return parts?.url
    }

    /// Words in Latin letters, without those that only ask for something.
    static func ownWords(_ text: String) -> [String] {
        let asking: Set = ["play", "the", "song", "music", "next", "queue", "please", "apple", "add", "put", "and", "then", "by", "of", "loop"]
        return text.lowercased().components(separatedBy: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789").inverted)
            .filter { $0.count > 2 && !asking.contains($0) }
    }

    private static func song(_ query: String, completion: @escaping (URL?, String) -> Void) {
        let region = Locale.current.region?.identifier ?? "US"
        func search(_ countries: [String]) {
            guard let country = countries.first else { return completion(nil, "") }
            load("https://itunes.apple.com/search", ["term": query, "country": country, "entity": "song", "limit": "100"]) { data in
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
                let all = json?["results"] as? [[String: Any]] ?? [], songs = ranked(all, for: query)
                guard !all.isEmpty else { return search(Array(countries.dropFirst())) }
                available(songs, in: region, from: all, query) { song in
                    guard let song else { return completion(nil, "") }
                    guard let found = song["trackViewUrl"] as? String, var parts = URLComponents(string: found),
                          parts.host == "music.apple.com" else { return completion(nil, "") }
                    parts.scheme = "music"
                    parts.queryItems = parts.queryItems?.filter { $0.name == "i" }
                    completion(parts.url, song["trackName"] as? String ?? "")
                }
            }
        }
        // The search has no songs for Korea at all.
        search(["US", "KR"].contains(region) ? ["US"] : [region, "US"])
    }

    private static func load(_ address: String, _ query: [String: String], _ completion: @escaping (Data?) -> Void) {
        var parts = URLComponents(string: address)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        fetch(parts.url!, completion)
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.httpAdditionalHeaders = ["User-Agent": "Loop/1.0"]
        return URLSession(configuration: configuration)
    }()

    private static func fetch(_ url: URL, _ completion: @escaping (Data?) -> Void) {
        session.dataTask(with: url) { data, response, _ in
            let isFine = (response as? HTTPURLResponse)?.statusCode == 200 && (data?.count ?? 0) < 12_000_000
            DispatchQueue.main.async { completion(isFine ? data : nil) }
        }.resume()
    }
}
