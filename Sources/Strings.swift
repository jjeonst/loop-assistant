import Foundation

/// UI text. English defaults live here; an optional bundled `strings.json`
/// (built from the untracked `local/strings.json`) overrides them.
enum Strings {
    private static let defaults = [
        "greeting": "Ready.",
        "subtitle": "Chat arrives in the next version.",
        "paused.manual": "Paused.",
        "paused.heat": "Paused: the Mac is hot.",
        "paused.cpu": "Paused: high CPU load.",
        "paused.power": "Paused: Low Power Mode.",
        "paused.game": "Paused: full-screen app or game.",
        "menu.pause": "Pause animation",
        "menu.quit": "Quit DK",
    ]

    private static let overrides: [String: String] = {
        guard let url = Bundle.main.url(forResource: "strings", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return table
    }()

    static func text(_ key: String) -> String {
        overrides[key] ?? defaults[key] ?? key
    }
}
