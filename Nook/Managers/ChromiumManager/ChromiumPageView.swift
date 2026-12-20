// Licensed under GPL-3.0. See LICENSE.
//
// Shows a Chromium page in a tab: the helper's compositor layer, hosted by context id (after Yab's
// YabCore/tests/layer_host.mm, Apache-2.0: flipped parent, anchor at zero, zero bounds), with input sent back.

import AppKit
import NookUI

final class ChromiumPageView: NSView {
    weak var page: ChromiumTabPage?
    private let stage = CALayer()
    private var host: CALayer?
    private var sentSize = CGSize.zero
    /// What Chromium's own bars take above the page; not shown.
    var bars: CGFloat = 0 {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            host?.position.y = -bars
            CATransaction.commit()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        stage.isGeometryFlipped = true
        stage.masksToBounds = true
        layer?.addSublayer(stage)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shows the page drawn in the helper's context; 0 shows nothing.
    func show(context: UInt32) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host?.removeFromSuperlayer()
        host = nil
        // A private Core Animation class: the documented way would copy every frame across instead.
        if context != 0, let kind = NSClassFromString("CALayerHost") as? CALayer.Type {
            let layer = kind.init()
            layer.setValue(context, forKey: "contextId")
            layer.anchorPoint = .zero
            layer.position = CGPoint(x: 0, y: -bars)
            stage.addSublayer(layer)
            host = layer
        }
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.frame = bounds
        CATransaction.commit()
        place()
        guard bounds.size != sentSize, bounds.width >= 1, bounds.height >= 1 else { return }
        sentSize = bounds.size
        page?.send("resize", ["width": Int(bounds.width), "height": Int(bounds.height)])
    }

    private var watched: [NSObjectProtocol] = []

    /// A right-click menu at the pointer (`x`, `y` from the page's top left), drawn as Vega's.
    func show(_ menu: NSMenu, x: Double, y: Double) {
        let point = NSPoint(x: x, y: bounds.height - y)
        guard VegaAppKitMenu.isUsed, let window else { return _ = menu.popUp(positioning: nil, at: point, in: self) }
        VegaAppKitMenu.show(menu, over: self, at: window.convertPoint(toScreen: convert(point, to: nil)))
    }

    /// Chromium's own rows (a text field's editing ones); `chosen` gets the row's id.
    static func build(_ rows: [[String: Any]], chosen: @escaping (Int) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for row in rows {
            if row["separator"] as? Bool == true { menu.addItem(.separator()); continue }
            let id = row["id"] as? Int ?? -1
            let item = HandlerMenuItem(title: row["label"] as? String ?? "") { _ in chosen(id) }
            item.isEnabled = row["enabled"] as? Bool ?? false
            item.state = row["checked"] as? Bool == true ? .on : .off
            if let rows = row["items"] as? [[String: Any]] { item.submenu = build(rows, chosen: chosen); item.action = nil }
            menu.addItem(item)
        }
        return menu
    }

    /// Puts the helper's hidden window under this view, where Chromium's <select> lists then open.
    func place() {
        guard let window else { return }
        let frame = window.convertToScreen(convert(bounds, to: nil))
        page?.send("place", ["x": frame.minX, "y": frame.minY])
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watched.forEach(NotificationCenter.default.removeObserver)
        watched = window.map { window in
            [NSWindow.didMoveNotification, NSWindow.didChangeOcclusionStateNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { name == NSWindow.didMoveNotification ? self?.place() : self?.sendShown() }
                }
            }
        } ?? []
        place()
        sendShown()
    }

    // MARK: Input, in the page's points from its top left

    override var acceptsFirstResponder: Bool { true }
    /// Whether any of the page is on screen: Chromium rests a page that is not, as Chrome does a background tab.
    private var isShown: Bool { window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor }
    private var sentShown: Bool?
    func sendShown(again: Bool = false) {
        guard again || sentShown != isShown else { return }
        sentShown = isShown
        sendFocus(window?.firstResponder === self)
        page?.send("shown", ["on": isShown])
    }
    /// Only a page on screen holds focus: the helper keeps a focused one "visible" to its site, and AppKit tells a view
    /// taken out of its window nothing.
    private func sendFocus(_ on: Bool) { page?.send("focus", ["on": on && isShown]) }
    override func viewDidHide() { super.viewDidHide(); sendShown() }
    override func viewDidUnhide() { super.viewDidUnhide(); sendShown() }

    override func becomeFirstResponder() -> Bool { sendFocus(true); return true }
    override func resignFirstResponder() -> Bool { sendFocus(false); return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    private func mouse(_ kind: String, _ event: NSEvent, button: Int = 0, extra: [String: Any] = [:]) {
        let point = convert(event.locationInWindow, from: nil)
        page?.send("mouse", extra.merging(["kind": kind, "x": Int(point.x), "y": Int(bounds.height - point.y), "button": button,
                                           "clicks": kind == "down" || kind == "up" ? event.clickCount : 0,  // clickCount raises on moves and wheels
                                           "modifiers": Self.modifiers(event)]) { $1 })
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        caret = convert(event.locationInWindow, from: nil)
        mouse("down", event)
    }
    override func mouseUp(with event: NSEvent) { mouse("up", event) }
    override func rightMouseDown(with event: NSEvent) { window?.makeFirstResponder(self); mouse("down", event, button: 2) }
    override func rightMouseUp(with event: NSEvent) { mouse("up", event, button: 2) }
    override func otherMouseDown(with event: NSEvent) { mouse("down", event, button: 1) }
    override func otherMouseUp(with event: NSEvent) { mouse("up", event, button: 1) }
    override func mouseMoved(with event: NSEvent) { mouse("move", event) }
    override func mouseDragged(with event: NSEvent) { mouse("move", event) }
    override func rightMouseDragged(with event: NSEvent) { mouse("move", event) }
    override func mouseExited(with event: NSEvent) { mouse("leave", event) }

    /// The Mac's own scroll event goes whole, so Chromium scrolls (phases, momentum, a wheel's notches) as in Chrome.
    override func scrollWheel(with event: NSEvent) {
        guard let data = event.cgEvent?.data as Data? else { return }
        mouse("wheel", event, extra: ["event": data.base64EncodedString()])
    }

    // MARK: Keys and input methods

    private var marked: String?
    private var typed = ""
    private var inKeyDown = false
    private var methodTook = false
    private var caret = NSPoint.zero  // shortcut: the input method's list opens at the last click, not the caret; ask the page for it if that matters.

    /// AppKit's text system turns the key into text, an input method's composition or a command; Chromium edits on the raw key.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, let escaped = (page as? ChromiumExtensionPage)?.escaped { return escaped() }
        let composing = marked != nil
        typed = ""; methodTook = false; inKeyDown = true
        interpretKeyEvents([event])
        inKeyDown = false
        if composing || methodTook {
            if !typed.isEmpty { page?.send("text", ["text": typed]) }
            return
        }
        key("down", event, text: event.charactersIgnoringModifiers ?? "")
        // Return types as a character too; the helper drops the other control characters.
        let text = typed.isEmpty ? event.characters ?? "" : typed
        for scalar in text.unicodeScalars where !(0xF700...0xF8FF).contains(scalar.value) { key("char", event, text: String(scalar)) }
    }
    override func keyUp(with event: NSEvent) { key("up", event, text: event.charactersIgnoringModifiers ?? "") }

    private func key(_ kind: String, _ event: NSEvent, text: String) {
        page?.send("key", ["kind": kind, "code": Int(event.keyCode), "text": text, "modifiers": Self.modifiers(event)])
    }

    // The Edit menu, on the page's focused field.
    @objc func undo(_ sender: Any?) { edit("undo") }
    @objc func redo(_ sender: Any?) { edit("redo") }
    @objc func cut(_ sender: Any?) { edit("cut") }
    @objc func copy(_ sender: Any?) { edit("copy") }
    @objc func paste(_ sender: Any?) { edit("paste") }
    @objc func pasteAsPlainText(_ sender: Any?) { edit("pasteAndMatchStyle") }
    @objc func delete(_ sender: Any?) { edit("delete") }
    override func selectAll(_ sender: Any?) { edit("selectAll") }
    private func edit(_ action: String) { page?.send("edit", ["action": action]) }

    /// CEF's event flags (cef_event_flags_t).
    /// CEF's event flags (cef_event_flags_t).
    private static func modifiers(_ event: NSEvent) -> Int {
        let flags = event.modifierFlags
        var value = 0
        if flags.contains(.capsLock) { value |= 1 << 0 }
        if flags.contains(.shift) { value |= 1 << 1 }
        if flags.contains(.control) { value |= 1 << 2 }
        if flags.contains(.option) { value |= 1 << 3 }
        if flags.contains(.command) { value |= 1 << 7 }
        let buttons = NSEvent.pressedMouseButtons
        if buttons & 1 != 0 { value |= 1 << 4 }
        if buttons & 4 != 0 { value |= 1 << 5 }
        if buttons & 2 != 0 { value |= 1 << 6 }
        return value
    }
}

extension ChromiumPageView: NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        if marked != nil { methodTook = true }
        marked = nil
        // Text from a key press goes with its key; from a palette or a finished composition, on its own.
        if inKeyDown { typed += text } else { page?.send("text", ["text": text]) }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        methodTook = true
        marked = text.isEmpty ? nil : text
        page?.send("compose", ["text": text, "start": selectedRange.location, "end": NSMaxRange(selectedRange)])
    }

    func unmarkText() {
        guard let text = marked else { return }
        marked = nil
        page?.send("text", ["text": text])
    }

    // Keys an input method passes on (Return, arrows, Backspace) already went to the page as keys.
    override func doCommand(by selector: Selector) {}

    func hasMarkedText() -> Bool { marked != nil }
    func markedRange() -> NSRange { NSRange(location: marked == nil ? NSNotFound : 0, length: marked?.utf16.count ?? 0) }
    func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(NSRect(x: caret.x, y: caret.y - 20, width: 0, height: 20), to: nil))
    }
}

