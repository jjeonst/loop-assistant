import AppKit

enum PauseReason: String {
    case manual, heat, cpu, power, game
}

/// Decides when the animation should back off. Heat, power and app switches arrive
/// as notifications; CPU load is polled only while Loop is visible.
final class LoadMonitor {
    var onChange: ((PauseReason?) -> Void)?
    var isManuallyPaused = false { didSet { evaluate() } }
    private(set) var reason: PauseReason?

    private var timer: Timer?
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var highSamples = 0
    private var cpuIsHigh = false

    init() {
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(changed),
                           name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(changed), name: .NSProcessInfoPowerStateDidChange, object: nil)
        workspace.addObserver(self, selector: #selector(changed),
                              name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(changed),
                              name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    func startPolling() {
        stopPolling()
        lastTicks = nil
        highSamples = 0
        cpuIsHigh = false
        sampleCPU()
        evaluate()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            self?.sampleCPU()
            self?.evaluate()
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    // Some of these notifications are posted from background threads.
    @objc private func changed() {
        DispatchQueue.main.async { [weak self] in self?.evaluate() }
    }

    private func evaluate() {
        let info = ProcessInfo.processInfo
        let next: PauseReason?
        if isManuallyPaused { next = .manual }
        else if gameOrFullScreen() { next = .game }
        else if info.thermalState == .serious || info.thermalState == .critical { next = .heat }
        else if info.isLowPowerModeEnabled { next = .power }
        else if cpuIsHigh { next = .cpu }
        else { next = nil }
        guard next != reason else { return }
        reason = next
        onChange?(next)
    }

    private func gameOrFullScreen() -> Bool {
        if let app = NSWorkspace.shared.frontmostApplication {
            if app.bundleIdentifier?.lowercased().hasPrefix("com.riotgames.") == true { return true }
            if let url = app.bundleURL,
               let category = Bundle(url: url)?.infoDictionary?["LSApplicationCategoryType"] as? String,
               category.hasSuffix("games") { return true }
        }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        let screens = NSScreen.screens.map(\.frame.size)
        return windows.contains { window in
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return screens.contains(rect.size)
        }
    }

    /// High after two samples above 85%, normal again below 60%.
    private func sampleCPU() {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let status = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return }
        let ticks = load.cpu_ticks
        let busy = UInt64(ticks.0) + UInt64(ticks.1) + UInt64(ticks.3)
        let total = busy + UInt64(ticks.2)
        defer { lastTicks = (busy, total) }
        guard let last = lastTicks, total > last.total, busy >= last.busy else { return }
        let usage = Double(busy - last.busy) / Double(total - last.total)
        highSamples = usage > 0.85 ? highSamples + 1 : 0
        if highSamples >= 2 { cpuIsHigh = true } else if usage < 0.60 { cpuIsHigh = false }
    }
}
