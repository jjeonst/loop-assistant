import Foundation

/// UI text. English defaults live here; an optional bundled `strings.json`
/// (built from the untracked `local/strings.json`) overrides them.
enum Strings {
    private static let defaults = [
        "greeting": "Ready.",
        "subtitle": "Chat arrives in the next version.",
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
