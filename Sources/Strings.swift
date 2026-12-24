import Foundation

/// UI text. English defaults live here; an optional bundled `strings.json`
/// (built from the untracked `local/strings.json`) overrides them.
enum Strings {
    private static let defaults = [
        "chat.placeholder": "What can I do for you?",
        "screen.failed": "It could not be opened or found. Tell the user.",
        "screen.unread": "The app is open, but its contents could not be read. Tell the user it is on screen.",
        "chat.searching": "Searching the web...",
        "chat.notInstalled": "Chat needs the Claude Code CLI, which I could not find on this Mac.",
        "chat.signedOut": "Claude is not signed in. Run claude auth login once in Terminal, then ask again.",
        "chat.limit": "Your Claude usage limit is reached for now. Please try again later.",
        "chat.unsafe": "Claude started with tools enabled, so I stopped it to be safe.",
        "chat.other": "I could not get an answer. Check the internet connection and try again.",
        "menu.chat": "Chat",
        "found.title": "Here is the file.",
        "found.none": "I could not find a file.",
        "found.noneDetail": "Downloads is empty or access is off.",
        "menu.latest": "Show latest download",
        "menu.stopwatch": "Stopwatch",
        "menu.endStopwatch": "End stopwatch",
        "menu.theme": "Choose theme",
        "theme.miami": "Miami Sunset",
        "theme.seattle": "Seattle Winter",
        "theme.sandiego": "San Diego Coast",
        "theme.newyork": "New York Night",
        "theme.buffalo": "Buffalo Blue and Red",
        "theme.sanfrancisco": "San Francisco Fog",
        "theme.canyon": "Grand Canyon",
        "theme.vegas": "Las Vegas Neon",
        "theme.losangeles": "Los Angeles Palms",
        "theme.neworleans": "New Orleans Jazz",
        "theme.arizona": "Arizona Desert",
        "theme.texas": "Texas Cowboy",
        "theme.yosemite": "Yosemite Sequoia",
        "theme.detroit": "Detroit Motors",
        "theme.alaska": "Alaska Aurora",
        "menu.accessibility": "Allow pointing at exact files...",
        "menu.pause": "Pause animation",
        "menu.quit": "Quit Loop",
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
