import Foundation

/// Answers questions with the locally installed Claude Code CLI and the user's own sign-in.
/// Claude gets no tools: it cannot read files, run commands or use connectors. It only
/// returns text, and Loop decides what to do with it.
final class Brain {
    enum Failure: String { case notInstalled, signedOut, limit, unsafe, other }

    /// What Claude asks Loop to draw or do, already checked against what Loop allows.
    enum Order: Equatable {
        case shape(String), place(String), digits(String)
        case stopwatch, latestDownload, themes
    }

    var onOrder: ((Order) -> Void)?
    /// The whole answer so far.
    var onText: ((String) -> Void)?
    var onDone: (() -> Void)?
    var onFailure: ((Failure) -> Void)?

    private(set) var isBusy = false
    /// Development only.
    var executable: URL?

    private var process: Process?
    private var input: FileHandle?
    private var pending = Data()
    private var raw = "", question = ""
    private var hasOrder = false
    private var isFresh = false                       // the process has not been asked anything yet
    private var history: [(question: String, answer: String)] = []
    private var timeout: Timer?, idle: Timer?

    /// Starts Claude while the user is still typing, so the first answer comes sooner.
    func prepare() {
        guard process == nil, start() else { return }
        waitForQuestion()
    }

    func ask(_ text: String) {
        guard !isBusy else { return }
        idle?.invalidate()
        question = text
        raw = ""
        hasOrder = false
        isBusy = true

        let now = Date().formatted(.dateTime.year().month().day().weekday(.wide).hour().minute()
            .locale(Locale(identifier: "en_US")))
        var message = "[Now: \(now)]\n"
        if process == nil, !start() { return fail(.notInstalled) }
        if isFresh {
            isFresh = false
            // A new process knows nothing, so remind it of the last few exchanges.
            for turn in history.suffix(6) { message += "[Earlier] User: \(turn.question)\nYou: \(turn.answer)\n" }
        }
        message += text
        let event: [String: Any] = ["type": "user", "message": ["role": "user", "content": message]]
        guard var data = try? JSONSerialization.data(withJSONObject: event) else { return fail(.other) }
        data.append(0x0A)
        do { try input?.write(contentsOf: data) } catch { return fail(.other) }
        timeout = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in self?.fail(.other) }
    }

    /// Ends the conversation. Nothing of it is kept.
    func forget() {
        stop()
        history = []
    }

    // MARK: Process

    private static var installed: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first(where: FileManager.default.isExecutableFile).map { URL(fileURLWithPath: $0) }
    }

    private func start() -> Bool {
        guard let program = executable ?? Brain.installed else { return false }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("loop-assistant-chat")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let process = Process(), stdin = Pipe(), stdout = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.currentDirectoryURL = folder
        process.arguments = ["-p", Brain.sandbox, program.path] + [
            "-p", "--safe-mode", "--tools", "", "--strict-mcp-config", "--disable-slash-commands",
            "--no-session-persistence", "--model", "sonnet", "--effort", "low", "--system-prompt", Brain.prompt,
            "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
        ]
        // Always use the user's own sign-in, never an API key that happens to be set.
        process.environment = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix("ANTHROPIC") && !$0.key.hasPrefix("CLAUDE")
        }
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        stdout.fileHandleForReading.readabilityHandler = { [weak self, weak process] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async {
                guard let self, let process, self.process === process else { return }
                if data.isEmpty { self.ended() } else { self.receive(data) }
            }
        }
        do { try process.run() } catch { return false }
        self.process = process
        input = stdin.fileHandleForWriting
        pending = Data()
        isFresh = true
        return true
    }

    /// Keeps Claude out of personal folders altogether. It looks up earlier project folders
    /// when it starts, which would otherwise make macOS ask for access on Loop's behalf.
    private static var sandbox: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Library/Mobile Documents",
                       "Library/CloudStorage"].map { "(subpath \"\(home)/\($0)\")" }
        return "(version 1)(allow default)(deny file-read* file-write* \(folders.joined(separator: " ")) (subpath \"/Volumes\"))"
    }

    private func stop() {
        timeout?.invalidate()
        idle?.invalidate()
        isBusy = false
        let old = process
        process = nil
        try? input?.close()
        input = nil
        if old?.isRunning == true { old?.terminate() }
    }

    /// The process uses a few hundred MB, so do not keep it around for long.
    private func waitForQuestion() {
        idle?.invalidate()
        idle = Timer.scheduledTimer(withTimeInterval: 180, repeats: false) { [weak self] _ in self?.stop() }
    }

    private func ended() {
        if isBusy { fail(.other) } else { stop() }
    }

    private func fail(_ failure: Failure) {
        stop()
        onFailure?(failure)
    }

    // MARK: Reading the answer

    private func receive(_ data: Data) {
        pending.append(data)
        while let end = pending.firstIndex(of: 0x0A) {
            let line = pending[pending.startIndex..<end]
            pending = Data(pending[(end + 1)...])
            if let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { handle(event) }
            if process == nil { return }
        }
    }

    private func handle(_ event: [String: Any]) {
        switch event["type"] as? String {
        case "system" where event["subtype"] as? String == "init":
            // Refuse to go on if Claude was given anything it could act with.
            let tools = event["tools"] as? [Any], servers = event["mcp_servers"] as? [Any]
            if tools?.isEmpty != true || servers?.isEmpty != true { fail(.unsafe) }
        case "stream_event":
            let delta = (event["event"] as? [String: Any])?["delta"] as? [String: Any]
            guard isBusy, delta?["type"] as? String == "text_delta", let text = delta?["text"] as? String else { return }
            raw += text
            show(isComplete: false)
        case "result":
            guard isBusy else { return }
            let text = event["result"] as? String ?? ""
            if event["is_error"] as? Bool == true { return fail(Brain.failure(for: text)) }
            raw = text
            isBusy = false
            timeout?.invalidate()
            let answer = show(isComplete: true)
            // The order may have ended the chat.
            guard process != nil else { return }
            history.append((question, answer))
            waitForQuestion()
            onDone?()
        default: break
        }
    }

    /// The first line is an order, the rest is the answer.
    @discardableResult
    private func show(isComplete: Bool) -> String {
        let trimmed = raw.drop(while: \.isWhitespace)
        var answer = String(trimmed)
        if trimmed.first == "{" {
            let end = trimmed.firstIndex(of: "\n")
            guard end != nil || isComplete else { return "" }
            let line = trimmed[..<(end ?? trimmed.endIndex)]
            if !hasOrder, let order = Brain.order(from: String(line)) {
                hasOrder = true
                onOrder?(order)
            }
            answer = String(trimmed[(end ?? trimmed.endIndex)...])
        }
        answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !answer.isEmpty { onText?(answer) }
        return answer
    }

    static func order(from line: String) -> Order? {
        guard let fields = try? JSONDecoder().decode([String: String].self, from: Data(line.utf8)) else { return nil }
        switch fields["do"] {
        case "stopwatch": return .stopwatch
        case "latest_download": return .latestDownload
        case "themes": return .themes
        default: break
        }
        guard let draw = fields["draw"] else { return nil }
        if draw == "digits", let value = fields["value"], (1...8).contains(value.count),
           value.allSatisfy({ $0 == ":" || ($0.isASCII && $0.isNumber) }) { return .digits(value) }
        if shapes.contains(draw) { return .shape(draw) }
        if Theme.all.contains(where: { $0.id == draw }) { return .place("scene.\(draw)") }
        return nil
    }

    private static func failure(for text: String) -> Failure {
        let text = text.lowercased()
        if text.contains("logged in") || text.contains("/login") || text.contains("authenticat") { return .signedOut }
        return text.contains("limit") ? .limit : .other
    }

    private static let shapes = ["wave", "search", "folder", "bell", "clock", "moon", "question", "knot", "done",
                                 "failed", "several"]

    private static var prompt: String {
        """
        You are Loop, a personal assistant that lives in the macOS menu bar and is drawn as one living line. \
        Your tone is that of a composed, concise secretary: polite, plain, no emoji, no small talk, no flattery.

        Every reply starts with one line of JSON that says what the line should draw, then a line break, then the answer.
        {"draw":"<name>"} where name is one of: \(shapes.joined(separator: ", ")). \
        knot means something is complicated or tied together, several means a few options.
        {"draw":"<place>"} for a place in the United States, one of: \(Theme.all.map(\.id).joined(separator: ", ")).
        {"draw":"digits","value":"12:30"} when the answer is a time or a whole number. Digits and colons, 8 at most.
        {"do":"stopwatch"}, {"do":"latest_download"} or {"do":"themes"} only when the user asks to start a stopwatch, \
        see their latest download, or change the theme.

        Answer in the language the user writes in. In Korean, use polite haeyo-che. Use one to three short sentences, \
        a little more only when really needed. Plain text only, no Markdown.
        You cannot open files, run commands, browse the web, or see calendars, reminders or the screen. When asked for \
        that, say so briefly instead of guessing. Say when you are unsure or when facts may have changed.
        """
    }
}
