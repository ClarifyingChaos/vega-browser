// Licensed under GPL-3.0. See LICENSE.
//
//  WindowButtons.swift
//  Nook
//
//  FORK: close, minimise and full screen drawn by Vega, for the looks the system's own buttons cannot take: glass,
//  shown only under the pointer, and stacked down the icons-only sidebar.
//

import AppKit
import SwiftUI
import NookUI
import NookDesign
import NookSettings
import NookWeb

struct WindowButtons: View {
    let style: WindowButtonStyle
    let vertical: Bool
    /// Close at the right end, for a row on the window's right.
    var mirrored = false
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.controlActiveState) private var activeState
    @State private var isHovering = false

    /// The size of the system's own buttons, so both looks sit alike.
    static let diameter: CGFloat = 14

    private struct Kind: Identifiable {
        let id: String
        let colour: Color
        let glyph: WindowGlyph.Mark
        let run: (NSWindow) -> Void
    }

    private static let kinds = [
        Kind(id: "Close", colour: Color(red: 1, green: 0.37, blue: 0.34), glyph: .close) { $0.performClose(nil) },
        Kind(id: "Minimise", colour: Color(red: 1, green: 0.74, blue: 0.18), glyph: .minimise) { $0.miniaturize(nil) },
        Kind(id: "Full Screen", colour: Color(red: 0.16, green: 0.78, blue: 0.25), glyph: .fullScreen) { $0.toggleFullScreen(nil) },
    ]

    var body: some View {
        // 23 pt from one centre to the next, as Vega places the system's.
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 11)) : AnyLayout(HStackLayout(spacing: 11))
        layout {
            ForEach(mirrored ? Self.kinds.reversed() : Self.kinds) { kind in
                Button {
                    if let window = windowState.window { kind.run(window) }
                } label: {
                    dot(kind)
                }
                .buttonStyle(.plain)
                // macOS has nothing to minimise a full screen window to.
                .disabled(kind.id == "Minimise" && windowState.window?.styleMask.contains(.fullScreen) == true)
                .accessibilityLabel(kind.id)
            }
        }
        // The whole group answers the pointer, with room around it, so hidden buttons are easy to find.
        .padding(NookDesign.Spacing.sm)
        .contentShape(Rectangle())
        .opacity(style == .onHover && !isHovering ? 0.001 : 1)
        .onHover { isHovering = $0 }
        .padding(-6)
    }

    @ViewBuilder
    private func dot(_ kind: Kind) -> some View {
        // Glass is clear until the pointer is on the group; an inactive window is grey, as the system's.
        let clear = style == .glass && !isHovering
        let idle = activeState == .inactive && !isHovering
            || kind.id == "Minimise" && windowState.window?.styleMask.contains(.fullScreen) == true
        Circle()
            .fill(clear ? Color.white.opacity(0.18) : (idle ? Color.gray.opacity(0.45) : kind.colour))
            .overlay(Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(clear ? 0.65 : 0.15), .black.opacity(0.25)], startPoint: .top, endPoint: .bottom),
                lineWidth: 0.8))
            .overlay {
                if isHovering {
                    WindowGlyph(mark: kind.glyph)
                        .stroke(Color.black.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            }
            .frame(width: Self.diameter, height: Self.diameter)
    }
}

/// The symbol inside a button, drawn about the circle's own centre: a font symbol sits on a text baseline and
/// landed off centre in a circle this small.
struct WindowGlyph: Shape {
    enum Mark { case close, minimise, fullScreen }
    let mark: Mark

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        // How far a stroke reaches from the centre; a diagonal reaches less each way.
        let arm = rect.width * 0.25, corner = rect.width * 0.19
        var path = Path()
        func line(_ dx: CGFloat, _ dy: CGFloat) {
            path.move(to: CGPoint(x: c.x - dx, y: c.y - dy))
            path.addLine(to: CGPoint(x: c.x + dx, y: c.y + dy))
        }
        switch mark {
        case .close: line(corner, corner); line(corner, -corner)
        case .minimise: line(arm, 0)
        case .fullScreen: line(arm, 0); line(0, arm)
        }
        return path
    }
}

extension View {
    /// Right-click on a sidebar button: icons and titles, or icons alone.
    func sidebarViewMenu(_ settings: NookSettingsService) -> some View {
        vegaContextMenu {
            ForEach([false, true], id: \.self) { iconsOnly in
                Button(iconsOnly ? "Icons Only" : "Icons and Titles") {
                    withAnimation(NookDesign.Motion.standard) { settings.sidebarIconsOnly = iconsOnly }
                }
                    // The keys belong to the view they would switch to.
                    .vegaShortcut(settings.sidebarIconsOnly != iconsOnly ? "toggle_sidebar_view" : nil)
            }
        }
    }

    /// Vega's buttons where the system's sit, on the sidebar's side; stacked, centred at the top of the icon sidebar.
    func windowButtons(_ style: WindowButtonStyle, stacked: Bool, onRight: Bool, shown: Bool = true) -> some View {
        overlay(alignment: onRight ? .topTrailing : .topLeading) {
            if shown {
                WindowButtons(style: style, vertical: stacked, mirrored: onRight && !stacked)
                    // Where the system's sit: the first centred 20 pt in, on the title row's centre line.
                    .padding(onRight ? .trailing : .leading,
                             stacked ? (SidebarWidth.rail - WindowButtons.diameter) / 2 : 20 - WindowButtons.diameter / 2)
                    .padding(.top, (NookDesign.Spacing.sidebarTop - WindowButtons.diameter) / 2)
                    .modifier(BelowMenuBar())
            }
        }
    }
}

private struct BelowMenuBar: ViewModifier {
    @Environment(\.menuBarCover) private var cover

    func body(content: Content) -> some View { content.padding(.top, cover) }
}

extension BrowserWindowState {
    /// Whether the sidebar is icons alone right now. Create a Space needs the full width, so it widens for that.
    func showsIconSidebar(_ settings: NookSettingsService) -> Bool {
        settings.sidebarIconsOnly && spaceDraftTheme == nil
    }

    /// The address bar sits above the page when asked for, and always beside the icon sidebar, which has no room for it.
    func showsAddressBarAbove(_ settings: NookSettingsService) -> Bool {
        settings.topBarAddressView || showsIconSidebar(settings)
    }

    /// The width the sidebar takes on screen: the icon sidebar's, whatever width is kept for the full one.
    func shownSidebarWidth(_ settings: NookSettingsService) -> CGFloat {
        showsIconSidebar(settings) ? SidebarWidth.rail : sidebarWidth
    }
}

