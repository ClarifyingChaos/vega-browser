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
        registerForDraggedTypes(Self.dragTypes)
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
        if bounds.size != sentSize, bounds.width >= 1, bounds.height >= 1 {
            sentSize = bounds.size
            page?.send("resize", ["width": Int(bounds.width), "height": Int(bounds.height)])
        }
        place()  // Last: a resize keeps the window's top, not its origin.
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
            [NSWindow.didMoveNotification, NSWindow.didChangeOcclusionStateNotification, NSWindow.didResignKeyNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        switch name {
                        case NSWindow.didMoveNotification: self?.place()
                        case NSWindow.didResignKeyNotification: self?.freePointer(); self?.releaseModifiers()
                        default: self?.sendShown()
                        }
                    }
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
        if !isShown { freePointer() }
        sendFocus(window?.firstResponder === self)
        page?.send("shown", ["on": isShown])
        if isShown { page?.session?.resampleBackgroundColor() }  // Not read while it is hidden.
        Task { [page] in await page?.shareCookies() }  // The same site may be open in WebKit, where the person comes from or goes.
    }
    /// Only a page on screen holds focus: the helper keeps a focused one "visible" to its site, and AppKit tells a view
    /// taken out of its window nothing.
    private func sendFocus(_ on: Bool) {
        if !(on && isShown) { releaseModifiers() }
        page?.send("focus", ["on": on && isShown])
    }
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

    /// The page holds the pointer (a remote desktop, a game): it stays put and out of sight, and only its motion counts.
    var holdsPointer = false {
        didSet {
            guard holdsPointer != oldValue else { return }
            CGAssociateMouseAndMouseCursorPosition(holdsPointer ? 0 : 1)
            holdsPointer ? NSCursor.hide() : NSCursor.unhide()
        }
    }
    /// Escape, another app or another tab always gives the pointer back.
    private func freePointer() {
        guard holdsPointer else { return }
        holdsPointer = false
        page?.send("unlockPointer")
    }

    private func mouse(_ kind: String, _ event: NSEvent, button: Int = 0, extra: [String: Any] = [:]) {
        releaseModifiers(except: event.modifierFlags)
        var extra = extra
        if holdsPointer, kind != "wheel", let data = event.cgEvent?.data as Data? { extra["event"] = data.base64EncodedString() }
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
    override func otherMouseDown(with event: NSEvent) { mouse("down", event, button: Self.otherButton(event)) }
    override func otherMouseUp(with event: NSEvent) { mouse("up", event, button: Self.otherButton(event)) }
    override func otherMouseDragged(with event: NSEvent) { mouse("move", event) }
    /// AppKit counts the middle button as 2, Chromium as 1; a mouse's Back (3) and Forward (4) are the same in both.
    private static func otherButton(_ event: NSEvent) -> Int { event.buttonNumber == 2 ? 1 : event.buttonNumber }
    override func mouseMoved(with event: NSEvent) { mouse("move", event) }
    override func mouseDragged(with event: NSEvent) { mouse("move", event) }
    override func rightMouseDragged(with event: NSEvent) { mouse("move", event) }
    override func mouseExited(with event: NSEvent) { mouse("leave", event) }

    /// The Mac's own scroll event goes whole, so Chromium scrolls (phases, momentum, a wheel's notches) as in Chrome.
    override func scrollWheel(with event: NSEvent) {
        if event.type == .scrollWheel, swiped(event) { return }
        guard let data = event.cgEvent?.data as Data? else { return }
        mouse("wheel", event, extra: ["event": data.base64EncodedString()])
    }
    override func magnify(with event: NSEvent) { scrollWheel(with: event) }  // A pinch goes the same way.
    override func smartMagnify(with event: NSEvent) { scrollWheel(with: event) }

    // MARK: Swipe Back and Forward (a trackpad's two fingers, a Magic Mouse's one), which come as sideways scrolls.

    private enum Swipe { case none, asked, left(toRight: Bool) }
    private var swipe = Swipe.none
    /// Puts the page back a second after a swipe, if the next page has not by then.
    private var settling: Task<Void, Never>?

    /// The page's word on the gesture under way; only its first counts, so a carousel reaching its end goes nowhere.
    func swipeAnswered(contentMovesRight toRight: Bool, free: Bool) {
        guard case .asked = swipe else { return }
        let back = toRight == (userInterfaceLayoutDirection != .rightToLeft)
        swipe = free && (back ? page?.session?.canGoBackOrReturn : page?.session?.canGoForward) == true ? .left(toRight: toRight) : .none
    }

    /// Whether Vega took this scroll. AppKit then follows the fingers to the end, so Chromium is told its scroll ended.
    private func swiped(_ event: NSEvent) -> Bool {
        if event.phase == .began { swipe = NSEvent.isSwipeTrackingFromScrollEventsEnabled && event.hasPreciseScrollingDeltas ? .asked : .none }
        if event.phase.isDisjoint(with: [.began, .changed]) { swipe = .none }
        guard case .left(let toRight) = swipe, event.phase == .changed else { return false }
        swipe = .none
        if let end = event.cgEvent?.copy() {
            end.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(CGScrollPhase.ended.rawValue))
            if let end = NSEvent(cgEvent: end) { scrollWheel(with: end) }
        }
        settling?.cancel()  // Of the swipe before: this one moves the page now.
        event.trackSwipe(of: self, toRight: toRight) { [weak self] finished in
            guard let self else { return }
            guard finished, let session = page?.session else { return swipeSettled() }
            if toRight == (userInterfaceLayoutDirection != .rightToLeft) { session.goBack() } else { session.goForward() }
            // The page left stays aside until the next one is there, a second at most.
            settling = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { self?.swipeSettled() }
            }
        }
        return true
    }
    func swipeSettled() { layer?.setAffineTransform(.identity) }
    /// Three fingers, or a Magic Mouse's two.
    override func swipe(with event: NSEvent) {
        if event.deltaX > 0 { page?.session?.goBack() } else if event.deltaX < 0 { page?.session?.goForward() }
    }

    // MARK: Drag and drop. Chromium answers a drag over the page, and gives what one started on it carries.

    /// What Chrome's own page view accepts.
    private static let dragTypes: [NSPasteboard.PasteboardType] = [.fileURL, .html, .rtf, .string, .URL] + ["org.chromium.chromium-initiated-drag", "org.chromium.web-custom-data",
        "dyn.ah62d4rv4gu8zs3pcnzme2641rf4guzdmsv0gn64uqm10c6xenv61a3k"].map { NSPasteboard.PasteboardType($0) }
    private static let promisedFile = NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-url")
    /// Chromium's last answer; AppKit asks again while the pointer rests.
    var dragAnswer: NSDragOperation = []
    private var dragOperations: NSDragOperation = []
    private var dragBoard = NSPasteboard.Name("")

    private func drag(_ phase: String, _ info: NSDraggingInfo) {
        let point = convert(info.draggingLocation, from: nil)
        page?.send("drag", ["phase": phase, "x": point.x, "y": bounds.height - point.y, "operations": info.draggingSourceOperationMask.rawValue])
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragAnswer = []
        drag("enter", sender)
        return dragAnswer
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        drag("over", sender)
        return dragAnswer.intersection(sender.draggingSourceOperationMask)
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { if let sender { drag("leave", sender) } }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        window?.makeFirstResponder(self)
        if sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { page?.session?.holdsChosenFiles = true }
        drag("drop", sender)
        return true
    }

    /// Carries on a drag the page started, with its own picture and data.
    func beginDrag(_ m: [String: Any]) {
        dragBoard = NSPasteboard.Name(m["board"] as? String ?? "")
        dragOperations = NSDragOperation(rawValue: m["operations"] as? UInt ?? 0)
        let items = (NSPasteboard(name: dragBoard).pasteboardItems ?? []).map { from in
            let item = NSPasteboardItem()
            for type in from.types where type != Self.promisedFile { if let data = from.data(forType: type) { item.setData(data, forType: type) } }
            if from.types.contains(Self.promisedFile) { item.setDataProvider(self, forTypes: [Self.promisedFile]) }
            return item
        }
        // The button may be up again by now.
        guard let window, !items.isEmpty, NSEvent.pressedMouseButtons & 1 != 0,
              let event = NSEvent.mouseEvent(with: .leftMouseDragged, location: window.mouseLocationOutsideOfEventStream, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                             eventNumber: 0, clickCount: 1, pressure: 1) else { return endDrag(at: NSEvent.mouseLocation, []) }
        let pointer = convert(event.locationInWindow, from: nil)
        let frame = NSRect(x: pointer.x + (m["x"] as? CGFloat ?? 0), y: pointer.y + (m["y"] as? CGFloat ?? 0),
                           width: max(1, m["width"] as? CGFloat ?? 0), height: max(1, m["height"] as? CGFloat ?? 0))
        let picture = Data(base64Encoded: m["picture"] as? String ?? "").flatMap(NSImage.init(data:))
        beginDraggingSession(with: items.map {
            let item = NSDraggingItem(pasteboardWriter: $0)
            item.setDraggingFrame(frame, contents: picture)
            return item
        }, event: event, source: self)
    }
    private func endDrag(at point: NSPoint, _ operation: NSDragOperation) {
        page?.send("drag", ["phase": "end", "x": point.x, "y": point.y, "operations": operation.rawValue])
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
        if event.keyCode == 53, holdsPointer { return freePointer() }
        if event.keyCode == 53, page?.isFullScreen == true { page?.send("exitFullscreen") }
        releaseModifiers(except: event.modifierFlags)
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

    /// Shift and its like are keys too: a page that passes keys on, as Remote Desktop does, needs their own press and release.
    private static let modifierKeys: [UInt16: NSEvent.ModifierFlags] = [
        56: .shift, 60: .shift, 59: .control, 62: .control, 58: .option, 61: .option, 55: .command, 54: .command, 57: .capsLock]
    private var heldModifiers: Set<UInt16> = []
    override func flagsChanged(with event: NSEvent) {
        guard let flag = Self.modifierKeys[event.keyCode] else { return }
        let down = event.modifierFlags.contains(flag) && !heldModifiers.contains(event.keyCode)
        // As in Chrome on a Mac, Caps Lock is pressed while it is on: nothing to let go of when the page is left.
        if flag != .capsLock { if down { heldModifiers.insert(event.keyCode) } else { heldModifiers.remove(event.keyCode) } }
        key(down ? "down" : "up", event, text: "")
    }
    /// A release that goes to another view, a menu or another app never comes here.
    private func releaseModifiers(except held: NSEvent.ModifierFlags = []) {
        for (code, flag) in Self.modifierKeys where !held.contains(flag) && heldModifiers.remove(code) != nil {
            page?.send("key", ["kind": "up", "code": Int(code), "text": "", "modifiers": 0])
        }
    }

    private func key(_ kind: String, _ event: NSEvent, text: String) {
        // What the page hears as the key: with Caps Lock or Option what it types, unlike `text`, its plain letter.
        let typing = event.type != .flagsChanged && event.modifierFlags.isDisjoint(with: [.command, .control])
        let name = !typing ? text : event.characters?.isEmpty == false ? event.characters! : "Dead"
        page?.send("key", ["kind": kind, "code": Int(event.keyCode), "text": text, "key": name,
                           "repeats": event.type == .keyDown && event.isARepeat, "modifiers": Self.modifiers(event)])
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

extension ChromiumPageView: NSDraggingSource, NSPasteboardItemDataProvider {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { dragOperations }
    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) { endDrag(at: point, operation) }
    /// A picture dropped in Finder: asked for only then, when Chromium writes the file there.
    nonisolated func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        MainActor.assumeIsolated {
            if let data = NSPasteboard(name: dragBoard).data(forType: type) { item.setData(data, forType: type) }
        }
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

