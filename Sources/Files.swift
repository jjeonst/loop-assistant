import Foundation

/// Finds files by name, size and date. Only names, sizes and dates are read, never what is inside.
final class Files {
    enum Order: Equatable {
        case list(folder: String?, name: String, by: Sort)
        case show(id: String)
    }

    enum Sort: String { case size, date, name }

    private struct Entry { let url: URL, size: Int, date: Date, isFolder: Bool }
    private var shown: [String: URL] = [:]

    static func order(from fields: [String: String]) -> Order? {
        switch fields["files"] {
        case "list":
            let folder = fields["folder"], name = String((fields["name"] ?? "").prefix(80))
            guard folder.map({ Desk.folders[$0] != nil }) ?? !name.isEmpty else { return nil }
            return .list(folder: folder, name: name, by: fields["by"].flatMap(Sort.init) ?? .date)
        case "show": return fields["id"].map { .show(id: $0) }
        default: return nil
        }
    }

    func url(for id: String) -> URL? { shown[id] }

    /// The first 40 as text for Claude. Reading a folder for the first time can wait for the user's permission.
    func list(folder: String?, name: String, by sort: Sort, completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let root = folder.flatMap { Desk.folders[$0] }.flatMap { FileManager.default.urls(for: $0, in: .userDomainMask).first }
            var isReadable = true
            let urls: [URL]
            if name.isEmpty, let root {
                let found = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                isReadable = found != nil
                urls = found ?? []
            } else { urls = Files.search(name, in: root ?? FileManager.default.homeDirectoryForCurrentUser) }
            var entries = urls.compactMap(Files.entry)
            switch sort {
            case .size: entries.sort { $0.size > $1.size }
            case .date: entries.sort { $0.date > $1.date }
            case .name: entries.sort { $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }
            }
            let files = entries.filter { !$0.isFolder }.count
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            DispatchQueue.main.async {
                guard isReadable else { return completion("macOS does not let Loop read this folder.") }
                var lines = ["\(files) files and \(entries.count - files) folders in all, sorted by \(sort.rawValue):"]
                for entry in entries.prefix(40) {
                    let id = "f\(self.shown.count + 1)"
                    self.shown[id] = entry.url
                    let size = entry.isFolder ? "folder" : ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file)
                    let place = entry.url.deletingLastPathComponent().path.replacingOccurrences(of: home, with: "~")
                    lines.append("\(id) \"\(entry.url.lastPathComponent)\" \(size), \(Files.dates.string(from: entry.date))\(name.isEmpty ? "" : ", in \(place)")")
                }
                completion(lines.joined(separator: "\n"))
            }
        }
    }

    private static let dates: DateFormatter = {
        let form = DateFormatter()
        form.locale = Locale(identifier: "en_US_POSIX")
        form.dateFormat = "yyyy-MM-dd HH:mm"
        return form
    }()

    private static func entry(_ url: URL) -> Entry? {
        guard let facts = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .addedToDirectoryDateKey, .isDirectoryKey]) else { return nil }
        return Entry(url: url, size: facts.fileSize ?? 0, date: facts.addedToDirectoryDate ?? facts.contentModificationDate ?? .distantPast,
                     isFolder: facts.isDirectory ?? false)
    }

    /// Asks Spotlight, which already knows every name.
    private static func search(_ name: String, in root: URL) -> [URL] {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-onlyin", root.path, "-name", name]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let library = FileManager.default.homeDirectoryForCurrentUser.path + "/Library/"
        return String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
            .filter { !$0.isEmpty && !($0.hasPrefix(library) && !$0.hasPrefix(library + "Mobile Documents/")) && !$0.contains("/.") }
            .prefix(500).map { URL(fileURLWithPath: $0) }
    }
}
