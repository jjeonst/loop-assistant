import Foundation

struct Stopwatch {
    private var banked: TimeInterval = 0
    private var started: Date? = Date()

    var isRunning: Bool { started != nil }
    var elapsed: TimeInterval { banked + (started.map { Date().timeIntervalSince($0) } ?? 0) }
    var text: String { String(format: "%02d:%02d", Int(elapsed) / 60, Int(elapsed) % 60) }

    mutating func toggle() {
        if isRunning { banked = elapsed; started = nil } else { started = Date() }
    }
}
