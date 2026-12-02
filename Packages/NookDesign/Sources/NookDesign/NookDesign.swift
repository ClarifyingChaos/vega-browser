// Licensed under GPL-3.0. See LICENSE.
//
//  NookDesign.swift
//  Nook
//
//  Single source of truth for radii, spacing, sizes, type, motion,
//  surfaces, and elevation. No literal radius, font size, shadow, or
//  animation duration may appear in the UI layer outside this file.
//

import CoreText
import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

public enum NookDesign {

    // MARK: - Radius (all continuous / squircle)

    public enum Radius {
        // One list: 4, 8, 10, 14, 18. A box holds rows of 10 with 4 around them (14); a panel with 8 (18).
        public static let xs: CGFloat = 4      // checkbox, keycap, tag
        public static let sm: CGFloat = 8      // controls of 24 pt or less: chip, small button
        public static let md: CGFloat = 10     // rows, buttons, fields, icon buttons, tiles
        public static let lg: CGFloat = 14     // boxes and bars: pinned box, cards, settings groups
        public static let xl: CGFloat = 18     // everything that floats: menu, pop-over, dialog, sheet, toast
        public static let xxl: CGFloat = 18    // the command bar floats too
        /// The website frame. Concentric with the macOS window corner (about 22) across the page inset.
        public static let page: CGFloat = 10  // FORK: 10 pt, measured in Arc (was 14)

        public static func shape(_ radius: CGFloat) -> RoundedRectangle {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
        }
    }

    // MARK: - Spacing

    public enum Spacing {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 6
        public static let md: CGFloat = 8
        public static let lg: CGFloat = 12
        public static let xl: CGFloat = 16
        public static let xxl: CGFloat = 20
        public static let xxxl: CGFloat = 24

        public static let sidebarInset: CGFloat = 8
        public static let favoriteGap: CGFloat = 8     // between favorite tiles
        public static let rowGap: CGFloat = 2
        public static let sectionGap: CGFloat = 8   // FORK: Arc's 8 pt between the address field and the favorites (was 10)
        public static let rowPadding: CGFloat = 8
        #if os(iOS)
        // Depth 5 at 20 would eat 100 of a 390pt phone row.
        public static let folderIndent: CGFloat = 16
        #else
        public static let folderIndent: CGFloat = 20
        #endif
        public static let sidebarTop: CGFloat = 46     // FORK: Arc's title band (was 52); its buttons are centred at 23 pt
        public static let trafficLights: CGFloat = 88  // leading space the traffic lights take in the title row
        public static let titleFade: CGFloat = 20      // trailing fade on long row titles
    }

    // MARK: - Browser Frame

    public enum Chrome {
        /// Window inset around web content. FORK: 8 pt, measured in Arc 1.172 (right, top, bottom; was 10).
        public static let pageInset: CGFloat = 8
        /// Arc's measured top and bottom (9 and 7 px in its window; the top reads 1 px less here, so 10).
        public static let pageInsetTop: CGFloat = 10
        public static let pageInsetBottom: CGFloat = 7
        public static let splitGap: CGFloat = pageInset
    }

    // MARK: - Size

    public enum Size {
        #if os(iOS)
        public static let row: CGFloat = 44
        #else
        public static let row: CGFloat = 32
        #endif
        public static let iconButton: CGFloat = 28
        public static let favoriteTile: CGFloat = 48   // tiles are 10 pt corner, 8 apart
        public static let bar: CGFloat = 40             // find, zoom, toast, translate, PDF
        public static let barControl: CGFloat = 32      // what a bar holds
        public static let menuRow: CGFloat = 32        // a menu's rows, site controls' rows, command results
        public static let favoriteBorder: CGFloat = 2  // the selected favorite's edge
        public static let favoriteGlowScale: CGFloat = 2   // pixels per point of the blurred favicon behind a tile
        public static let favoriteGlowBlur: CGFloat = 0.25 // its blur radius as a fraction of the tile
        public static let themeKnob: CGFloat = 56      // the theme editor's noise knob
        public static let favicon: CGFloat = 16
        public static let essentialsTile: CGFloat = 44
        public static let essentialsFavicon: CGFloat = 20
        public static let favoriteFavicon: CGFloat = 16  // FORK: Arc's favorite icon size (measured in Arc 1.172)
        public static let navRow: CGFloat = 28
        #if os(iOS)
        // The floating bar's control row. 50 clears the 44pt touch minimum with
        // room for the field's own inset.
        public static let bottomBar: CGFloat = 50
        #else
        public static let bottomBar: CGFloat = 40
        #endif
        public static let spaceIcon: CGFloat = 14      // switcher and header symbol
        public static let rowGlyph: CGFloat = 13       // inline glyphs in a row: audio, lock, chevron
        public static let rowButton: CGFloat = 20      // hover-only close/unload button in a row
        public static let cornerButton: CGFloat = 14   // button tucked into a tile corner, kept off the tile's centre
        public static let hairlineWidth: CGFloat = 1   // 1pt rule
        public static let loadBar: CGFloat = 2         // page load progress along the top of Peek and the mini window
        public static let waveAmplitude: CGFloat = 3   // peak of the separator's working wave
        public static let waveLength: CGFloat = 56     // one full cycle of that wave
        public static let dropTail: CGFloat = 100      // empty drop target height below the last row
        public static let dialogMaxWidth: CGFloat = 500
        public static let chromeControl: CGFloat = 36  // title row, URL bar and search field height
        public static let pipSkip: CGFloat = 48        // PiP skip buttons, as in the system PiP window
        public static let pipPlay: CGFloat = 64        // PiP play/pause, as in the system PiP window
        public static let pipScrub: CGFloat = 4        // PiP scrubber track
        public static let spaceTarget: CGFloat = 32    // space switcher button
        public static let libraryList: CGFloat = 420   // preferred width of the library's History and Downloads
        public static let librarySpaces: CGFloat = 840 // ...and of its Spaces page
        public static let libraryMin: CGFloat = 417    // narrowest the library gets, whatever the window
        public static let libraryEdgeGap: CGFloat = 56 // window width the library leaves uncovered

        // Settings
        public static let settingsChip: CGFloat = 22           // tinted icon chip in the settings sidebar
        public static let settingsIcon: CGFloat = 32           // icon tile in a settings list row
        public static let statusDot: CGFloat = 8               // inline state dot in a settings row
        public static let fieldNarrow: CGFloat = 100           // numeric field, inline progress bar
        public static let textEditorHeight: CGFloat = 200      // multi-line editor, scrolling value box

        // Sheet scale, smallest to largest
        public static let sheetSmallWidth: CGFloat = 450       // single-record editor
        public static let sheetSmallHeight: CGFloat = 360
        public static let sheetMediumWidth: CGFloat = 600      // record detail
        public static let sheetMediumHeight: CGFloat = 500
        public static let sheetLargeWidth: CGFloat = 800       // data management browser
        public static let sheetLargeHeight: CGFloat = 600
    }

    /// Sidebar navigation/footer controls, sized independently of inline row actions.
    public enum SidebarChrome {
        /// Resize indicator colors for a space with no custom palette.
        public static let defaultResizeLight = Color(.sRGB, red: 130 / 255, green: 149 / 255, blue: 247 / 255)
        public static let defaultResizeDark = Color(.sRGB, red: 145 / 255, green: 153 / 255, blue: 172 / 255)
        public static let icon: CGFloat = 16   // FORK: Arc's title-row glyph, measured side by side (was 15)
        public static let button: CGFloat = 32   // FORK: Arc's 32 pt title-row and bottom-bar buttons (was 30)
        public static let gap: CGFloat = 2
        public static let trafficLightsInset: CGFloat = 77   // FORK: Arc's toggle starts 3 pt past the zoom button, which ends at 74
        public static let footerSideReserve: CGFloat = 66
    }

    /// The user's sidebar icon size, read from the global defaults domain where System Settings
    /// writes it (1 small, 2 medium, 3 large). Read when a row lays out; a change applies as rows redraw.
    public enum SidebarSize: Int {
        case small = 1, medium = 2, large = 3

        public static var current: SidebarSize {
            SidebarSize(rawValue: UserDefaults.standard.integer(forKey: "NSTableViewDefaultSizeMode")) ?? .medium
        }

        var rowHeight: CGFloat { switch self { case .small: 32; case .medium: 36; case .large: 40 } }
        var titleSize: CGFloat { switch self { case .small: 12; case .medium: 13; case .large: 15 } }
    }

    /// Sidebar tab cards. Keep these separate from general chrome/control sizing.
    public enum Tab {
        // FORK: row height and title size follow System Settings > Appearance > Sidebar icon
        // size (HIG, Sidebars: macOS). Medium, the default, keeps Nook's own 36 pt card.
        // shortcut: read when a row lays out and never observed, so a change shows once rows redraw
        // (hover, scroll, relaunch). Upgrade by observing the key if people change it while running.
        public static var height: CGFloat { SidebarSize.current.rowHeight }
        public static let verticalInset: CGFloat = 2
        public static var stride: CGFloat { height + verticalInset * 2 }
        // FORK: one set of rules for corners and space. A shape around a row shares its centre (radius plus the
        // gap); an icon sits as far from the side as from the top; words keep the space above their capitals, plus
        // what a rounded end takes.
        public static let radius: CGFloat = 10
        public static let folderRadius: CGFloat = radius + Spacing.xs
        /// A pop-up, dialog or floating panel: a control's corner plus the 8 pt around it.
        public static let panelRadius: CGFloat = radius + Spacing.md
        /// Added above and below a folder's rows, to the card's own inset, so the folder's gap is even all round.
        public static let folderPad: CGFloat = Spacing.xs - verticalInset
        /// A favicon from the side, and the title after it.
        public static var iconInset: CGFloat { (height - Size.favicon) / 2 }
        /// A close or unload button from the side.
        public static var buttonInset: CGFloat { (height - Size.rowButton) / 2 }
        /// A title from the end it runs to.
        public static var textInset: CGFloat { textInset(height: height, fontSize: SidebarSize.current.titleSize) }
        public static func textInset(height: CGFloat, fontSize: CGFloat) -> CGFloat {
            #if canImport(AppKit)
            let capitals = NookDesign.Font.appKit(fontSize).capHeight
            #else
            let capitals = (UIFont(name: NookDesign.Font.family, size: fontSize) ?? .systemFont(ofSize: fontSize)).capHeight
            #endif
            // The average depth a rounded end cuts from the box: r(1 − π/4), scaled by how much of the end is round.
            return (height - capitals) / 2 + radius * (1 - .pi / 4) * radius / (height / 2)
        }
        public static var font: SwiftUI.Font { NookDesign.Font.ui(SidebarSize.current.titleSize) } // tab title; FORK: Arc's regular weight (was medium)
        public static let pressScale: CGFloat = 0.985
        public static let dragScale: CGFloat = 1.025
        public static let dragOpacity: Double = 0.96
        public static let previewPadding: CGFloat = 12
        public static let liftShadowRadius: CGFloat = 8
        public static let liftShadowY: CGFloat = 3
        public static let liftShadowOpacity: Double = 0.20
        public static let dropIndicatorHeight: CGFloat = 2
    }

    // MARK: - Type

    public enum Font {
        /// Vega's typeface, Manrope (SIL OFL, in Resources), registered the first time any text asks for it.
        public static let family: String = {
            #if SWIFT_PACKAGE // scripts/run-checks.py builds this file alone, with no bundle
            if let url = Bundle.module.url(forResource: "Manrope", withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
            #endif
            return "Manrope"
        }()

        /// Words in Vega's typeface. Symbols and monospaced text keep the system's.
        public static func ui(_ size: CGFloat, _ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            .custom(family, fixedSize: size).weight(weight)
        }

        #if os(macOS)
        /// The same for AppKit views.
        public static func appKit(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
            let descriptor = NSFontDescriptor(fontAttributes: [.family: family, .traits: [NSFontDescriptor.TraitKey.weight: weight]])
            return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size, weight: weight)
        }
        #endif

        public static let hero = ui(48, .semibold)        // empty-state glyphs only
        public static let display = ui(28, .semibold)     // empty-state titles
        public static let titleLarge = ui(20, .semibold)  // panel titles
        public static let heading = ui(17, .semibold)     // settings pane title, dialog title
        public static let errorTitle = SwiftUI.Font.system(size: 22, weight: .bold, design: .rounded) // load error page title
        public static let title = ui(15, .semibold)       // palette input, toast title
        public static let label = ui(13, .semibold)       // space name, folder name
        public static let body = ui(13, .medium)          // tab title, menu item, settings row
        public static let bodyRegular = ui(13, .regular)  // paragraphs, descriptions
        public static let secondary = ui(12, .medium)     // URL bar, popup button
        public static let caption = ui(11, .medium)       // counts, shortcuts, subtitles
        public static let captionStrong = ui(11, .semibold) // section headers
        public static let micro = ui(10, .semibold)       // badges only; 10 pt is the macOS minimum (HIG, Typography)
        public static let mono = SwiftUI.Font.system(size: 12, weight: .regular, design: .monospaced) // developer bar address
    }

    // MARK: - Motion

    public enum Motion {
        /// With Reduce Motion on, every animation here is instant (HIG, Motion). Read each time one
        /// is used, so turning the setting on or off applies at once.
        private static func adapt(_ animation: Animation) -> Animation {
            #if os(macOS)
            #if DEBUG
            // For testing: `defaults write <bundle id> dev.slowMotion -float 10` plays every animation ten times slower, so a
            // frame-by-frame capture can see its middle. Debug builds only.
            let slow = UserDefaults.standard.double(forKey: "dev.slowMotion")
            if slow > 1, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return animation.speed(1 / slow) }
            #endif
            return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .linear(duration: 0) : animation
            #else
            animation
            #endif
        }

        // Vega's own motion: everything eases in and out, so it starts gently, travels, and lands gently, with no bounce.
        // Two curves: `ease` for small things (a hover, a row, a switch) and `glide` for large ones (a panel, a dialog, the
        // sidebar), which leaves slower and settles slower. Durations follow size: the bigger the move, the longer.
        private static func ease(_ seconds: Double) -> Animation { adapt(Animation.timingCurve(0.4, 0, 0.2, 1, duration: seconds)) }
        private static func glide(_ seconds: Double) -> Animation { adapt(Animation.timingCurve(0.45, 0, 0.15, 1, duration: seconds)) }
        public static var fastEffects: Animation { ease(0.15) }       // hover, press, small colour changes
        public static var defaultEffects: Animation { ease(0.22) }    // fades of larger things
        public static var slowEffects: Animation { ease(0.32) }       // full-panel fades
        public static var fastSpatial: Animation { ease(0.22) }       // small things moving: a row, a switch, a chip
        public static var defaultSpatial: Animation { glide(0.34) }   // panels, reveal, fold
        public static var slowSpatial: Animation { glide(0.5) }       // the largest moves

        public static var tabReorder: Animation { fastSpatial }
        public static let tabCloseDuration: TimeInterval = 0.20
        public static var tabClose: Animation { adapt(Animation.easeOut(duration: tabCloseDuration)) }
        public static let tabLandingDuration: TimeInterval = 0.10
        public static var quick: Animation { fastEffects }      // hover, press
        /// A highlight under the pointer shows at once; only leaving fades.
        public static func hover(_ isOn: Bool) -> Animation? { isOn ? nil : quick }
        public static let standardDuration: TimeInterval = 0.22          // `standard`, for AppKit animations
        public static var standard: Animation { defaultSpatial }    // selection, reveal, fold
        public static var settle: Animation { adapt(Animation.smooth(duration: 0.6)) }       // the separator wave rising and flattening
        public static let pulseDuration: TimeInterval = 0.5              // one fade of `nookPulse`, down or back up
        public static let pulse = Animation.easeInOut(duration: pulseDuration).repeatForever(autoreverses: true)
        public static let pulseDim: Double = 0.4                          // opacity at the bottom of a pulse
        public static let wavePeriod: TimeInterval = 1.6                 // seconds for the wave to travel one cycle
        public static var flight: Animation { adapt(Animation.easeIn(duration: 0.6)) }       // a download flying from the page to its button
        // The floating sidebar: a long glide with no bounce, and a short wait before it leaves so a slip does not close it.
        public static var floatIn: Animation { slowSpatial }
        public static var floatOut: Animation { defaultSpatial }
        public static let floatLinger: TimeInterval = 0.18
        public static var spaceBlend: Animation { adapt(Animation.smooth(duration: 0.35)) }   // the window colour, with the space pager
        public static let spaceBlendDuration: TimeInterval = 0.35
        /// Critically damped, so it never overshoots and a new move can interrupt it: for what a hand drives (drag reorder,
        /// gestures) and what opens in front of you (palette, dialog, toast).
        public static var spring: Animation { adapt(Animation.spring(response: 0.38, dampingFraction: 1)) }
        public static var pageSettle: Animation { adapt(Animation.spring(response: 0.25, dampingFraction: 1)) }  // the space pager's settle, so the dots land with the pages
        public static let librarySpring = Spring(response: 0.25, dampingRatio: 1)   // library open, close and release, the pager's spring
        public static let libraryRubberBand: CGFloat = 0.55              // resistance past fully open
        public static let libraryVelocityWindow: TimeInterval = 0.1      // swipe samples older than this are dropped from the velocity
        public static let swipeAxisLock: CGFloat = 10                    // points of travel before a swipe commits to an axis
        public static let swipeIdleTimeout: TimeInterval = 1             // a tracked swipe with no event this long is over
    }

    // MARK: - Surface

    public enum Surface {
        // FORK: these three follow Increase Contrast (HIG, Accessibility); same look otherwise.
        public static let fill = contrastAware(0.045, light: 0.095, increased: 0.12)          // idle tile
        public static let hover = contrastAware(0.09, light: 0.14, increased: 0.18)          // row or button under the pointer
        public static let fillPressed = contrastAware(0.08, light: 0.16, increased: 0.2)
        /// A well sunk into the ground: the segmented control's tray, a bar's inner box.
        public static var well: Color { shade { dark, space in space.tone(.surface, dark ? 11 : 90) } }
        /// The chosen segment in a well: lighter than the well in either appearance.
        public static var segment: Color { shade { dark, space in space.tone(.surface, dark ? 31 : 100) } }
        /// A step above the ground: buttons, tiles, boxes.
        public static var lift: Color { shade { dark, space in space.tone(.surface, dark ? 24 : 98) } }
        /// What a button, chip or field takes on a box, which is `lift` itself.
        public static var bright: Color { shade { dark, space in space.tone(.surface, dark ? 36 : 92) } }
        /// A place to type or choose: the address bar, text fields, selects.
        public static var field: Color { shade { dark, space in space.tone(.surface, dark ? 31 : 100) } }
        public static var fieldHover: Color { shade { dark, space in space.tone(.surface, dark ? 36 : 92) } }
        // Vega's own windows and controls, all shades of the space in front (`VegaTheme`).
        /// The page of a window such as Settings, its sidebar and the row chosen there.
        public static var page: Color { shade { dark, space in space.tone(.surface, dark ? 17 : 94) } }
        public static var side: Color { shade { dark, space in space.tone(.surface, dark ? 11 : 90) } }
        public static var chosen: Color { shade { dark, space in space.tone(.selection, dark ? 38 : 84) } }
        /// Words and icons on `chosen`.
        public static var onChosen: Color { shade { dark, space in space.tone(.selection, dark ? 96 : 10) } }
        /// A floating card on that page.
        public static var raised: Color { shade { dark, space in space.tone(.surface, dark ? 24 : 98) } }
        /// A box of rows on the page.
        public static var card: Color { raised }
        /// Switches, main buttons, ticks and selection. The system's accent colour never replaces it.
        public static var accent: Color { shade { _, space in space.tone(.accent, 45) } }

        /// Resolved per appearance. The space is read now, so a view that draws with one redraws when it changes.
        private static func shade(_ colour: @escaping @Sendable (Bool, Color) -> Color) -> Color {
            let space = VegaTheme.shared.accent
            #if os(macOS)
            return Color(nsColor: NSColor(name: nil) { appearance in
                NSColor(colour(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, space))
            })
            #else
            return colour(true, space)
            #endif
        }
        public static let tintOpacity: Double = 0.18                       // accent-tinted control: chosen chip, own chat message
        public static let mediaScrim = Color.black.opacity(0.35)           // controls over video
        public static let hairline = contrastAware(0.08, light: 0.16, increased: 0.5)
        public static let track = contrastAware(0.2, light: 0.22, increased: 0.4)   // an off switch, an unfilled bar
        /// Dim behind a modal panel such as the command palette (HIG: dim to focus).
        public static let modalDim: Double = 0.18
        public static let unloadedOpacity: Double = 1   // FORK: Arc does not dim sleeping tabs (was 0.55)

        /// The label color at `normal` opacity, or `increased` when the user turns on Increase
        /// Contrast. Resolved per appearance, so it also flips with light and dark.
        /// `light` is the stronger value a light appearance needs: dark ink at the same opacity as light ink reads far
        /// fainter against a pale sidebar.
        static func contrastAware(_ normal: Double, light: Double? = nil, increased: Double) -> Color {
            #if os(macOS)
            Color(nsColor: NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
                let high = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
                let dark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
                let base = dark ? normal : (light ?? normal)
                return NSColor.labelColor.withAlphaComponent(NSColor.labelColor.alphaComponent * (high ? increased : base))
            })
            #else
            Color.primary.opacity(normal)
            #endif
        }
        /// A selected favorite tile's fill, as Arc draws it: white, halved in an inactive window.
        public static func favoriteSelectedFill(dark: Bool, dimmed: Bool) -> Color {
            Color.white.opacity((dark ? 0.45 : 0.8) * (dimmed ? 0.5 : 1))
        }
        /// Opacity of the blurred favicon behind a favorite tile.
        public static func favoriteGlowOpacity(dark: Bool, hovered: Bool, dimmed: Bool) -> Double {
            if dimmed { return 0 }
            return dark ? (hovered ? 0.3 : 0.2) : (hovered ? 0.1 : 0)
        }
        public static let favoriteDimmedBorderOpacity: Double = 0.2
        public static let dropBorderIdle = Color.secondary.opacity(0.3)    // dashed empty-state drop target
        public static let dropBorderActive = Color.primary.opacity(0.4)    // dashed drop target while dragging
        /// Destructive action fill. Kept at the value the dialog buttons shipped with.
        /// The one red, for words and icons that destroy something. Never a fill.
        public static var danger: Color { shade { dark, space in dark ? Color(hex: "#FF6B61") : space.tone(.danger, 42) } }
        /// What a destructive menu row takes under the pointer.
        public static let dangerTint = Color(hex: "#FF6B61").opacity(0.3)
        public static let scrim = Color.black.opacity(0.5)                 // modal dimming behind a dialog
        public static let privateTint = Color(red: 0.36, green: 0.22, blue: 0.62).opacity(0.38) // private window chrome
        /// The neutral accent a private window's chrome uses in place of a space's. Keep in step
        /// with `SpaceGradient.incognito`, which is the persisted form of the same color.
        public static let incognitoAccent = Color(hex: "#8E8E93")
        /// The Agent space's fixed identity, amber to magenta: its chrome, switcher icon, and the
        /// frame around its pages. No space accent comes close, so it never reads as a user space.
        public static let agentColors = [Color(hex: "#FFB000"), Color(hex: "#FF5A1F"), Color(hex: "#E5177E")]
        public static let agentGradient = LinearGradient(
            colors: agentColors, startPoint: .topLeading, endPoint: .bottomTrailing)
        public static let agentChromeOpacity: Double = 0.45   // over the sidebar's own background
        public static let agentIconInactiveOpacity: Double = 0.4  // switcher icon while another space is open
        /// Setup's own colour, a deep blue whatever the space.
        public static let onboardingAccent = Color(hex: "#2F5FC4")
        /// Onboarding's fixed backdrop: that blue as a soft mesh, lightest at the top left. The stages draw
        /// white text on it, so it stays dark in either appearance.
        public static let onboardingBackdrop = MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.6, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: [
                Color(hex: "#3D5C9E"), Color(hex: "#1F3A72"), Color(hex: "#152A57"),
                Color(hex: "#213F7A"), Color(hex: "#182F62"), Color(hex: "#101F44"),
                Color(hex: "#0D1A38"), Color(hex: "#0A142C"), Color(hex: "#060D1F"),
            ])
        public static let grainOpacity: Double = 0.08         // film grain over a fixed backdrop
        /// A space theme's noise at the knob's maximum: as faint as Arc's, about 6% of the ground's own brightness.
        public static func themeGrainOpacity(dark: Bool) -> Double { dark ? 0.06 : 0.14 }
        /// A space theme's color over the blurred desktop: mostly see-through at the slider's
        /// left end, nearly solid at its right.
        public static func themeTintOpacity(intensity: Double) -> Double { 0.3 + 0.62 * intensity }
        public static let agentFrameWidth: CGFloat = 3        // frame around the Agent space's page

        #if os(macOS)
        public static var windowBackground: Color { page }
        /// Link preview cards, in the space's colour like every floating card.
        public static var previewCard: Color { raised }
        /// The chosen row.
        public static var selection: Color { chosen }
        #else
        public static var windowBackground: Color { page }
        public static let selection = Color.primary.opacity(0.1)
        public static var previewCard: Color { raised }
        #endif

        /// Sidebar/window chrome fill: the space accent fading to the system window background.
        /// The top stop is a tint, not the raw accent, so it reads as light/washed out for every
        /// color. Inactive windows blend further toward that background, approximating the dimming
        /// NSVisualEffectView.followsWindowActiveState used to give the old blur for free.
        public static func containerGradient(accent: Color, isActive: Bool) -> LinearGradient {
            let topBlend = isActive ? 0.55 : 0.8
            #if os(macOS)
            let base = NSColor(accent)
            let lightTop = 0.36
            let darkTop = topBlend - 0.17
            let end = Color(nsColor: NSColor(name: nil) { appearance in
                guard appearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua else {
                    var color = NSColor.windowBackgroundColor
                    appearance.performAsCurrentDrawingAppearance {
                        let window = NSColor.windowBackgroundColor
                        color = window.blended(withFraction: 0.12, of: base) ?? window
                    }
                    return color
                }
                return NSColor.white.blended(withFraction: 0.14, of: base) ?? .white
            })
            // Blend per appearance: `blended` freezes `.windowBackgroundColor` to whatever
            // appearance is current when the body runs, which flips the top light/dark.
            let top = Color(nsColor: NSColor(name: nil) { appearance in
                if appearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua {
                    return base.blended(withFraction: isActive ? lightTop : lightTop + 0.3, of: .white) ?? base
                }
                var color = base
                appearance.performAsCurrentDrawingAppearance {
                    color = base.blended(withFraction: darkTop, of: .windowBackgroundColor) ?? base
                }
                return color
            })
            #else
            // ponytail: iOS not built yet; NSColor.blended(withFraction:of:) has no UIKit
            // equivalent. Flat opacity tint stands in until an iOS window chrome exists.
            let top = accent.opacity(1 - topBlend)
            let end = windowBackground
            #endif
            return LinearGradient(colors: [top, end], startPoint: .top, endPoint: .bottom)
        }
    }

    // MARK: - Elevation

    public enum Elevation {
        case raised    // hairline + tight shadow: active row, tile, settings group
        case pressed   // a pressed tile
        case floating  // menu, pop-over, bar, toast, tooltip
        case dialog    // dialog, sheet, command bar, dragged tab
        case dragged   // a dragged window piece
        case flat      // no shadow; for conditional elevation

        /// How far it falls, how soft it is and how dark: levels 0 to 5.
        var shadow: (y: CGFloat, blur: CGFloat, opacity: Double) {
            switch self {
            case .flat: (0, 0, 0)
            case .raised: (1, 3, 0.15)
            case .pressed: (2, 8, 0.18)
            case .floating: (6, 18, 0.22)
            case .dialog: (10, 28, 0.26)
            case .dragged: (16, 44, 0.32)
            }
        }
    }
}

// MARK: - View helpers

private struct NookElevationModifier: ViewModifier {
    let level: NookDesign.Elevation

    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(level.shadow.opacity), radius: level.shadow.blur / 2, y: level.shadow.y)
    }
}

public extension View {
    func nookElevation(_ level: NookDesign.Elevation) -> some View {
        modifier(NookElevationModifier(level: level))
    }
}

public extension View {
    /// Vega's look for what sets none of its own: its font for text and its progress. For the root of each view
    /// tree: a new window, panel or hosting view starts one.
    func vegaText() -> some View {
        environment(\.font, NookDesign.Font.bodyRegular).progressViewStyle(.vega).disclosureGroupStyle(.vega)
            .modifier(VegaRoot())
    }
}
