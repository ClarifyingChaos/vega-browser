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
                Button { configuration.isOn.toggle() } label: {
                    Look.Radius.shape(Look.Tab.radius * scale)
                        .fill(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Look.Surface.track))
                        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                            Look.Radius.shape((Look.Tab.radius - 2) * scale)
                                .fill(.white)
                                .frame(width: 20 * scale, height: 20 * scale)
                                .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                                .padding(2 * scale)
                        }
                        .frame(width: 40 * scale, height: 24 * scale)
                        .contentShape(.focusEffect, Look.Radius.shape(Look.Tab.radius * scale))
                }
                .buttonStyle(.plain)
            }
            .opacity(isEnabled ? 1 : 0.4)
            .animation(Look.Motion.quick, value: configuration.isOn)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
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
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            } else {
                                Look.Radius.shape(Look.Radius.xs).strokeBorder(.secondary, lineWidth: 1.5)
                            }
                        }
                        .frame(width: 18, height: 18)
                    if labels != .hidden { configuration.label }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.4)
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

    public func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration, prominent: prominent) }

    private struct Drawn: View {
        let configuration: ButtonStyleConfiguration
        let prominent: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.controlSize) private var size
        @State private var hovering = false

        var body: some View {
            let small = size == .small || size == .mini
            let large = size == .large || size == .extraLarge
            let destructive = configuration.role == .destructive
            let shape = Look.Radius.shape(Look.Tab.radius)
            configuration.label
                .fontWeight(.semibold)
                .lineLimit(1)
                .foregroundStyle(prominent ? AnyShapeStyle(.white) : destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                .padding(.horizontal, small ? Look.Spacing.md : 14)
                .frame(minHeight: small ? 24 : large ? 40 : 32)
                .background {
                    if prominent { shape.fill(destructive ? AnyShapeStyle(Look.Surface.danger) : AnyShapeStyle(.tint)) }
                    else { shape.fill(Look.Surface.hover) }
                }
                .overlay { shape.fill(Color.primary.opacity(configuration.isPressed ? 0.16 : hovering && isEnabled ? 0.06 : 0)) }
                .contentShape(shape)
                .contentShape(.focusEffect, shape)
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { hovering = $0 }
        }
    }
}

public extension ButtonStyle where Self == VegaControlButtonStyle {
    static var vega: VegaControlButtonStyle { VegaControlButtonStyle(prominent: false) }
    static var vegaProminent: VegaControlButtonStyle { VegaControlButtonStyle(prominent: true) }
}

// MARK: - Text field

public struct VegaFieldStyle: TextFieldStyle {
    // The underscored requirement is SwiftUI's only way to a custom field style.
    public func _body(configuration: TextField<Self._Label>) -> some View { Frame(field: configuration) }

    private struct Frame<Field: View>: View {
        let field: Field
        @FocusState private var focused: Bool
        @Environment(\.controlSize) private var size

        var body: some View {
            let shape = Look.Radius.shape(Look.Tab.radius)
            field
                .textFieldStyle(.plain)
                .focused($focused)
                .padding(.horizontal, Look.Spacing.md + Look.Spacing.xxs)
                .frame(minHeight: size == .small || size == .mini ? 24 : 32)
                .background(shape.fill(Look.Surface.fill))
                .overlay(shape.strokeBorder(focused ? AnyShapeStyle(.tint) : AnyShapeStyle(Look.Surface.hairline), lineWidth: focused ? 2 : 1))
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
    @Environment(\.isEnabled) private var isEnabled

    public init(_ title: String, selection: Binding<Value>, @ViewBuilder content: () -> Content) {
        self.title = title
        _selection = selection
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
                                .fontWeight(.semibold)
                                .foregroundStyle(chosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                                .padding(.horizontal, Look.Spacing.lg)
                                .frame(minWidth: 32, minHeight: 28)
                                .background { if chosen { Look.Radius.shape(Look.Tab.radius).fill(.tint) } }
                                .contentShape(Look.Radius.shape(Look.Tab.radius))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(Look.Spacing.xs)
        .background(Look.Radius.shape(Look.Tab.folderRadius).fill(Look.Surface.fill))
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.4)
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

    private static let thumb = CGSize(width: 16, height: 20)

    public var body: some View {
        GeometryReader { box in
            let travel = max(1, box.size.width - Self.thumb.width)
            let fraction = (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(Look.Surface.track).frame(height: 6)
                Capsule().fill(.tint).frame(width: Self.thumb.width / 2 + travel * fraction, height: 6)
                Look.Radius.shape(Look.Radius.md).fill(.white)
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
        .opacity(isEnabled ? 1 : 0.4)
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
