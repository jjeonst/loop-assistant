import Foundation

/// News from outside, such as "Claude Code is done" or "the Slurm job failed". Other programs drop a small file
/// into a folder, and Loop shows it. The text is only ever displayed. It is never sent to Claude.
struct Notice: Codable, Equatable {
    var text: String, detail: String?
    var isFailure = false

    static let support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/io.github.jjeonst.loop-assistant")
    static let folder = support.appendingPathComponent("notices")

    /// One line without control characters.
    static func clean(_ text: String, _ length: Int = 80) -> String {
        let line = text.components(separatedBy: CharacterSet.controlCharacters.union(.newlines)).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return line.count > length ? line.prefix(length - 1) + "\u{2026}" : line
    }

    func post() {
        let name = UUID().uuidString
        try? FileManager.default.createDirectory(at: Notice.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(self) else { return }
        // Atomic, so Loop never reads half a file.
        try? data.write(to: Notice.folder.appendingPathComponent(name + ".json"), options: .atomic)
    }

    static func duration(_ seconds: Double) -> String {
        let minutes = max(1, Int(seconds / 60))
        return minutes < 60 ? String(format: Strings.text("notice.minutes"), minutes)
            : String(format: Strings.text("notice.hours"), minutes / 60, minutes % 60)
    }
}

/// Watches the folder. Costs nothing while nothing happens.
final class NoticeInbox {
    var onNotices: (([Notice]) -> Void)?
    /// Something else changed, such as a request to watch a job.
    var onChange: (() -> Void)?
    private var source: DispatchSourceFileSystemObject?

    func start() {
        try? FileManager.default.createDirectory(at: Notice.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = Darwin.open(Notice.folder.path, O_EVTONLY)
        guard file >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            // Several at once become one notice.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.collect() }
        }
        source.setCancelHandler { Darwin.close(file) }
        source.resume()
        self.source = source
        collect()
    }

    private func collect() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Notice.folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
        var found: [(Date, Notice)] = []
        for file in files where file.pathExtension == "json" {
            let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let date = values?.contentModificationDate ?? .distantPast
            // Old news from while Loop was not running is dropped.
            if (values?.fileSize ?? .max) < 4096, date > Date() - 12 * 3600, let data = try? Data(contentsOf: file),
               var notice = try? JSONDecoder().decode(Notice.self, from: data) {
                notice.text = Notice.clean(notice.text)
                notice.detail = notice.detail.map { Notice.clean($0, 60) }
                if !notice.text.isEmpty { found.append((date, notice)) }
            }
            try? FileManager.default.removeItem(at: file)
        }
        onChange?()
        if !found.isEmpty { onNotices?(found.sorted { $0.0 < $1.0 }.map(\.1)) }
    }
}

/// What the Loop program does when a script or Claude Code calls it, instead of starting the app.
enum CommandLineTool {
    /// Turns that were quicker than this need no notice, since the user is most likely still there.
    static let longTurn = 120.0

    /// Returns false if Loop should start as an app.
    static func run(_ arguments: [String]) -> Bool {
        guard arguments.count > 1 else { return false }
        switch arguments[1] {
        case "--notify":
            // Loop --notify "Training is done" ["details"] [--failed]
            let words = arguments.dropFirst(2).filter { $0 != "--failed" }
            guard let text = words.first else { return usage() }
            Notice(text: text, detail: words.dropFirst().first, isFailure: arguments.contains("--failed")).post()
        case "--watch-slurm":
            // Loop --watch-slurm <ssh host> [job id]
            guard arguments.count > 2, let job = Slurm.Job(host: arguments[2], ids: arguments.count > 3 ? arguments[3] : "") else { return usage() }
            Slurm.request(job)
            print("Loop checks \(job.host) once a minute while it is running.")
        case "--claude-hook": claudeHook(FileHandle.standardInput.readDataToEndOfFile())
        default: return false
        }
        return true
    }

    private static func usage() -> Bool {
        print("Loop --notify \"text\" [\"details\"] [--failed]\nLoop --watch-slurm <ssh host> [job id]")
        return true
    }

    private struct Turn: Codable { var start: Date, title: String, isWaiting = false }

    /// Called by Claude Code when a prompt is sent and when Claude stops. Prints nothing, because Claude Code would
    /// show the output to Claude.
    static func claudeHook(_ input: Data, now: Date = Date()) {
        guard let fields = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              let event = fields["hook_event_name"] as? String, let session = fields["session_id"] as? String,
              !session.isEmpty, session.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return }
        let folder = Notice.support.appendingPathComponent("claude-turns"), file = folder.appendingPathComponent(session + ".json")
        var turn = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Turn.self, from: $0) }
        func save(_ turn: Turn) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? JSONEncoder().encode(turn).write(to: file, options: .atomic)
        }
        switch event {
        case "UserPromptSubmit":
            let prompt = Notice.clean(fields["prompt"] as? String ?? "", 60)
            // Claude Code wakes Claude with a tagged message when background work ends. That continues the same work.
            if turn?.isWaiting == true, prompt.hasPrefix("<") || prompt.isEmpty { return }
            save(Turn(start: now, title: prompt))
            for old in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            where (try? old.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now < now - 7 * 86400 {
                try? FileManager.default.removeItem(at: old)
            }
        case "Stop", "StopFailure":
            guard turn != nil else { return }
            let wakeups = (fields["session_crons"] as? [[String: Any]] ?? []).filter { $0["recurring"] as? Bool == false }
            if event == "Stop", (fields["background_tasks"] as? [Any])?.isEmpty == false || !wakeups.isEmpty {
                turn!.isWaiting = true
                return save(turn!)
            }
            try? FileManager.default.removeItem(at: file)
            let time = now.timeIntervalSince(turn!.start)
            guard time >= longTurn else { return }
            let place = (fields["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }
            Notice(text: String(format: Strings.text(event == "Stop" ? "notice.claude" : "notice.claudeFailed"), Notice.duration(time)),
                   detail: turn!.title.isEmpty || turn!.title.hasPrefix("<") ? place : turn!.title, isFailure: event != "Stop").post()
        default: break
        }
    }
}

/// Asks a cluster over ssh, with the keys the user already has, whether jobs are still in the queue.
final class Slurm {
    struct Job: Codable, Equatable {
        let host: String
        /// Separated by commas. Empty means everything of the user that is in the queue right now.
        var ids: String
        var since = Date(), failures = 0

        /// Both end up in a command, so only harmless characters are allowed.
        init?(host: String, ids: String) {
            let isHost = host.range(of: "^[A-Za-z0-9][A-Za-z0-9._@-]{0,99}$", options: .regularExpression) != nil
            guard isHost, ids.isEmpty || ids.range(of: "^[0-9][0-9_,]{0,900}$", options: .regularExpression) != nil else { return nil }
            (self.host, self.ids) = (host, ids)
        }
    }

    enum Answer: Equatable { case waiting, queue([String]), ended(isFailure: Bool, states: String), noSlurm, unreachable }

    var onNotice: ((Notice) -> Void)?
    private var timer: Timer?, isAsking = false
    /// Development only.
    var program = "/usr/bin/ssh"

    private(set) var jobs: [Job] {
        get { UserDefaults.standard.data(forKey: "jobs").flatMap { try? JSONDecoder().decode([Job].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "jobs") }
    }

    private static let requests = Notice.support.appendingPathComponent("notices/watch.txt")

    /// From the command line, for the app that is running.
    static func request(_ job: Job) {
        var all = (try? Data(contentsOf: requests)).flatMap { try? JSONDecoder().decode([Job].self, from: $0) } ?? []
        all.append(job)
        try? FileManager.default.createDirectory(at: Notice.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? JSONEncoder().encode(all).write(to: requests, options: .atomic)
    }

    /// Goes on with the jobs from before, and looks for new requests.
    func resume() {
        if let data = try? Data(contentsOf: Slurm.requests) {
            try? FileManager.default.removeItem(at: Slurm.requests)
            for job in (try? JSONDecoder().decode([Job].self, from: data)) ?? [] {
                if let job = Job(host: job.host, ids: job.ids) { add(job) }
            }
        }
        if !jobs.isEmpty { schedule() }
    }

    func add(_ job: Job) {
        if !jobs.contains(where: { $0.host == job.host && $0.ids == job.ids }) { jobs.append(job) }
        schedule()
        ask()
    }

    func forgetAll() {
        jobs = []
        timer?.invalidate()
        timer = nil
    }

    private func schedule() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.ask() }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func ask() {
        guard !isAsking, !jobs.isEmpty else { return }
        isAsking = true
        let jobs = jobs, program = program
        DispatchQueue.global(qos: .utility).async {
            let answers = jobs.map { Slurm.check($0, program) }
            DispatchQueue.main.async {
                self.isAsking = false
                for (job, answer) in zip(jobs, answers) { self.take(answer, for: job) }
                if self.jobs.isEmpty { self.forgetAll() }
            }
        }
    }

    private func take(_ answer: Answer, for job: Job) {
        // It may have been cancelled in the meantime.
        guard let i = jobs.firstIndex(of: job) else { return }
        let time = Notice.duration(Date().timeIntervalSince(job.since))
        switch answer {
        case .waiting: jobs[i].failures = 0
        case .queue(let ids):
            jobs[i].ids = ids.prefix(100).joined(separator: ",")
            if ids.isEmpty {
                jobs.remove(at: i)
                onNotice?(Notice(text: Strings.text("notice.noJobs"), detail: job.host, isFailure: true))
            }
        case .ended(let isFailure, let states):
            jobs.remove(at: i)
            let count = job.ids.components(separatedBy: ",").count
            let name = count == 1 ? "\(job.host) \u{00B7} \(job.ids)" : "\(job.host) \u{00B7} \(count)"
            // Not every cluster tells how a job ended.
            let text = isFailure ? "notice.jobFailed" : states.isEmpty ? "notice.jobEnded" : "notice.jobDone"
            onNotice?(Notice(text: String(format: Strings.text(text), time),
                             detail: isFailure ? "\(name) \u{00B7} \(states)" : name, isFailure: isFailure))
        case .noSlurm:
            jobs.remove(at: i)
            onNotice?(Notice(text: Strings.text("notice.noSlurm"), detail: job.host, isFailure: true))
        case .unreachable:
            // Networks come and go, so this only gives up after a while. At the start it tells at once.
            jobs[i].failures += 1
            guard job.ids.isEmpty || jobs[i].failures >= 60 || Date().timeIntervalSince(job.since) < 50 else { return }
            jobs.remove(at: i)
            onNotice?(Notice(text: Strings.text("notice.unreachable"), detail: job.host, isFailure: true))
        }
    }

    static func command(for job: Job) -> String {
        let start = "echo LOOP; command -v squeue >/dev/null || { echo NOSLURM; exit 0; }; "
        guard !job.ids.isEmpty else { return start + "squeue -h -u \"$USER\" -o %A" }
        return start + "squeue -h -j \(job.ids) -o %T 2>/dev/null; echo ENDED; sacct -n -X -P -j \(job.ids) -o State 2>/dev/null; true"
    }

    static func check(_ job: Job, _ program: String) -> Answer {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: program)
        // Never asks for a password, and never changes the list of known hosts.
        process.arguments = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=15", "-o", "StrictHostKeyChecking=yes", "--", job.host,
                             "bash -lc '\(command(for: job))'"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return .unreachable }
        DispatchQueue.global().asyncAfter(deadline: .now() + 40) { if process.isRunning { process.terminate() } }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return read(text, hasIDs: !job.ids.isEmpty)
    }

    static func read(_ text: String, hasIDs: Bool) -> Answer {
        // Login scripts may print a greeting first.
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let start = lines.lastIndex(of: "LOOP") else { return .unreachable }
        let rest = lines[(start + 1)...].filter { !$0.isEmpty }
        if rest.first == "NOSLURM" { return .noSlurm }
        guard hasIDs else {
            var ids: [String] = []
            for id in rest where id.allSatisfy(\.isNumber) && !ids.contains(id) { ids.append(id) }
            return .queue(ids)
        }
        guard let end = rest.firstIndex(of: "ENDED") else { return .unreachable }
        if end > rest.startIndex { return .waiting }
        // "CANCELLED by 1000" and the like.
        let states = rest[(end + 1)...].compactMap { $0.components(separatedBy: " ").first }
        // The accounting may lag behind the queue.
        if states.contains(where: { ["RUNNING", "PENDING", "COMPLETING", "REQUEUED", "SUSPENDED"].contains($0) }) { return .waiting }
        let bad = states.filter { $0 != "COMPLETED" }
        return .ended(isFailure: !bad.isEmpty, states: Array(Set(bad.isEmpty ? states : bad)).sorted().prefix(3).map { String($0.prefix(20)) }.joined(separator: ", "))
    }
}
