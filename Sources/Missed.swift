import Foundation

/// Requests Loop could not fulfil, one per line, kept only on this Mac so they can be fixed later.
enum Missed {
    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/io.github.jjeonst.loop-assistant/missed-requests.txt")

    private static var lines: [String] {
        ((try? String(contentsOf: file, encoding: .utf8)) ?? "").components(separatedBy: "\n").filter { !$0.isEmpty }
    }

    static var isEmpty: Bool { lines.isEmpty }

    static func add(_ request: String, _ reason: String) {
        func short(_ text: String) -> String {
            String(text.components(separatedBy: .newlines).joined(separator: " ").prefix(240))
        }
        let time = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
        let all = (lines + ["\(time) | \(short(request)) | \(short(reason))"]).suffix(100)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (all.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    static func clear() { try? FileManager.default.removeItem(at: file) }
}
