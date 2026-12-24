import AppKit

/// A few short sounds, made for Loop. Never during a game, and the menu can turn them off.
enum Sounds: String {
    case appear, `catch`, timer, failed
    /// Its burst comes after 0.6 seconds, like the one in the drawing.
    case firework

    static var isOn: Bool {
        get { !UserDefaults.standard.bool(forKey: "isSilent") }
        set { UserDefaults.standard.set(!newValue, forKey: "isSilent") }
    }

    private static var loaded: [String: NSSound] = [:]

    func play() {
        guard Sounds.isOn else { return }
        if Sounds.loaded[rawValue] == nil, let url = Bundle.main.url(forResource: rawValue, withExtension: "wav") {
            Sounds.loaded[rawValue] = NSSound(contentsOf: url, byReference: true)
        }
        guard let sound = Sounds.loaded[rawValue] else { return }
        sound.stop()
        let isPlaying = sound.play()
        if CommandLine.arguments.contains("--trace") { FileHandle.standardError.write(Data("SOUND \(rawValue) \(isPlaying)\n".utf8)) }
    }
}
