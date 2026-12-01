// Licensed under GPL-3.0. See LICENSE.
//
//  VegaAlert.swift
//  NookUI
//
//  Vega's dialog: title, words and buttons centred, sized to what it holds. It answers to NSAlert's calls and keeps
//  its keys, on AppKit's own controls: Return presses the first button added, Escape the one named Cancel.
//

#if os(macOS)
import AppKit
import NookDesign
import SwiftUI

@MainActor
public final class VegaAlert: NSObject {
    public var messageText = ""
    public var informativeText = ""
    /// Kept so a caller reads as it would with NSAlert; the dialog draws no icon.
    public var alertStyle: NSAlert.Style = .warning
    public var accessoryView: NSView?
    public var showsSuppressionButton = false
    public private(set) lazy var suppressionButton: NSButton? = VegaAlert.checkbox("Don't show again")
    public private(set) var buttons: [NSButton] = []
    private var panel: Panel?

    private static let textWidth: CGFloat = 340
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
        var views: [NSView] = [label(messageText, NookDesign.Font.appKit(15, .bold))]
        if !informativeText.isEmpty { views.append(scrolledIfTall(label(informativeText, NookDesign.Font.appKit(13)))) }
        if let accessoryView {
            let size = accessoryView.frame.size
            accessoryView.translatesAutoresizingMaskIntoConstraints = false
            if size.width > 0 { accessoryView.widthAnchor.constraint(equalToConstant: size.width).isActive = true }
            if size.height > 0 { accessoryView.heightAnchor.constraint(equalToConstant: size.height).isActive = true }
            views.append(accessoryView)
        }
        if showsSuppressionButton, let suppressionButton { views.append(suppressionButton) }
        // Cancel sits on the left: as added when it was added first, else the other way round.
        let ordered = buttons.first?.title == "Cancel" ? buttons : buttons.reversed()
        let row = NSStackView(views: ordered)
        row.spacing = 10
        // Only as wide as its buttons, so the stack centres it.
        row.setHuggingPriority(.required, for: .horizontal)
        // Long titles stack rather than push the dialog wide.
        if ordered.reduce(0, { $0 + $1.intrinsicContentSize.width + 10 }) > 420 {
            row.orientation = .vertical
            ordered.forEach { $0.widthAnchor.constraint(equalToConstant: 260).isActive = true }
        }
        views.append(row)

        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        if !informativeText.isEmpty { stack.setCustomSpacing(14, after: views[0]) } // title, then its message
        stack.setCustomSpacing(20, after: views[views.count - 2])
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 20, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        // The stack's insets do not hold a wide view in: without this a text field ran to the dialog's edges.
        for view in views { stack.widthAnchor.constraint(greaterThanOrEqualTo: view.widthAnchor, constant: 48).isActive = true }

        // No frame of macOS's: the ground below draws the dialog, at Vega's corner.
        let panel = Panel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.title = messageText // for VoiceOver
        panel.isReleasedWhenClosed = false
        panel.escape = { [weak self] in self?.buttons.first { $0.title == "Cancel" }?.performClick(nil) }
        let content = Ground()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor), stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor), stack.bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        // A key already on its way lands on the field, or on the button Return would press, never on another choice.
        panel.initialFirstResponder = accessoryView as? NSTextField ?? buttons.first
        self.panel = panel
        return panel
    }

    private func label(_ text: String, _ font: NSFont) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = font
        label.alignment = .center
        label.preferredMaxLayoutWidth = Self.textWidth
        label.widthAnchor.constraint(lessThanOrEqualToConstant: Self.textWidth).isActive = true
        return label
    }

    private func scrolledIfTall(_ label: NSTextField) -> NSView {
        let height = label.sizeThatFits(NSSize(width: Self.textWidth, height: .greatestFiniteMagnitude)).height
        guard height > Self.tallestText else { return label }
        // A text view starts at its first line and scrolls on its own.
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        if let text = scroll.documentView as? NSTextView {
            text.string = label.stringValue
            text.font = label.font
            text.textColor = .labelColor
            text.alignment = .center
            text.isEditable = false
            text.drawsBackground = false
        }
        scroll.widthAnchor.constraint(equalToConstant: Self.textWidth).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: Self.tallestText).isActive = true
        return scroll
    }

    /// A checkbox drawn as `VegaCheckboxStyle` draws one.
    private static func checkbox(_ title: String) -> NSButton {
        func box(_ on: Bool) -> NSImage {
            NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
                let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75),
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
                tick.move(to: NSPoint(x: 5, y: 9.5))
                tick.line(to: NSPoint(x: 8, y: 6))
                tick.line(to: NSPoint(x: 13, y: 12))
                tick.lineWidth = 2
                tick.lineCapStyle = .round
                tick.lineJoinStyle = .round
                NSColor.white.setStroke()
                tick.stroke()
                return true
            }
        }
        let button = NSButton(checkboxWithTitle: " " + title, target: nil, action: nil)
        button.image = box(false)
        button.alternateImage = box(true)
        button.font = NookDesign.Font.appKit(13)
        return button
    }

    /// A dialog button with the corners everything else has. The one Return presses is filled; a destructive one
    /// is named in red.
    private final class RoundedButton: NSButton {
        private var shape: NSBezierPath {
            NSBezierPath(roundedRect: bounds, xRadius: NookDesign.Tab.radius, yRadius: NookDesign.Tab.radius)
        }

        override var intrinsicContentSize: NSSize {
            NSSize(width: ceil((title as NSString).size(withAttributes: [.font: NookDesign.Font.appKit(13, .medium)]).width) + 32,
                   height: 32)
        }

        override func draw(_ dirtyRect: NSRect) {
            let filled = keyEquivalent == "\r" && !hasDestructiveAction
            (filled ? NSColor(NookDesign.Surface.accent) : NSColor.labelColor.withAlphaComponent(0.1)).setFill()
            shape.fill()
            if isHighlighted {
                NSColor.black.withAlphaComponent(0.2).setFill()
                shape.fill()
            }
            let ink: NSColor = filled ? .white : hasDestructiveAction ? .systemRed : .labelColor
            let text = NSAttributedString(string: title, attributes: [
                .font: NookDesign.Font.appKit(13, .medium), .foregroundColor: ink.withAlphaComponent(isEnabled ? 1 : 0.4)])
            let size = text.size()
            text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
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
                    text: Binding<String>? = nil, placeholder: String = "", isPresented: Binding<Bool>,
                    buttons: @escaping () -> [VegaDialogButton]) -> some View {
        onChange(of: isPresented.wrappedValue) { _, asking in
            guard asking else { return }
            let alert = VegaAlert()
            alert.messageText = title()
            alert.informativeText = message()
            let field = text.map { text in
                let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
                field.stringValue = text.wrappedValue
                field.placeholderString = placeholder
                field.setAccessibilityLabel(placeholder)
                field.bezelStyle = .roundedBezel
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
            let key = NSApp.keyWindow
            if let window = (key is NSPanel ? key?.parent : nil) ?? key ?? NSApp.mainWindow {
                alert.beginSheetModal(for: window, completionHandler: finish)
            } else {
                finish(alert.runModal())
            }
        }
    }
}
#endif
