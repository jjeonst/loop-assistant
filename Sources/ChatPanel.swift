import AppKit

/// A text field under the drawing, with the answer below it.
final class ChatPanel: NSObject, NSTextFieldDelegate {
    var onSubmit: ((String) -> Void)?
    var onCancel: (() -> Void)?

    /// Free space the stage should leave under the drawing.
    static let room: CGFloat = 230

    private static let width: CGFloat = 360, inputHeight: CGFloat = 40
    private let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
    private let field = NSTextField(), scroll = NSScrollView(), text = NSTextView()
    private var scene = NSRect.zero, area = NSRect.zero

    var isOpen: Bool { panel.isVisible }

    override init() {
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.appearance = NSAppearance(named: .darkAqua)

        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(white: 0.08, alpha: 0.86).cgColor
        view.layer?.cornerRadius = 12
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
        text.drawsBackground = false
        text.textContainerInset = .zero
        text.textContainer?.lineFragmentPadding = 0
        text.autoresizingMask = .width
        scroll.documentView = text
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        view.addSubview(scroll)
    }

    func open() {
        field.stringValue = ""
        show(question: nil, answer: nil)
        focus()
    }

    func close() { panel.orderOut(nil) }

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

    func show(question: String?, answer: String?) {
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
        text.textStorage?.setAttributedString(content)
        layout()
    }

    private func layout() {
        let width = Self.width, inner = width - 28
        // The scroll bar may take 17 points, so the text stays clear of it.
        let line = inner - 6
        var answer: CGFloat = 0
        if let manager = text.layoutManager, let container = text.textContainer, text.textStorage?.length ?? 0 > 0 {
            container.containerSize = NSSize(width: line, height: .greatestFiniteMagnitude)
            manager.ensureLayout(for: container)
            let room = scene.minY - 10 - area.minY - Self.inputHeight - 24
            answer = min(ceil(manager.usedRect(for: container).height), max(room, 60))
        }
        let height = Self.inputHeight + (answer > 0 ? answer + 14 : 0)
        let x = min(max(scene.midX - width / 2, area.minX + 8), area.maxX - width - 8)
        panel.setFrame(NSRect(x: x.rounded(), y: (scene.minY - 10 - height).rounded(), width: width, height: height),
                       display: true)
        field.frame = NSRect(x: 14, y: height - 30, width: inner, height: 20)
        scroll.frame = NSRect(x: 14, y: 14, width: inner + 12, height: answer)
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

/// A borderless panel that accepts typing without bringing Loop to the front.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
