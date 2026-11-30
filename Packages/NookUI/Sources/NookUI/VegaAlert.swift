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
import SwiftUI

@MainActor
public final class VegaAlert: NSObject {
    public var messageText = ""
    public var informativeText = ""
    /// Kept so a caller reads as it would with NSAlert; the dialog draws no icon.
    public var alertStyle: NSAlert.Style = .warning
    public var accessoryView: NSView?
    public var showsSuppressionButton = false
    public private(set) lazy var suppressionButton: NSButton? = NSButton(checkboxWithTitle: "Don't show again", target: nil, action: nil)
    public private(set) var buttons: [NSButton] = []
    private var panel: Panel?

    private static let textWidth: CGFloat = 340
    /// A page's message can be any length; past this it scrolls and the buttons stay on screen.
    private static let tallestText: CGFloat = 260

    @discardableResult
    public func addButton(withTitle title: String) -> NSButton {
        let button = NSButton(title: title, target: self, action: #selector(pressed))
        button.controlSize = .large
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
        var views: [NSView] = [label(messageText, .systemFont(ofSize: 15, weight: .bold))]
        if !informativeText.isEmpty { views.append(scrolledIfTall(label(informativeText, .systemFont(ofSize: 13)))) }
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
        stack.setCustomSpacing(20, after: views[views.count - 2])
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 20, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        // The stack's insets do not hold a wide view in: without this a text field ran to the dialog's edges.
        for view in views { stack.widthAnchor.constraint(greaterThanOrEqualTo: view.widthAnchor, constant: 48).isActive = true }

        let panel = Panel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.title = messageText // for VoiceOver
        panel.isReleasedWhenClosed = false
        panel.escape = { [weak self] in self?.buttons.first { $0.title == "Cancel" }?.performClick(nil) }
        let content = NSView()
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
