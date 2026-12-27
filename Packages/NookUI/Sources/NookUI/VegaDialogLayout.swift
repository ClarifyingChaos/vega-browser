// Licensed under GPL-3.0. See LICENSE.
//
//  VegaDialogLayout.swift
//  NookUI
//
//  How every dialog is laid out: a header with one short line, the icon at the top right, what there is to fill in or
//  choose, and buttons of equal width. `VegaAlert` draws the same on AppKit.
//

import SwiftUI
import NookDesign

public struct VegaDialogLayout<Icon: View, Content: View, Buttons: View>: View {
    private let title: String, line: String?, width: CGFloat
    private let icon: Icon, content: Content, buttons: Buttons

    public init(_ title: String, _ line: String?, width: CGFloat = NookDesign.Size.dialogWidth, @ViewBuilder icon: () -> Icon,
                @ViewBuilder content: () -> Content, @ViewBuilder buttons: () -> Buttons) {
        (self.title, self.line, self.width) = (title, line, width)
        (self.icon, self.content, self.buttons) = (icon(), content(), buttons())
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            VegaDialogHead(title, line) { icon }
            if Content.self != EmptyView.self {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.md) { content }
            }
            HStack(spacing: NookDesign.Spacing.md) { buttons }.buttonStyle(.vegaDialog)
        }
        .textFieldStyle(.vega)
        .padding(NookDesign.Spacing.xl)
        .frame(width: width)
    }
}

public extension VegaDialogLayout where Icon == DialogTile {
    init(_ title: String, _ line: String?, symbol: String, destructive: Bool = false, width: CGFloat = NookDesign.Size.dialogWidth,
         @ViewBuilder content: () -> Content, @ViewBuilder buttons: () -> Buttons) {
        self.init(title, line, width: width, icon: { DialogTile(symbol: symbol, destructive: destructive) }, content: content, buttons: buttons)
    }
}

public struct VegaDialogHead<Icon: View>: View {
    private let title: String, line: String?, icon: Icon

    public init(_ title: String, _ line: String?, @ViewBuilder icon: () -> Icon) {
        (self.title, self.line, self.icon) = (title, line, icon())
    }

    public var body: some View {
        HStack(alignment: .top, spacing: NookDesign.Spacing.lg) {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                Text(title).font(NookDesign.Font.title).accessibilityAddTraits(.isHeader)
                if let line, !line.isEmpty { Text(line).font(NookDesign.Font.bodyRegular).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            icon.frame(width: 40, height: 40)
        }
    }
}

/// The icon tile at a dialog's head: 40, corner 10, red on a red tint when the dialog destroys something.
public struct DialogTile: View {
    let symbol: String
    let destructive: Bool

    public init(symbol: String, destructive: Bool = false) {
        self.symbol = symbol
        self.destructive = destructive
    }

    public var body: some View {
        NookSymbol(symbol, size: 18)
            .foregroundStyle(destructive ? NookDesign.Surface.danger : .primary)
            .frame(width: 40, height: 40)
            .background(NookDesign.Radius.shape(NookDesign.Tab.radius).fill(destructive ? NookDesign.Surface.dangerTint : NookDesign.Surface.lift))
            .accessibilityHidden(true)
    }
}

/// A row in a dialog's box that does something when clicked: its name, what it is now, and an arrow.
public struct VegaDialogRow: View {
    private let title: String, value: String, symbol: String, danger: Bool
    private let action: () -> Void
    @State private var hovering = false

    public init(_ title: String, value: String = "", symbol: String = "chevron.right", danger: Bool = false, action: @escaping () -> Void) {
        (self.title, self.value, self.symbol, self.danger, self.action) = (title, value, symbol, danger, action)
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.md) {
                Text(title)
                Spacer(minLength: NookDesign.Spacing.md)
                Text(value).foregroundStyle(danger ? AnyShapeStyle(NookDesign.Surface.danger) : AnyShapeStyle(.secondary))
                NookSymbol(symbol, size: 16).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .lineLimit(1)
            .frame(minHeight: 32)
            // The row's own edges are the box's: the highlight reaches past the words to them.
            .background(NookDesign.Radius.shape(NookDesign.Tab.radius).fill(hovering ? NookDesign.Surface.fill : .clear).padding(.horizontal, -10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

public extension View {
    /// A row's icon buttons: the last icon, not its button, ends where the other rows' arrows do.
    func vegaRowIcons() -> some View { padding(.trailing, -(NookDesign.Size.iconButton - 16) / 2) }

    /// Escape for a Cancel that Return presses too: a button takes one shortcut only.
    func vegaEscape(_ action: @escaping () -> Void) -> some View {
        background { Button("", action: action).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }
}
