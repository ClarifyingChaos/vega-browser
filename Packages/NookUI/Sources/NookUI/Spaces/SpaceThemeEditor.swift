// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceThemeEditor.swift
//  NookUI
//
//  Edit Theme Color: a color canvas with one or two pucks, presets, gradients and
//  intensity. Every change writes through to the space, so the window recolors while you drag.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb

public struct SpaceThemeEditor: View {
    @Environment(TabsController.self) private var tabs

    let spaceID: UUID
    @State private var theme: SpaceTheme

    public init(space: SpaceRecord) {
        self.spaceID = space.id
        self._theme = State(initialValue: space.theme ?? SpaceTheme(accentHex: space.accentHex))
    }

    public var body: some View {
        SpaceThemePanel(theme: $theme)
            .onChange(of: theme) { _, newValue in
                tabs.setTheme(newValue, forSpace: spaceID)
            }
    }
}

/// The editor itself, over a theme it does not save: Create a Space edits one before the
/// space exists.
public struct SpaceThemePanel: View {
    @Environment(\.colorScheme) private var systemScheme
    @Binding var theme: SpaceTheme
    /// The color being changed: the one last touched.
    @State private var selected = 0

    public init(theme: Binding<SpaceTheme>) {
        self._theme = theme
    }

    private var isDark: Bool { systemScheme == .dark }
    private let box = NookDesign.Radius.shape(NookDesign.Tab.folderRadius)

    // A panel of 18 with 4 around boxes of 14, 4 between them.
    public var body: some View {
        VStack(spacing: NookDesign.Spacing.xs) {
            ThemeCanvas(theme: $theme, isDark: isDark, selected: $selected)
                .frame(height: 272)
            ThemeSwatches(point: $theme.points[min(selected, theme.points.count - 1)], spread: true)
                .padding(.horizontal, NookDesign.Spacing.md)
                .padding(.vertical, NookDesign.Spacing.lg)
                .background(box.fill(NookDesign.Surface.card))
            GradientPicker(theme: $theme, isDark: isDark, named: true)
                .padding(NookDesign.Spacing.lg)
                .background(box.fill(NookDesign.Surface.card))
            HStack(spacing: NookDesign.Spacing.xl) {
                Text("Intensity").font(NookDesign.Font.body)
                Spacer(minLength: 0)
                VegaSlider("Intensity", value: $theme.intensity).frame(width: 180)
            }
            .padding(.horizontal, NookDesign.Spacing.lg)
            .frame(height: 48)
            .background(box.fill(NookDesign.Surface.card))
        }
        .padding(NookDesign.Spacing.xs)
        .frame(width: 340)
        .environment(\.vegaOnBox, true)
    }
}

extension SpaceTheme {
    /// One of Arc's Drab presets at random, for a new space, so no two read alike by default.
    public static func randomPreset() -> SpaceTheme {
        ThemePresets.pages[1].randomElement().map { SpaceTheme(points: [$0.point]) } ?? SpaceTheme(points: [.center])
    }
}

// MARK: - Canvas

/// Also the Boost panel's color pad, which passes `showsControls: false` (no appearance or second color).
struct ThemeCanvas: View {
    @Binding var theme: SpaceTheme
    let isDark: Bool
    var showsControls = true
    @Binding var selected: Int

    @State private var dragging = false
    @State private var grabOffset: CGSize = .zero

    init(theme: Binding<SpaceTheme>, isDark: Bool, showsControls: Bool = true, selected: Binding<Int> = .constant(0)) {
        _theme = theme
        self.isDark = isDark
        self.showsControls = showsControls
        _selected = selected
    }

    private let puckSize: CGFloat = 40
    private let ringWidth: CGFloat = 4
    private let dotPitch: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            let area = proxy.size
            ZStack {
                NookDesign.Radius.shape(NookDesign.Tab.folderRadius)
                    .fill(NookDesign.Surface.well)
                dotGrid
                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
                ForEach(shownIndices, id: \.self) { index in
                    puck(Color(showsControls ? theme.colors(dark: isDark)[index] : SpaceTheme.puckColor(theme.points[index], dark: isDark)),
                         active: dragging && index == current, marked: index == current && shownIndices.count > 1)
                        .position(position(of: theme.points[index], in: area))
                        .zIndex(index == current ? 1 : 0)
                }
            }
            .contentShape(NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
            .gesture(drag(in: area))
            .overlay(alignment: .bottom) {
                if showsControls {
                    pointButtons
                        .padding(.bottom, NookDesign.Spacing.md)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Theme color")
    }

    private var dotGrid: some View {
        Canvas { context, size in
            let dot = CGSize(width: 1.5, height: 1.5)
            var path = Path()
            var y = dotPitch / 2
            while y < size.height {
                var x = dotPitch / 2
                while x < size.width {
                    path.addEllipse(in: CGRect(origin: CGPoint(x: x, y: y), size: dot))
                    x += dotPitch
                }
                y += dotPitch
            }
            context.fill(path, with: .color(.primary.opacity(0.14)))
        }
        .drawingGroup()
        .allowsHitTesting(false)
    }

    private var current: Int { min(selected, theme.points.count - 1) }

    /// Boost's pad shows only its one dot.
    private var shownIndices: [Int] { showsControls ? Array(theme.points.indices) : [0] }

    private func puck(_ fill: Color, active: Bool, marked: Bool) -> some View {
        Circle()
            .fill(fill)
            .overlay(Circle().strokeBorder(.white, lineWidth: ringWidth))
            .frame(width: puckSize, height: puckSize)
            .shadow(color: .black.opacity(0.25), radius: active ? 10 : 4, y: active ? 4 : 1)
            .overlay(Circle().strokeBorder(Color.primary, lineWidth: 2).padding(-4).opacity(marked ? 1 : 0))
            .scaleEffect(active ? 1.1 : 1)
            .animation(NookDesign.Motion.fastSpatial, value: active)
            .allowsHitTesting(false)
    }

    // MARK: Geometry

    /// Pucks travel inside an inset rect so a rim color never hangs off the canvas.
    private func inset(_ area: CGSize) -> CGRect {
        CGRect(origin: .zero, size: area).insetBy(dx: puckSize / 2 + 4, dy: puckSize / 2 + 4)
    }

    private func position(of point: SpaceTheme.Point, in area: CGSize) -> CGPoint {
        let rect = inset(area)
        return CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
    }

    private func point(at location: CGPoint, in area: CGSize) -> SpaceTheme.Point {
        let rect = inset(area)
        return SpaceTheme.Point(x: (location.x - rect.minX) / rect.width, y: (location.y - rect.minY) / rect.height)
    }

    private func drag(in area: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !dragging {
                    // A press on a puck takes it, keeping the offset from where it was grabbed; a press on empty canvas
                    // brings the chosen one to the pointer.
                    let near = shownIndices.map { ($0, position(of: theme.points[$0], in: area)) }
                        .map { ($0.0, $0.1, hypot($0.1.x - value.startLocation.x, $0.1.y - value.startLocation.y)) }
                        .filter { $0.2 <= puckSize / 2 }.min { $0.2 < $1.2 }
                    grabOffset = near.map { CGSize(width: $0.1.x - value.startLocation.x, height: $0.1.y - value.startLocation.y) } ?? .zero
                    if let near { selected = near.0 }
                    dragging = true
                    if near == nil {
                        withAnimation(NookDesign.Motion.fastSpatial) { theme.points[current] = point(at: value.location, in: area) }
                        return
                    }
                }
                let location = CGPoint(x: value.location.x + grabOffset.width, y: value.location.y + grabOffset.height)
                let moved = point(at: location, in: area), old = theme.points[current]
                // A press that moves nothing leaves a preset's lightness as it is.
                if hypot(moved.x - old.x, moved.y - old.y) > 0.001 { theme.points[current] = moved }
            }
            .onEnded { _ in dragging = false }
    }

    // MARK: Add / remove a color

    private var pointButtons: some View {
        CanvasBar {
            Button {
                withAnimation(NookDesign.Motion.fastSpatial) { _ = theme.points.remove(at: current) }
                selected = 0
            } label: { Image(systemName: "minus") }
                .disabled(theme.points.count <= 1)
                .vegaHelp("Remove this color").accessibilityLabel("Remove this color")
            Button {
                withAnimation(NookDesign.Motion.fastSpatial) { theme.addColor() }
                selected = theme.points.count - 1
            } label: { Image(systemName: "plus") }
                .disabled(theme.points.count >= SpaceTheme.maxPoints)
                .vegaHelp("Add a color").accessibilityLabel("Add a color")
        }
    }
}

/// A group of small buttons over the canvas.
private struct CanvasBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: NookDesign.Spacing.xxs) { content }
            .font(.system(size: 13, weight: .medium))
            .buttonStyle(CanvasButtonStyle())
            .padding(NookDesign.Spacing.xxs)
            .background(NookDesign.Radius.shape(NookDesign.Tab.radius).fill(.vegaPanel))
    }
}

private struct CanvasButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = NookDesign.Radius.shape(8)
        configuration.label
            .foregroundStyle(.secondary)
            .frame(width: 28, height: 28)
            .background(shape.fill(hovering && isEnabled ? NookDesign.Surface.hover : .clear))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.38)
            .onHover { hovering = $0 }
    }
}

// MARK: - Gradients

struct GradientPicker: View {
    @Binding var theme: SpaceTheme
    let isDark: Bool
    /// With each one's name under it; without, small tiles for a settings row.
    var named = false

    var body: some View {
        HStack(spacing: named ? NookDesign.Spacing.md : NookDesign.Spacing.lg) {
            ForEach(SpaceTheme.Style.allCases, id: \.self) { style in
                let chosen = theme.style == style, name = style.rawValue.capitalized
                let radius = named ? NookDesign.Tab.radius : NookDesign.Radius.md
                Button { withAnimation(NookDesign.Motion.standard) { theme.style = style } } label: {
                    VStack(spacing: NookDesign.Spacing.md) {
                        SpaceGradientFill(style: style, stops: stops(style))
                            .frame(width: named ? nil : 44, height: named ? 44 : 28)
                            .clipShape(NookDesign.Radius.shape(radius))
                            .overlay(NookDesign.Radius.shape(radius).strokeBorder(NookDesign.Surface.hairline))
                            .overlay(NookDesign.Radius.shape(radius + 4).strokeBorder(Color.primary, lineWidth: 2).padding(-4).opacity(chosen ? 1 : 0))
                        if named {
                            Text(name)
                                .font(NookDesign.Font.secondary.weight(chosen ? .semibold : .medium))
                                .foregroundStyle(chosen ? .primary : .secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(name)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .vegaHelp(name)
            }
        }
    }

    private func stops(_ style: SpaceTheme.Style) -> [Color] {
        var shown = theme
        shown.style = style
        return shown.stops(dark: isDark).map(Color.init)
    }
}

// MARK: - Presets

/// Arc's three preset pages of nine, stored there in Display P3 (`ColorPicker*1..9` in
/// ARC_SpaceStyleEditor). A preset sets the key color.
enum ThemePresets {
    struct Preset {
        let point: SpaceTheme.Point
        let swatch: Color
    }

    private static func color(_ r: Double, _ g: Double, _ b: Double) -> Preset {
        Preset(point: .init(rgb: ThemeRGB(displayP3: r, g, b), keepsTone: true), swatch: Color(.displayP3, red: r, green: g, blue: b))
    }

    private static func grey(_ v: Double) -> Preset {
        Preset(point: .init(x: 0.5, y: 0.5, tone: v), swatch: Color(.displayP3, white: v))
    }

    static let pages: [[Preset]] = [
        [(0.994, 0.984, 0.981), (0.985, 0.917, 0.951), (0.924, 0.825, 0.918), (0.968, 0.804, 0.822), (0.98, 0.882, 0.834),
         (0.996, 0.977, 0.906), (0.894, 0.988, 0.926), (0.88, 0.95, 0.984), (0.774, 0.776, 0.888)].map { color($0.0, $0.1, $0.2) },
        [(0.294, 0.231, 0.345), (0.384, 0.22, 0.337), (0.522, 0.267, 0.267), (0.655, 0.439, 0.282), (0.82, 0.706, 0.416),
         (0.804, 0.8, 0.659), (0.518, 0.659, 0.522), (0.204, 0.376, 0.294), (0.176, 0.267, 0.408)].map { color($0.0, $0.1, $0.2) },
        [1.0, 0.9, 0.8, 0.7, 0.5, 0.4, 0.2, 0.1, 0.0].map(grey),
    ]
}

/// A page of presets with an arrow each side, for one color.
struct ThemeSwatches: View {
    @Binding var point: SpaceTheme.Point
    /// Across the whole width, as in the dialog; a settings row packs them at its end.
    var spread = false
    @State private var page = 0

    private let swatchSize: CGFloat = 20

    var body: some View {
        HStack(spacing: spread ? 0 : NookDesign.Spacing.md) {
            arrow("chevron.left", to: page - 1)
            ForEach(ThemePresets.pages[page].indices, id: \.self) { index in
                if spread { Spacer(minLength: 0) }
                swatch(ThemePresets.pages[page][index])
                    .accessibilityLabel("Color \(index + 1)")
            }
            .id(page)
            .transition(.opacity)
            if spread { Spacer(minLength: 0) }
            arrow("chevron.right", to: page + 1)
        }
    }

    private func arrow(_ symbol: String, to target: Int) -> some View {
        Button {
            withAnimation(NookDesign.Motion.quick) { page = target }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: NookDesign.Size.rowGlyph, weight: .semibold))
        }
        .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.rowButton))
        .foregroundStyle(.secondary)
        .disabled(!ThemePresets.pages.indices.contains(target))
        .accessibilityLabel(target < page ? "Previous presets" : "Next presets")
    }

    private func swatch(_ preset: ThemePresets.Preset) -> some View {
        Button {
            withAnimation(NookDesign.Motion.fastSpatial) { point = preset.point }
        } label: {
            Circle()
                .fill(preset.swatch)
                .overlay(Circle().strokeBorder(NookDesign.Surface.hairline))
                .frame(width: swatchSize, height: swatchSize)
                .overlay(Circle().strokeBorder(Color.primary, lineWidth: 2).padding(-4)
                    .opacity(point == preset.point ? 1 : 0))
        }
        .buttonStyle(PressScaleStyle())
    }
}

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
    }
}
