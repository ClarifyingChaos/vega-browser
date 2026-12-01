// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceAccentPicker.swift
//  Nook
//
//  Preset swatches, then Vega's own picker for any other colour.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign

public struct SpaceAccentPicker: View {
    @Binding var selectedHex: String

    @State private var picking = false

    public init(selectedHex: Binding<String>) {
        self._selectedHex = selectedHex
    }

    private func isChosen(_ hex: String) -> Bool { hex.caseInsensitiveCompare(selectedHex) == .orderedSame }

    public var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            ForEach(SpaceAccent.presets, id: \.hex) { preset in
                swatch(Color(hex: preset.hex), chosen: isChosen(preset.hex), name: preset.name) { selectedHex = preset.hex }
            }
            #if os(macOS)
            swatch(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center),
                   chosen: !SpaceAccent.presets.contains { isChosen($0.hex) }, name: "Custom colour") { picking.toggle() }
                .sidebarPopup(isPresented: $picking, tint: .spacePanel(VegaTheme.shared.accent, dark: true), arrow: false) {
                    CustomColourPanel(selectedHex: $selectedHex)
                }
            #else
            ColorPicker("", selection: Binding(get: { Color(hex: selectedHex) }, set: { selectedHex = HSB($0).hex }),
                        supportsOpacity: false)
                .labelsHidden()
            #endif
        }
    }

    private func swatch(_ fill: some ShapeStyle, chosen: Bool, name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            NookDesign.Radius.shape(NookDesign.Tab.radius)
                .fill(fill)
                .frame(width: NookDesign.Size.iconButton, height: NookDesign.Size.iconButton)
                .padding(3)
                .overlay {
                    if chosen { NookDesign.Radius.shape(NookDesign.Tab.radius + 3).strokeBorder(Color.primary, lineWidth: 2) }
                }
                .padding(-3)
        }
        .buttonStyle(.plain)
        .vegaHelp(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

#if os(macOS)
/// A saturation and brightness field, a hue bar, the code, and the screen's magnifier.
private struct CustomColourPanel: View {
    @Binding var selectedHex: String
    @State private var colour: HSB
    @State private var code: String

    init(selectedHex: Binding<String>) {
        _selectedHex = selectedHex
        _colour = State(initialValue: HSB(Color(hex: selectedHex.wrappedValue)))
        _code = State(initialValue: selectedHex.wrappedValue.uppercased())
    }

    private static let knob: CGFloat = 20

    var body: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            pad("Saturation and brightness", height: 168,
                at: UnitPoint(x: colour.saturation, y: 1 - colour.brightness), shown: Color(hex: colour.hex)) {
                ZStack {
                    LinearGradient(colors: [.white, Color(hue: colour.hue, saturation: 1, brightness: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                }
            } move: { x, y in
                set { $0.saturation = x; $0.brightness = 1 - y }
            } nudge: { dx, dy in
                set { $0.saturation = clamp($0.saturation + dx * 0.05); $0.brightness = clamp($0.brightness - dy * 0.05) }
            }
            pad("Hue", height: 16, at: UnitPoint(x: colour.hue, y: 0.5),
                shown: Color(hue: colour.hue, saturation: 1, brightness: 1)) {
                LinearGradient(colors: (0...6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 1) },
                               startPoint: .leading, endPoint: .trailing)
            } move: { x, _ in
                set { $0.hue = min(x, 0.999) }
            } nudge: { dx, dy in
                set { $0.hue = min(clamp($0.hue + (dx - dy) / 72), 0.999) }
            }
            HStack(spacing: NookDesign.Spacing.md) {
                NookDesign.Radius.shape(NookDesign.Tab.radius).fill(Color(hex: colour.hex)).frame(width: 32, height: 32)
                    .overlay(NookDesign.Radius.shape(NookDesign.Tab.radius).strokeBorder(NookDesign.Surface.hairline))
                    .accessibilityHidden(true)
                TextField("#RRGGBB", text: $code)
                    .textFieldStyle(.vega)
                    .accessibilityLabel("Hex colour")
                    .onChange(of: code) { _, typed in
                        guard let hex = HSB.code(typed), hex != colour.hex else { return }
                        colour = HSB(Color(hex: hex))
                        selectedHex = hex
                    }
                Button {
                    NSColorSampler().show { picked in
                        guard let picked else { return }
                        // The pop-up may have closed while the magnifier was up, and a closed view's state keeps
                        // nothing, so the space gets the colour itself rather than what the state reads back.
                        let new = HSB(Color(nsColor: picked))
                        selectedHex = new.hex
                        colour = new
                        code = new.hex
                    }
                } label: { Image(systemName: "eyedropper") }
                    .buttonStyle(.vega)
                    .vegaHelp("Pick a colour from the screen")
                    .accessibilityLabel("Pick a colour from the screen")
            }
        }
        .padding(NookDesign.Spacing.lg)
        .frame(width: 272)
    }

    private func set(_ change: (inout HSB) -> Void) {
        change(&colour)
        code = colour.hex
        selectedHex = colour.hex
    }

    private func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }

    private func pad(_ name: String, height: CGFloat, at point: UnitPoint, shown: Color,
                     @ViewBuilder fill: () -> some View,
                     move: @escaping (Double, Double) -> Void, nudge: @escaping (Double, Double) -> Void) -> some View {
        let shape = NookDesign.Radius.shape(min(NookDesign.Tab.radius, height / 2))
        return fill()
            .frame(height: height)
            .clipShape(shape)
            .overlay {
                GeometryReader { box in
                    NookDesign.Radius.shape(NookDesign.Radius.md).fill(shown)
                        .overlay(NookDesign.Radius.shape(NookDesign.Radius.md).strokeBorder(.white, lineWidth: 3))
                        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                        .frame(width: Self.knob, height: Self.knob)
                        .position(x: point.x * box.size.width, y: point.y * box.size.height)
                        .allowsHitTesting(false)
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                            move(clamp(drag.location.x / box.size.width), clamp(drag.location.y / box.size.height))
                        })
                }
            }
            .focusable(interactions: .activate)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                switch press.key {
                case .leftArrow: nudge(-1, 0)
                case .rightArrow: nudge(1, 0)
                case .upArrow: nudge(0, -1)
                default: nudge(0, 1)
                }
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(colour.hex)
            .accessibilityAdjustableAction { nudge($0 == .increment ? 1 : -1, 0) }
    }
}
#endif
