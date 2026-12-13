// Licensed under GPL-3.0. See LICENSE.
//
//  DialogManager.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//

import Observation
import SwiftUI
import Garnish
import NookDesign
import NookUI

@MainActor
@Observable
class DialogManager {
    var isVisible: Bool = false
    var activeDialog: AnyView?
    var closesOnBackdropClick = true
    /// The Settings window, and whether the dialog showing was asked for there: it shows where it was asked for.
    @ObservationIgnored weak var settingsWindow: NSWindow?
    private(set) var inSettings = false

    private var tabKeyMonitor: Any?

    // MARK: - Presentation

    func showDialog<Content: View>(_ dialog: Content, closesOnBackdropClick: Bool = true) {
        activeDialog = AnyView(dialog)
        inSettings = settingsWindow?.isKeyWindow == true
        self.closesOnBackdropClick = closesOnBackdropClick
        isVisible = true
        installTabKeyMonitor()
    }

    func showDialog<Content: View>(@ViewBuilder builder: () -> Content) {
        showDialog(builder())
    }

    func closeDialog() {
        guard isVisible else {
            activeDialog = nil
            return
        }

        isVisible = false
        removeTabKeyMonitor()
        // A dialog shown during the fade (a second extension prompt) must not be cleared with it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard self?.isVisible == false else { return }
            self?.activeDialog = nil
        }
    }

    // MARK: - Tab Key Blocking

    private func installTabKeyMonitor() {
        guard tabKeyMonitor == nil else { return }
        tabKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 48 {
                NSSound.beep()
                return nil
            }
            return event
        }
    }

    private func removeTabKeyMonitor() {
        if let monitor = tabKeyMonitor {
            NSEvent.removeMonitor(monitor)
            tabKeyMonitor = nil
        }
    }

    // MARK: - Convenience Dialogs

    func showQuitDialog(
        onAlwaysQuit: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        showDialog {
            StandardDialog(
                header: {
                    EmptyView()
                },
                content: {
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.xxl) {
                        Image("nook-logo-1024")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 50, height: 50)
                            .nookElevation(.raised)
                        Text("Quit Vega?")
                            .font(NookDesign.Font.heading)
                            .foregroundStyle(AppColors.textPrimary)
                        Text("You may lose unsaved work in your tabs.")
                            .font(NookDesign.Font.label)
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    .padding(10)
                },
                footer: {
                    DialogFooter(
                        leftButton: DialogButton(
                            text: "Always Quit",
                            variant: .secondary,
                            action: onAlwaysQuit
                        ),
                        rightButtons: [
                            DialogButton(
                                text: "Cancel",
                                customIcon: AnyView(KeycapLabel("esc")),
                                variant: .secondary,
                                keyboardShortcut: .escape,
                                action: closeDialog
                            ),
                            DialogButton(
                                text: "Quit",
                                iconName: "return",
                                variant: .primary,
                                keyboardShortcut: .return,
                                action: onQuit
                            ),
                        ]
                    )
                }
            )
        }
    }
}

protocol DialogPresentable: View {
    associatedtype DialogContent: View

    /// Narrower than the widest a dialog may be, for one with little in it.
    var dialogWidth: CGFloat? { get }

    @ViewBuilder func dialogHeader() -> DialogHeader
    @ViewBuilder func dialogContent() -> DialogContent
    @ViewBuilder func dialogFooter() -> DialogFooter
    @ViewBuilder func dialogChrome(
        header: DialogHeader,
        content: DialogContent,
        footer: DialogFooter
    ) -> AnyView
}

extension DialogPresentable {
    var dialogWidth: CGFloat? { nil }

    @ViewBuilder
    func dialogChrome(
        header: DialogHeader,
        content: DialogContent,
        footer: DialogFooter
    ) -> AnyView {
        AnyView(
            StandardDialog(
                header: { header },
                content: { content },
                footer: { footer }
            )
            .frame(maxWidth: dialogWidth)
        )
    }

    var body: some View {
        let header = dialogHeader()
        let content = dialogContent()
        let footer = dialogFooter()
        return dialogChrome(header: header, content: content, footer: footer)
    }
}

// MARK: - Dialog Surfaces

struct DialogCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(NookDesign.Spacing.xl)
            .frame(maxWidth: NookDesign.Size.dialogMaxWidth, alignment: .leading)
            // Solid, not glass: over a busy page the clear surface left the words and buttons unreadable.
            .background(.vegaPanel, in: NookDesign.Radius.shape(NookDesign.Tab.panelRadius))
            .overlay(NookDesign.Radius.shape(NookDesign.Tab.panelRadius).strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75))
            .nookElevation(.dialog)
    }
}

struct StandardDialog<Header: View, Content: View, Footer: View>: View {
    private let header: AnyView?
    private let content: Content
    private let footer: AnyView?
    private let sectionSpacing: CGFloat

    init(
        spacing: CGFloat = 32,
        @ViewBuilder header: () -> Header,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        let headerView = header()
        self.header = Header.self == EmptyView.self ? nil : AnyView(headerView)
        self.content = content()
        let footerView = footer()
        self.footer = Footer.self == EmptyView.self ? nil : AnyView(footerView)
        self.sectionSpacing = spacing
    }

    var body: some View {
        DialogCard {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
                if let header {

                    header
                }

                content

                if let footer {
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.xl) {
                        //                        Divider()
                        footer
                    }
                }

            }
        }
    }

}

struct DialogHeader: View {
    let icon: String
    let title: String
    let subtitle: String?
    let destructive: Bool

    init(icon: String, title: String, subtitle: String? = nil, destructive: Bool = false) {
        self.destructive = destructive
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
    }
    var body: some View {
        HStack(alignment: .top, spacing: NookDesign.Spacing.lg) { // the tile lines up with the top of the title
            DialogTile(symbol: icon, destructive: destructive)
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                Text(title)
                    .font(NookDesign.Font.title)
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(NookDesign.Font.bodyRegular)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DialogFooter: View {
    @Environment(\.colorScheme) var colorScheme
    @EnvironmentObject var gradientColorManager: GradientColorManager
    let leftButton: DialogButton?
    let rightButtons: [DialogButton]

    init(leftButton: DialogButton? = nil, rightButtons: [DialogButton]) {
        self.leftButton = leftButton
        self.rightButtons = rightButtons
    }

    var body: some View {
        HStack {
            if let leftButton = leftButton {
                Button(leftButton.text, action: leftButton.action)
                    .buttonStyle(
                        DialogButtonStyle(
                            variant: leftButton.variant,
                            icon: leftButton.resolvedIcon,
                            iconPosition: .trailing
                        )
                    )
                    .tint(
                        Color("plainBackgroundColor").opacity(
                            colorScheme == .light ? 0.8 : 0.4
                        )
                    )
                    .controlSize(.extraLarge)
                    .disabled(!leftButton.isEnabled)
                    .modifier(
                        OptionalKeyboardShortcut(
                            shortcut: leftButton.keyboardShortcut
                        )
                    )
            }

            Spacer(minLength: 0)
            HStack(spacing: NookDesign.Spacing.md) {
                ForEach(Array(rightButtons.indices), id: \.self) { index in
                    let button = rightButtons[index]

                    Button(button.text, action: button.action)
                        .buttonStyle(
                            DialogButtonStyle(
                                variant: button.variant,
                                icon: button.resolvedIcon,
                                iconPosition: .trailing
                            )
                        )
                        .controlSize(.extraLarge)
                        .disabled(!button.isEnabled)
                        .modifier(
                            OptionalKeyboardShortcut(
                                shortcut: button.keyboardShortcut
                            )
                        )
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct DialogButton {
    let text: String
    let iconName: String?
    let customIcon: AnyView?
    let variant: DialogButtonStyleVariant
    let action: () -> Void
    let keyboardShortcut: KeyEquivalent?
    let shadowStyle: NookButtonStyle.ShadowStyle
    let isEnabled: Bool

    /// The resolved icon view: customIcon takes priority, then iconName as SF Symbol
    var resolvedIcon: AnyView? {
        if let customIcon { return customIcon }
        return iconName.map { AnyView(Image(systemName: $0)) }
    }

    init(
        text: String,
        iconName: String? = nil,
        customIcon: AnyView? = nil,
        variant: DialogButtonStyleVariant = .secondary,
        keyboardShortcut: KeyEquivalent? = nil,
        shadowStyle: NookButtonStyle.ShadowStyle = .subtle,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.text = text
        self.iconName = iconName
        self.customIcon = customIcon
        self.variant = variant
        self.action = action
        self.keyboardShortcut = keyboardShortcut
        self.shadowStyle = shadowStyle
        self.isEnabled = isEnabled
    }
}

struct OptionalKeyboardShortcut: ViewModifier {
    let shortcut: KeyEquivalent?

    func body(content: Content) -> some View {
        if let shortcut = shortcut {
            content.keyboardShortcut(shortcut, modifiers: [])
        } else {
            content
        }
    }
}

enum DialogButtonStyleVariant {
    case primary
    case secondary
    case danger
}

struct DialogButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var variant: DialogButtonStyleVariant = .primary
    var icon: AnyView?
    var iconPosition: IconPosition = .trailing

    enum IconPosition {
        case leading, trailing
    }

    private let padding = EdgeInsets(
        top: 0,
        leading: 16,
        bottom: 0,
        trailing: 16
    )
    private let cornerRadius: CGFloat = NookDesign.Tab.radius

    // The main action carries Vega's accent, and a button that cannot be pressed is plainly faded.
    private var backgroundColor: Color {
        switch variant {
        case .primary: return isEnabled ? NookDesign.Surface.accent : NookDesign.Surface.fill
        case .secondary: return NookDesign.Surface.fill
        case .danger: return NookDesign.Surface.fill
        }
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary: return isEnabled ? .white : .primary
        case .secondary: return .primary
        case .danger: return NookDesign.Surface.danger   // red words on the normal button, never a red fill
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            if iconPosition == .leading, let icon = icon {
                icon
            }

            configuration.label
                .font(NookDesign.Font.body)

            if iconPosition == .trailing, let icon = icon {
                icon
            }
        }
        .padding(padding)
        .frame(minHeight: 32)
        .background(backgroundColor)
        .foregroundColor(foregroundColor)
        .clipShape(NookDesign.Radius.shape(cornerRadius))
        .opacity(isEnabled ? 1 : 0.4)
        .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
        .animation(NookDesign.Motion.fastSpatial, value: configuration.isPressed)
    }
}

/// A keyboard shortcut hint (e.g. "esc", "tab"): plain text in a strong ink, with no box.
struct KeycapLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(NookDesign.Font.captionStrong)
            .foregroundStyle(.primary.opacity(0.8))
    }
}
