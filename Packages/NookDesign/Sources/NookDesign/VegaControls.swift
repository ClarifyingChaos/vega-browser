// Licensed under GPL-3.0. See LICENSE.
//
//  VegaControls.swift
//  NookDesign
//
//  Vega's own switches, checkboxes, buttons, fields, sliders and progress, in place of the ones macOS draws.
//  Each keeps the system control as its accessibility representation, so VoiceOver reads it as before. Their on state
//  shows in a window that is not key too, which AppKit's greys out (Vega's floating panels never take keys).
//

import SwiftUI

private typealias Look = NookDesign

public extension EnvironmentValues {
    /// True inside a box, which is the colour a button has outside one.
    @Entry var vegaOnBox = false
}

// MARK: - Switch and checkbox

public struct VegaSwitchStyle: ToggleStyle {
    public func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration) }

    private struct Drawn: View {
        let configuration: ToggleStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.labelsVisibility) private var labels
        @Environment(\.controlSize) private var size

        var body: some View {
            let scale: CGFloat = size == .small || size == .mini ? 0.8 : 1
            HStack(spacing: Look.Spacing.xxxl) {
                if labels != .hidden {
                    configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                }
                Button { configuration.isOn.toggle() } label: { Color.clear.frame(width: 40 * scale, height: 24 * scale) }
                    .buttonStyle(KnobStyle(on: configuration.isOn, scale: scale))
            }
            .opacity(isEnabled ? 1 : 0.38)
            .animation(Look.Motion.quick, value: configuration.isOn)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
        }
    }
}

/// The switch itself: Vega's 40 × 24 rounded track and white knob. Hover and press lay a halo round the knob, and a pressed
/// knob stretches, as Material 3's does.
private struct KnobStyle: ButtonStyle {
    let on: Bool
    let scale: CGFloat

    func makeBody(configuration: Configuration) -> some View { Knob(on: on, scale: scale, pressed: configuration.isPressed) }

    private struct Knob: View {
        let on: Bool
        let scale: CGFloat
        let pressed: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            // Scaled with the switch, so a small one keeps its shape (owner, 2026-12-21): fixed corners made it a pill.
            let track = Look.Radius.shape(Look.Tab.radius * scale)
            let stretch: CGFloat = pressed && isEnabled ? 4 * scale : 0
            let halo: Double = isEnabled ? (pressed ? 0.10 : hovering ? 0.08 : 0) : 0
            track
                .fill(on ? AnyShapeStyle(.tint) : AnyShapeStyle(Look.Surface.track))
                .overlay(alignment: on ? .trailing : .leading) {
                    Look.Radius.shape(Look.Radius.sm * scale)
                        .fill(.white)
                        .frame(width: 20 * scale + stretch, height: 20 * scale)
                        .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                        .background { Look.Radius.shape(Look.Tab.radius * scale).fill(Color.primary.opacity(halo)).padding(-6 * scale) }
                        .padding(2 * scale)
                }
                .frame(width: 40 * scale, height: 24 * scale)
                .contentShape(.focusEffect, track)
                .onHover { hovering = $0 }
                .animation(Look.Motion.fastSpatial, value: on)
                .animation(Look.Motion.fastSpatial, value: pressed)
                .animation(Look.Motion.fastEffects, value: hovering)
        }
    }
}

public struct VegaCheckboxStyle: ToggleStyle {
    public func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration) }

    private struct Drawn: View {
        let configuration: ToggleStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.labelsVisibility) private var labels

        var body: some View {
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: Look.Spacing.md) {
                    Look.Radius.shape(Look.Radius.xs)
                        .fill(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear))
                        .overlay {
                            if configuration.isOn {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            } else {
                                Look.Radius.shape(Look.Radius.xs).strokeBorder(.secondary, lineWidth: 1.5)
                            }
                        }
                        .frame(width: 16, height: 16)
                    if labels != .hidden { configuration.label }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.38)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox) }
        }
    }
}

public extension ToggleStyle where Self == VegaSwitchStyle {
    static var vega: VegaSwitchStyle { VegaSwitchStyle() }
}

public extension ToggleStyle where Self == VegaCheckboxStyle {
    static var vegaCheckbox: VegaCheckboxStyle { VegaCheckboxStyle() }
}

// MARK: - Button

/// A quiet fill, or the accent (the view's tint) for the main choice. A destructive one is named in red.
public struct VegaControlButtonStyle: ButtonStyle {
    let prominent: Bool
    /// A pop-up button sits in the field colour, as a place to choose.
    var select = false

    public func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration, prominent: prominent, select: select) }

    private struct Drawn: View {
        let configuration: ButtonStyleConfiguration
        let prominent: Bool
        let select: Bool
        @Environment(\.vegaOnBox) private var onBox
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.controlSize) private var size
        @State private var hovering = false

        var body: some View {
            let small = size == .small || size == .mini
            let large = size == .large || size == .extraLarge
            let destructive = configuration.role == .destructive
            let shape = Look.Radius.shape(small ? Look.Radius.sm : Look.Tab.radius)
            configuration.label
                .fontWeight(.medium)
                .lineLimit(1)
                .foregroundStyle(destructive ? AnyShapeStyle(Look.Surface.danger) : prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, select ? 10 : small ? 10 : 14)
                .frame(minHeight: small ? 24 : large ? 40 : 32)
                .background {
                    if prominent && !destructive { shape.fill(.tint) }
                    else { shape.fill(onBox ? Look.Surface.bright : select ? Look.Surface.field : Look.Surface.lift) }
                }
                .overlay { shape.fill(Color.primary.opacity(configuration.isPressed ? 0.10 : hovering && isEnabled ? 0.08 : 0)) }
                .contentShape(shape)
                .contentShape(.focusEffect, shape)
                .opacity(isEnabled ? 1 : 0.38)
                .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1)
                .animation(Look.Motion.fastSpatial, value: configuration.isPressed)
                .animation(Look.Motion.fastEffects, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

public extension ButtonStyle where Self == VegaControlButtonStyle {
    static var vega: VegaControlButtonStyle { VegaControlButtonStyle(prominent: false) }
    static var vegaProminent: VegaControlButtonStyle { VegaControlButtonStyle(prominent: true) }
    static var vegaSelect: VegaControlButtonStyle { VegaControlButtonStyle(prominent: false, select: true) }
}

/// A dialog's button: as wide as its share of the row, and always filled. `main` is the one Return presses.
public struct VegaDialogButtonStyle: ButtonStyle {
    var main = false
    @Environment(\.isEnabled) private var isEnabled

    public func makeBody(configuration: Configuration) -> some View {
        let destructive = configuration.role == .destructive, shape = Look.Radius.shape(Look.Tab.radius)
        configuration.label
            .font(Look.Font.ui(13, .semibold))
            .lineLimit(1)
            .foregroundStyle(destructive ? AnyShapeStyle(Look.Surface.danger) : main ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, Look.Spacing.lg)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(shape.fill(destructive ? Look.Surface.dangerTint : main ? Look.Surface.accent : Look.Surface.button))
            .overlay { shape.fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0)) }
            .contentShape(shape)
            .contentShape(.focusEffect, shape)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Look.Motion.fastSpatial, value: configuration.isPressed)
    }
}

public extension ButtonStyle where Self == VegaDialogButtonStyle {
    static var vegaDialog: VegaDialogButtonStyle { VegaDialogButtonStyle() }
    static var vegaDialogMain: VegaDialogButtonStyle { VegaDialogButtonStyle(main: true) }
}

/// A chip: one of a few suggestions or filters, 24 high.
public struct VegaChipStyle: ButtonStyle {
    let on: Bool

    public init(on: Bool) { self.on = on }

    public func makeBody(configuration: Configuration) -> some View {
        let shape = Look.Radius.shape(Look.Radius.sm)
        configuration.label
            .font(Look.Font.ui(12, on ? .semibold : .medium))
            .foregroundStyle(on ? .primary : .secondary)
            .padding(.horizontal, Look.Spacing.md)
            .frame(height: 24)
            .background(shape.fill(on ? Look.Surface.selection : Look.Surface.lift))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Look.Motion.fastSpatial, value: configuration.isPressed)
            .animation(Look.Motion.fastEffects, value: on)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Text field

public struct VegaFieldStyle: TextFieldStyle {
    // The underscored requirement is SwiftUI's only way to a custom field style.
    public func _body(configuration: TextField<Self._Label>) -> some View { Frame(field: configuration) }

    private struct Frame<Field: View>: View {
        let field: Field
        @FocusState private var focused: Bool
        @Environment(\.vegaOnBox) private var onBox
        @Environment(\.controlSize) private var size

        var body: some View {
            let shape = Look.Radius.shape(Look.Tab.radius)
            field
                .textFieldStyle(.plain)
                .focused($focused)
                .padding(.horizontal, Look.Spacing.md + Look.Spacing.xxs)
                .frame(minHeight: size == .small || size == .mini ? 24 : 32)
                .background(shape.fill(onBox ? Look.Surface.bright : Look.Surface.field))
                .overlay { if focused { shape.strokeBorder(.tint, lineWidth: 2) } }
                .animation(Look.Motion.fastEffects, value: focused)
        }
    }
}

public extension TextFieldStyle where Self == VegaFieldStyle {
    static var vega: VegaFieldStyle { VegaFieldStyle() }
}

// MARK: - Progress

/// A bar when the amount is known, else a turning arc.
public struct VegaProgressStyle: ProgressViewStyle {
    public func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration) }

    private struct Drawn: View {
        let configuration: ProgressViewStyleConfiguration
        @Environment(\.controlSize) private var size
        @State private var turned = false

        var body: some View {
            VStack(alignment: configuration.fractionCompleted == nil ? .center : .leading, spacing: Look.Spacing.sm) {
                configuration.label
                if let done = configuration.fractionCompleted {
                    GeometryReader { box in
                        Capsule().fill(Look.Surface.track)
                            .overlay(alignment: .leading) {
                                Capsule().fill(.tint).frame(width: box.size.width * min(max(done, 0), 1))
                            }
                    }
                    .frame(height: 6)
                    .accessibilityRepresentation { ProgressView(value: done).progressViewStyle(.linear) }
                } else {
                    let side: CGFloat = size == .mini ? 12 : size == .small ? 16 : 22
                    Circle().trim(from: 0, to: 0.7)
                        .stroke(.tint, style: StrokeStyle(lineWidth: side / 7, lineCap: .round))
                        .frame(width: side - side / 7, height: side - side / 7)
                        .frame(width: side, height: side)
                        .rotationEffect(.degrees(turned ? 360 : 0))
                        // A spinner says work goes on, so it turns with Reduce Motion too, as the system's does.
                        .onAppear { withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) { turned = true } }
                        .accessibilityRepresentation { ProgressView().progressViewStyle(.circular) }
                }
                configuration.currentValueLabel
            }
        }
    }
}

public extension ProgressViewStyle where Self == VegaProgressStyle {
    static var vega: VegaProgressStyle { VegaProgressStyle() }
}

// MARK: - Segments

/// A heading that folds what is under it away, with a quiet arrow in the text's colour.
public struct VegaDisclosureStyle: DisclosureGroupStyle {
    public func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: Look.Spacing.md) {
            Button { withAnimation(Look.Motion.spring) { configuration.isExpanded.toggle() } } label: {
                HStack(spacing: Look.Spacing.md) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                        .frame(width: 12)
                    configuration.label
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
            if configuration.isExpanded { configuration.content.padding(.leading, 12 + Look.Spacing.md) }
        }
    }
}

public extension DisclosureGroupStyle where Self == VegaDisclosureStyle {
    static var vega: VegaDisclosureStyle { VegaDisclosureStyle() }
}

/// Choices side by side, one chosen: tagged views, as a `Picker` takes them.
public struct VegaSegments<Value: Hashable, Content: View>: View {
    private let title: String
    @Binding private var selection: Value
    private let content: Content
    /// Choices share the full width given, instead of keeping their own.
    private let fills: Bool
    @Environment(\.isEnabled) private var isEnabled

    public init(_ title: String, selection: Binding<Value>, fills: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        _selection = selection
        self.fills = fills
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: Look.Spacing.xxs) {
            Group(subviews: content) { choices in
                ForEach(choices) { choice in
                    if let tag = choice.containerValues.tag(for: Value.self) {
                        let chosen = tag == selection
                        Button { selection = tag } label: {
                            choice
                                .lineLimit(1)
                                .fontWeight(chosen ? .semibold : .medium)
                                .foregroundStyle(chosen ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                                .padding(.horizontal, Look.Spacing.lg)
                                .frame(minWidth: 32, maxWidth: fills ? .infinity : nil, minHeight: 28)
                                .background { if chosen { Look.Radius.shape(Look.Tab.radius).fill(Look.Surface.segment).nookElevation(.raised) } }
                                .contentShape(Look.Radius.shape(Look.Tab.radius))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(Look.Spacing.xs)
        .background(Look.Radius.shape(Look.Tab.folderRadius).fill(Look.Surface.well))
        .fixedSize(horizontal: !fills, vertical: true)
        .opacity(isEnabled ? 1 : 0.38)
        .animation(Look.Motion.fastSpatial, value: selection)
        .accessibilityRepresentation { Picker(title, selection: $selection) { content }.pickerStyle(.segmented) }
    }
}

// MARK: - Slider

public struct VegaSlider: View {
    private let title: String
    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let step: Double?
    @Environment(\.isEnabled) private var isEnabled

    public init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double> = 0...1, step: Double? = nil) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
    }

    private static let thumb = CGSize(width: 20, height: 20)

    public var body: some View {
        GeometryReader { box in
            let travel = max(1, box.size.width - Self.thumb.width)
            let fraction = (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(Look.Surface.track).frame(height: 6)
                Capsule().fill(.tint).frame(width: Self.thumb.width / 2 + travel * fraction, height: 6)
                Look.Radius.shape(Look.Radius.sm).fill(.white)
                    .frame(width: Self.thumb.width, height: Self.thumb.height)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .offset(x: travel * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                set(range.lowerBound + (drag.location.x - Self.thumb.width / 2) / travel * (range.upperBound - range.lowerBound))
            })
        }
        .frame(height: Self.thumb.height)
        .opacity(isEnabled ? 1 : 0.38)
        // As the system's: focus only with keyboard navigation on, so a page does not open with its first slider ringed.
        .focusable(interactions: .activate)
        .onKeyPress(.leftArrow) { nudge(-1) }
        .onKeyPress(.rightArrow) { nudge(1) }
        .accessibilityRepresentation {
            if let step { Slider(value: $value, in: range, step: step) { Text(title) } }
            else { Slider(value: $value, in: range) { Text(title) } }
        }
    }

    private func set(_ new: Double) {
        guard isEnabled else { return }
        let snapped = step.map { range.lowerBound + ((new - range.lowerBound) / $0).rounded() * $0 } ?? new
        value = min(max(snapped, range.lowerBound), range.upperBound)
    }

    private func nudge(_ direction: Double) -> KeyPress.Result {
        set(value + direction * (step ?? (range.upperBound - range.lowerBound) / 20))
        return .handled
    }
}
