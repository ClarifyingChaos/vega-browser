// Licensed under GPL-3.0. See LICENSE.
//
//  VegaAlert.swift
//  NookUI
//
//  Vega's dialog, laid out as `VegaDialogLayout`. It answers to NSAlert's calls and keeps its keys, on AppKit's own controls:
//  Return presses the selected button, Escape the one that backs out.
//

#if os(macOS)
import AppKit
import NookDesign
import SwiftUI

@MainActor
public final class VegaAlert: NSObject {
    public var messageText = ""
    public var informativeText = ""
    /// A `.warning` with nothing to choose reports a failure: its tile is a red triangle.
    public var alertStyle: NSAlert.Style = .warning
    public var accessoryView: NSView?
    public var showsSuppressionButton = false
    public private(set) lazy var suppressionButton: NSButton? = VegaAlert.checkbox("Don't show again")
    public private(set) var buttons: [NSButton] = []
    private var panel: Panel?

    /// The icon in the tile at the top right; a destructive dialog has a bin when none is set.
    public var symbol: String?
    /// The tile is red, for a dialog that reports a failure.
    public var danger = false

    /// What an accessory has: the dialog less its padding. A wider one widens the dialog.
    public static let contentWidth = NookDesign.Size.dialogWidth - 32
    /// A page's message can be any length; past this it scrolls and the buttons stay on screen.
    private static let tallestText: CGFloat = 260

    @discardableResult
    public func addButton(withTitle title: String) -> NSButton {
        let button = RoundedButton(title: title, target: self, action: #selector(pressed))
        button.isBordered = false
        button.tag = NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + buttons.count
        button.keyEquivalent = buttons.isEmpty ? "\r" : ""
        buttons.append(button)
        return button
    }

    public func beginSheetModal(for window: NSWindow, completionHandler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        // The closure holds the alert until it is answered; the buttons' target is weak.
        window.beginSheet(makePanel()) { response in
            withExtendedLifetime(self) { completionHandler?(response) }
        }
    }

    @discardableResult
    public func runModal() -> NSApplication.ModalResponse {
        let panel = makePanel()
        panel.center()
        let response = NSApp.runModal(for: panel)
        panel.orderOut(nil)
        return response
    }

    @objc private func pressed(_ button: NSButton) {
        guard let panel else { return }
        let response = NSApplication.ModalResponse(rawValue: button.tag)
        if let parent = panel.sheetParent { parent.endSheet(panel, returnCode: response) }
        else { NSApp.stopModal(withCode: response) }
    }

    private func makePanel() -> Panel {
        if buttons.isEmpty { addButton(withTitle: "OK") }
        let destructive = buttons.contains(where: \.hasDestructiveAction)
        // The one that backs out on the left, the main one on the right, any other under them.
        let refusal = refusal, main = buttons.first { $0 !== refusal }
        let pair = [refusal, main].compactMap { $0 }, others = buttons.filter { !pair.contains($0) }
        // Return never destroys: it backs out instead.
        for button in buttons where button.hasDestructiveAction { button.keyEquivalent = "" }
        if main?.hasDestructiveAction == true { refusal?.keyEquivalent = "\r" }

        let failed = buttons.count == 1 && alertStyle == .warning
        let width = max(Self.contentWidth, accessoryView?.frame.width ?? 0)
        let tile = NSHostingView(rootView: DialogTile(symbol: symbol ?? (destructive ? "trash" : failed ? "exclamationmark.triangle" : "info.circle"),
                                                      destructive: destructive || danger || symbol == nil && failed))
        let head = NSStackView(views: [words(width: width - 52), spacer(), tile])
        head.spacing = 0
        head.alignment = .top // the tile lines up with the top of the title
        var views: [NSView] = [head]
        if let accessoryView {
            let size = accessoryView.frame.size
            accessoryView.translatesAutoresizingMaskIntoConstraints = false
            if size.width > 0 { accessoryView.widthAnchor.constraint(equalToConstant: size.width).isActive = true }
            if size.height > 0 { accessoryView.heightAnchor.constraint(equalToConstant: size.height).isActive = true }
            views.append(accessoryView)
        }
        if showsSuppressionButton, let suppressionButton { views.append(suppressionButton) }
        let foot = NSStackView(views: [buttonRow(pair, width: width)] + (others.isEmpty ? [] : [buttonRow(others, width: width)]))
        foot.orientation = .vertical
        foot.spacing = 8
        views.append(foot)
        head.widthAnchor.constraint(equalToConstant: width).isActive = true
        return panel(around: views, width: width + 32)
    }

    /// The button that says no: by its name, else the second of two or more.
    private var refusal: NSButton? {
        buttons.count == 1 ? nil : buttons.first { ["Cancel", "Don\u{2019}t Allow"].contains($0.title) } ?? buttons[1]
    }

    private func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        return view
    }

    /// The title, and its line under it.
    private func words(width: CGFloat) -> NSView {
        let title = label(messageText, NookDesign.Font.appKit(15, .semibold), width: width)
        guard !informativeText.isEmpty else { return title }
        let line = label(informativeText, NookDesign.Font.appKit(13), width: width, quiet: true)
        let stack = NSStackView(views: [title, scrolledIfTall(line, width: width)])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        return stack
    }

    /// Buttons of equal width, or one under the other when a name needs more room.
    private func buttonRow(_ buttons: [NSButton], width: CGFloat) -> NSView {
        let share = (width - 8 * CGFloat(buttons.count - 1)) / CGFloat(buttons.count)
        let fits = buttons.allSatisfy { $0.intrinsicContentSize.width <= share }
        let row = NSStackView(views: buttons)
        row.spacing = 8
        if !fits { row.orientation = .vertical }
        buttons.forEach { $0.widthAnchor.constraint(equalToConstant: fits ? share : width).isActive = true }
        return row
    }

    private func panel(around views: [NSView], width: CGFloat) -> Panel {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: width).isActive = true
        // The stack's insets do not hold a wide view in: without this a text field ran to the dialog's edges.
        for view in views { stack.widthAnchor.constraint(greaterThanOrEqualTo: view.widthAnchor, constant: 32).isActive = true }

        // No frame of macOS's: the ground below draws the dialog, at Vega's corner.
        let panel = Panel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.title = messageText // for VoiceOver
        panel.isReleasedWhenClosed = false
        panel.escape = { [weak self] in (self?.refusal ?? self?.buttons.first)?.performClick(nil) }
        let content = Ground()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor), stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor), stack.bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        // A key already on its way lands on the field, or on the button Return would press, never on another choice.
        panel.autorecalculatesKeyViewLoop = true
        panel.initialFirstResponder = accessoryView as? NSTextField ?? buttons.first { !$0.hasDestructiveAction } ?? buttons.first
        self.panel = panel
        return panel
    }

    private func label(_ text: String, _ font: NSFont, width: CGFloat, quiet: Bool = false) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = font
        if quiet { label.textColor = .secondaryLabelColor }
        label.alignment = .left
        label.preferredMaxLayoutWidth = width
        label.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        return label
    }

    private func scrolledIfTall(_ label: NSTextField, width: CGFloat) -> NSView {
        let height = label.sizeThatFits(NSSize(width: width, height: .greatestFiniteMagnitude)).height
        guard height > Self.tallestText else { return label }
        // A text view starts at its first line and scrolls on its own.
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        if let text = scroll.documentView as? NSTextView {
            text.string = label.stringValue
            text.font = label.font
            text.textColor = label.textColor
            text.alignment = .left
            text.isEditable = false
            text.drawsBackground = false
        }
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: Self.tallestText).isActive = true
        return scroll
    }

    /// A checkbox drawn as `VegaCheckboxStyle` draws one.
    private static func checkbox(_ title: String) -> NSButton {
        func box(_ on: Bool) -> NSImage {
            // Wider than the box: AppKit puts the label right against the image.
            NSImage(size: NSSize(width: 22, height: 16), flipped: false) { _ in
                let shape = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 16, height: 16).insetBy(dx: 0.75, dy: 0.75),
                                         xRadius: NookDesign.Radius.xs, yRadius: NookDesign.Radius.xs)
                guard on else {
                    NSColor.secondaryLabelColor.setStroke()
                    shape.lineWidth = 1.5
                    shape.stroke()
                    return true
                }
                NSColor(NookDesign.Surface.accent).setFill()
                shape.fill()
                let tick = NSBezierPath()
                tick.move(to: NSPoint(x: 4.5, y: 8.5))
                tick.line(to: NSPoint(x: 7, y: 5.5))
                tick.line(to: NSPoint(x: 11.5, y: 10.5))
                tick.lineWidth = 2
                tick.lineCapStyle = .round
                tick.lineJoinStyle = .round
                NSColor.white.setStroke()
                tick.stroke()
                return true
            }
        }
        let button = Checkbox(checkboxWithTitle: title, target: nil, action: nil)
        button.image = box(false)
        button.alternateImage = box(true)
        button.font = NookDesign.Font.appKit(13)
        return button
    }

    /// Tab reaches it whatever macOS's keyboard navigation setting says.
    private final class Checkbox: NSButton {
        override var acceptsFirstResponder: Bool { isEnabled }
        override var canBecomeKeyView: Bool { isEnabled }
    }

    /// A dialog button with the corners everything else has. The one Return presses takes the accent; a
    /// destructive one is red.
    private final class RoundedButton: NSButton {
        private var shape: NSBezierPath {
            NSBezierPath(roundedRect: bounds, xRadius: NookDesign.Tab.radius, yRadius: NookDesign.Tab.radius)
        }

        override var intrinsicContentSize: NSSize {
            NSSize(width: ceil((title as NSString).size(withAttributes: [.font: NookDesign.Font.appKit(13, .semibold)]).width) + 24,
                   height: 32)
        }

        override func draw(_ dirtyRect: NSRect) {
            let filled = keyEquivalent == "\r" && !hasDestructiveAction
            NSColor(filled ? NookDesign.Surface.accent : hasDestructiveAction ? NookDesign.Surface.dangerTint : NookDesign.Surface.button).setFill()
            shape.fill()
            if isHighlighted {
                NSColor.black.withAlphaComponent(0.2).setFill()
                shape.fill()
            }
            let ink: NSColor = filled ? .white : hasDestructiveAction ? NSColor(NookDesign.Surface.danger) : .labelColor
            let text = NSAttributedString(string: title, attributes: [
                .font: NookDesign.Font.appKit(13, .semibold), .foregroundColor: ink.withAlphaComponent(isEnabled ? 1 : 0.4)])
            let size = text.size()
            text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
        }

        override var acceptsFirstResponder: Bool { isEnabled }
        override var canBecomeKeyView: Bool { isEnabled }

        /// Return goes to the selected button, so the main one gives it up while another is selected.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if window?.firstResponder !== self, window?.firstResponder is RoundedButton, event.keyCode == 36 || event.keyCode == 76 { return false }
            return super.performKeyEquivalent(with: event)
        }

        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 36, 76: performClick(nil)
            case 123, 126: select(-1) // left, up; Tab goes round everything, as macOS has it
            case 124, 125: select(1) // right, down
            default: super.keyDown(with: event)
            }
        }

        /// The button beside this one, as they stand.
        private func select(_ step: Int) {
            guard let row = (superview as? NSStackView)?.arrangedSubviews.compactMap({ $0 as? RoundedButton }), let at = row.firstIndex(of: self) else { return }
            window?.makeFirstResponder(row[(at + step + row.count) % row.count])
        }

        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() { shape.fill() }
    }

    private final class Ground: NSView {
        override func draw(_ dirtyRect: NSRect) {
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                     xRadius: NookDesign.Tab.panelRadius, yRadius: NookDesign.Tab.panelRadius)
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            NSColor(Color.spacePanel(VegaTheme.shared.accent, dark: dark)).setFill()
            shape.fill()
            NSColor.separatorColor.setStroke()
            shape.stroke()
        }
    }

    private final class Panel: NSPanel {
        var escape: () -> Void = {}
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { escape() }
    }
}

/// A text field in Vega's shape: the field colour, a corner of 10, 32 tall, a 2 pt ring in the accent while it has focus.
public final class VegaDialogField: NSTextField {
    private final class Cell: NSTextFieldCell {
        private func inset(_ rect: NSRect) -> NSRect {
            var r = rect.insetBy(dx: 10, dy: 0)
            let h = cellSize(forBounds: rect).height
            r.origin.y += (r.height - h) / 2
            r.size.height = h
            return r
        }
        override func drawingRect(forBounds rect: NSRect) -> NSRect { inset(super.drawingRect(forBounds: rect)) }
        override func titleRect(forBounds rect: NSRect) -> NSRect { inset(rect) }
        override func edit(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
            super.edit(withFrame: inset(rect), in: view, editor: editor, delegate: delegate, event: event)
        }
        override func select(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
            super.select(withFrame: inset(rect), in: view, editor: editor, delegate: delegate, start: start, length: length)
        }
    }

    override public class var cellClass: AnyClass? { get { Cell.self } set {} }

    override public init(frame: NSRect) {
        super.init(frame: frame)
        isEditable = true
        isSelectable = true
        cell?.isScrollable = true
        cell?.usesSingleLineMode = true
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        font = NookDesign.Font.appKit(13)
        wantsLayer = true
        layer?.cornerRadius = NookDesign.Tab.radius
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override public var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 32) }

    override public func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint(focused: currentEditor() != nil)
    }

    override public func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); paint(focused: true); return ok }
    override public func textDidEndEditing(_ notification: Notification) { super.textDidEndEditing(notification); paint(focused: false) }
    override public func viewDidMoveToWindow() { super.viewDidMoveToWindow(); paint(focused: false) }

    private func paint(focused: Bool) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor(NookDesign.Surface.field).cgColor
            layer?.borderColor = NSColor(NookDesign.Surface.accent).cgColor
            layer?.borderWidth = focused ? 2 : 0
        }
    }
}

/// A dialog's button and what it does. Name the one that backs out "Cancel", so Escape finds it.
public struct VegaDialogButton {
    let title: String
    let destructive: Bool
    let action: () -> Void

    public init(_ title: String, destructive: Bool = false, action: @escaping () -> Void = {}) {
        self.title = title
        self.destructive = destructive
        self.action = action
    }
}

public extension View {
    /// Shows a `VegaAlert`, with a text field when `text` is given. The first button is the one Return presses.
    func vegaDialog(_ title: @escaping @autoclosure () -> String, message: @escaping @autoclosure () -> String = "",
                    text: Binding<String>? = nil, placeholder: String = "", symbol: String? = nil, isPresented: Binding<Bool>,
                    buttons: @escaping () -> [VegaDialogButton]) -> some View {
        onChange(of: isPresented.wrappedValue) { _, asking in
            guard asking else { return }
            let alert = VegaAlert()
            alert.messageText = title()
            alert.informativeText = message()
            alert.symbol = symbol
            let field = text.map { text in
                let field = VegaDialogField(frame: NSRect(x: 0, y: 0, width: VegaAlert.contentWidth, height: 32))
                field.stringValue = text.wrappedValue
                field.placeholderString = placeholder
                field.setAccessibilityLabel(placeholder)
                alert.accessoryView = field
                return field
            }
            let choices = buttons()
            for choice in choices { alert.addButton(withTitle: choice.title).hasDestructiveAction = choice.destructive }
            let finish: (NSApplication.ModalResponse) -> Void = { response in
                if let field { text?.wrappedValue = field.stringValue }
                // The action first: some callers derive `isPresented` from the thing they act on.
                let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
                if choices.indices.contains(index) { choices[index].action() }
                isPresented.wrappedValue = false
            }
            // A sheet goes on the window itself, not on the popover that asked.
            // A window still closing another sheet (a detail sheet that asked this question) can't take a second: wait for it.
            @MainActor func show(_ retries: Int) {
                let key = NSApp.keyWindow
                if let window = (key is NSPanel ? key?.parent : nil) ?? key ?? NSApp.mainWindow {
                    if window.attachedSheet != nil, retries > 0 {
                        return DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { show(retries - 1) } }
                    }
                    alert.beginSheetModal(for: window, completionHandler: finish)
                } else {
                    finish(alert.runModal())
                }
            }
            show(20)
        }
    }
}
#endif
