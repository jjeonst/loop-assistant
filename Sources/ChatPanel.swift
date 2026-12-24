import AppKit

/// A text field under the drawing, with the answer below it. Once the line has settled, the
/// dark card behind the text grows upward and takes in the drawing too.
final class ChatPanel: NSObject, NSTextFieldDelegate {
    var onSubmit: ((String) -> Void)?
    var onCancel: (() -> Void)?

    /// Free space the stage should leave under the drawing.
    static let room: CGFloat = 230

    private static let width: CGFloat = 360, inputHeight: CGFloat = 40
    private let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
    private let field = NSTextField(), scroll = NSScrollView(), text = NSTextView()
    private let card = CALayer()
    private var isEmbracing = false
    private let yes = ChoiceButton(), no = ChoiceButton()
    private var choice: ((Bool) -> Void)?
    private var scene = NSRect.zero, area = NSRect.zero

    var isOpen: Bool { panel.isVisible }

    override init() {
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Just below the drawing.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.appearance = NSAppearance(named: .darkAqua)

        let view = NSView()
        view.wantsLayer = true
        card.backgroundColor = NSColor(white: 0.07, alpha: 0.88).cgColor
        card.borderColor = NSColor(white: 1, alpha: 0.12).cgColor
        card.borderWidth = 1
        card.cornerRadius = 14
        view.layer?.addSublayer(card)
        panel.contentView = view

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.textColor = .white
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderString = Strings.text("chat.placeholder")
        field.delegate = self
        view.addSubview(field)

        text.isEditable = false
        text.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        text.drawsBackground = false
        text.textContainerInset = .zero
        text.textContainer?.lineFragmentPadding = 0
        text.autoresizingMask = .width
        scroll.documentView = text
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        view.addSubview(scroll)
        for button in [yes, no] {
            button.bezelStyle = .rounded
            button.controlSize = .regular
            button.target = self
            button.action = #selector(chosen)
            button.isHidden = true
            view.addSubview(button)
        }
        // The buttons work without taking the keyboard away from the app in front.
        panel.becomesKeyOnlyIfNeeded = true
    }

    var frame: NSRect { panel.frame }
    /// A question with buttons is open.
    var isAsking: Bool { choice != nil }

    /// Asks before something is done. Any other text, or closing the chat, means no answer.
    func confirm(question: String?, _ text: String, yes yesTitle: String, completion: @escaping (Bool) -> Void) {
        yes.title = yesTitle
        no.title = Strings.text("use.no")
        show(question: question, answer: text)
        choice = completion
        layout()
    }

    @objc private func chosen(_ sender: NSButton) {
        guard let choice else { return }
        self.choice = nil
        layout()
        choice(sender === yes)
    }

    /// Gives the keyboard back to the app in front but stays visible.
    func release() {
        guard panel.isVisible, panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    func open() {
        field.stringValue = ""
        isEmbracing = false
        show(question: nil, answer: nil)
        focus()
    }

    func close() {
        choice = nil
        panel.orderOut(nil)
    }

    /// Grows the card around the drawing.
    func embrace(animated: Bool) {
        guard isOpen, !isEmbracing else { return }
        isEmbracing = true
        layout(growing: animated)
    }

    func focus() {
        panel.makeKeyAndOrderFront(nil)
        if field.currentEditor() == nil { panel.makeFirstResponder(field) }
    }

    /// Keeps the panel under the drawing.
    func follow(_ scene: NSRect, in area: NSRect) {
        guard scene != self.scene || area != self.area else { return }
        self.scene = scene
        self.area = area
        layout()
    }

    func show(question: String?, answer: String?, sources: [URL] = []) {
        choice = nil
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        let content = NSMutableAttributedString()
        if let question {
            content.append(NSAttributedString(string: question, attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(white: 1, alpha: 0.6), .paragraphStyle: style]))
        }
        if let answer {
            content.append(NSAttributedString(string: (question == nil ? "" : "\n") + answer, attributes: [
                .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.white, .paragraphStyle: style]))
        }
        for (i, url) in sources.enumerated() {
            // The real address, so a link cannot pretend to lead somewhere else.
            let host = (url.host ?? "").replacingOccurrences(of: "www.", with: "", options: .anchored)
            content.append(NSAttributedString(string: i == 0 ? "\n" : "    ", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
            content.append(NSAttributedString(string: host, attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(white: 1, alpha: 0.7), .link: url,
                .underlineStyle: NSUnderlineStyle.single.rawValue, .paragraphStyle: style]))
        }
        text.textStorage?.setAttributedString(content)
        layout()
    }

    private func layout(growing: Bool = false) {
        // Wide drawings, such as long numbers, widen the card.
        let width = max(Self.width, scene.width + 32), inner = width - 28
        // The scroll bar may take 17 points, so the text stays clear of it.
        let line = inner - 6
        var answer: CGFloat = 0
        if let manager = text.layoutManager, let container = text.textContainer, text.textStorage?.length ?? 0 > 0 {
            container.containerSize = NSSize(width: line, height: .greatestFiniteMagnitude)
            manager.ensureLayout(for: container)
            let room = scene.minY - 10 - area.minY - Self.inputHeight - 24
            answer = min(ceil(manager.usedRect(for: container).height), max(room, 60))
        }
        let buttons: CGFloat = choice == nil ? 0 : 38
        let height = Self.inputHeight + (answer > 0 ? answer + 14 : 0) + buttons
        // The window always reaches around the drawing. Its clear part lets clicks through.
        let full = height + 10 + scene.height + 8
        let x = min(max(scene.midX - width / 2, area.minX + 8), area.maxX - width - 8)
        panel.setFrame(NSRect(x: x.rounded(), y: (scene.minY - 10 - height).rounded(), width: width, height: full),
                       display: true)
        CATransaction.begin()
        if growing {
            CATransaction.setAnimationDuration(0.45)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else { CATransaction.setDisableActions(true) }
        card.frame = CGRect(x: 0, y: 0, width: width, height: isEmbracing ? full : height)
        CATransaction.commit()
        field.frame = NSRect(x: 14, y: height - 30, width: inner, height: 20)
        yes.isHidden = choice == nil
        no.isHidden = choice == nil
        no.frame = NSRect(x: 12, y: 10, width: (inner - 6) / 2, height: 28)
        yes.frame = NSRect(x: 20 + (inner - 6) / 2, y: 10, width: (inner - 6) / 2, height: 28)
        scroll.frame = NSRect(x: 14, y: 14 + buttons, width: inner + 12, height: answer)
        scroll.isHidden = answer == 0
        text.frame.size.width = line
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) { onCancel?(); return true }
        guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
        let question = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !question.isEmpty { onSubmit?(question) }
        return true
    }

    func clearInput() { field.stringValue = "" }

    /// Development only.
    func writeImage(to url: URL) {
        guard panel.isVisible, let view = panel.contentView,
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: url)
    }
}

private final class ChoiceButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { false }
}

/// A borderless panel that accepts typing without bringing Loop to the front.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
