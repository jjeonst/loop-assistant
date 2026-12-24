import AppKit

final class AssistantPanel: NSPanel {
    let circle = RuneCircleView(frame: NSRect(x: 30, y: 92, width: 260, height: 260))
    private let headline = NSTextField(labelWithString: Strings.text("greeting"))
    private let detail = NSTextField(labelWithString: Strings.text("subtitle"))

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 320, height: 376),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .transient]

        let background = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 376))
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor(srgbRed: 0.07, green: 0.03, blue: 0.04, alpha: 0.96).cgColor
        background.layer?.cornerRadius = 18
        background.layer?.borderWidth = 1
        background.layer?.borderColor = NSColor(srgbRed: 0.8, green: 0.15, blue: 0.15, alpha: 0.45).cgColor
        contentView = background

        headline.font = .systemFont(ofSize: 16, weight: .semibold)
        headline.textColor = .white
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = NSColor(white: 1, alpha: 0.65)
        headline.frame = NSRect(x: 16, y: 52, width: 288, height: 22)
        detail.frame = NSRect(x: 16, y: 28, width: 288, height: 18)
        for label in [headline, detail] { label.alignment = .center }
        background.addSubview(circle)
        background.addSubview(headline)
        background.addSubview(detail)
    }

    func show(_ reason: PauseReason?) {
        detail.stringValue = Strings.text(reason.map { "paused.\($0.rawValue)" } ?? "subtitle")
        circle.isAnimating = isVisible && reason == nil
    }
}
