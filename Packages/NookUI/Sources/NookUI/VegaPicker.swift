// Licensed under GPL-3.0. See LICENSE.
//
//  VegaPicker.swift
//  NookUI
//
//  Vega's dropdown and segmented control, written like `Picker`: a title, a selection and tagged choices. The
//  system picker is its accessibility representation. A picker inside a menu stays a `Picker`.
//

import SwiftUI
import NookDesign

public struct VegaPicker<Value: Hashable, Content: View>: View {
    private let title: String
    @Binding private var selection: Value
    private let content: Content
    @Environment(\.vegaSegmented) private var segmented
    @Environment(\.labelsVisibility) private var labels

    public init(_ title: String, selection: Binding<Value>, @ViewBuilder content: () -> Content) {
        self.title = title
        _selection = selection
        self.content = content()
    }

    public var body: some View {
        if labels == .hidden || title.isEmpty { control }
        else { LabeledContent(title) { control } }
    }

    @ViewBuilder
    private var control: some View {
        if segmented { VegaSegments(title, selection: $selection) { content } }
        else {
            #if os(macOS)
            VegaDropdown(selection: $selection, content: content)
                .accessibilityRepresentation { Picker(title, selection: $selection) { content }.pickerStyle(.menu) }
            #else
            Picker(title, selection: $selection) { content }
            #endif
        }
    }
}

public extension View {
    /// The pickers inside show their choices side by side rather than in a dropdown.
    func vegaSegmented(_ segmented: Bool = true) -> some View { environment(\.vegaSegmented, segmented) }
}

private extension EnvironmentValues {
    @Entry var vegaSegmented = false
}

#if os(macOS)
private struct VegaDropdown<Value: Hashable, Content: View>: View {
    @Binding var selection: Value
    let content: Content
    @State private var open = false
    @Environment(\.self) private var environment

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: NookDesign.Spacing.md) {
                Group(subviews: content) { choices in
                    if let chosen = choices.first(where: { $0.containerValues.tag(for: Value.self) == selection }) {
                        chosen
                    }
                }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.vegaSelect)
        .fixedSize()
        .onKeyPress(.downArrow) { open = true; return .handled }
        .sidebarPopup(isPresented: $open, tint: environment.vegaPanelColour, arrow: false) {
            VegaChoices(selection: $selection, content: content) { open = false }
                .tint(environment.vegaPanelSelection)
        }
    }
}

/// The open dropdown. Arrows move, Return chooses; Escape and a click elsewhere close it, as for any Vega pop-up.
private struct VegaChoices<Value: Hashable, Content: View>: View {
    @Binding var selection: Value
    let content: Content
    let close: () -> Void
    /// The row the pointer or the arrows are on; nil shows the chosen one.
    @State private var marked: Value?
    @FocusState private var focused: Bool

    private static var rowHeight: CGFloat { NookDesign.Size.menuRow }
    private static var tallest: CGFloat { 320 }

    var body: some View {
        Group(subviews: content) { choices in
            let tags = choices.compactMap { $0.containerValues.tag(for: Value.self) }
            let height = CGFloat(tags.count) * Self.rowHeight + CGFloat(choices.count - tags.count) * 9 + CGFloat(choices.count - 1) * NookDesign.Spacing.xxs
            ScrollViewReader { list in
                ScrollView {
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                        ForEach(choices) { choice in
                            if let tag = choice.containerValues.tag(for: Value.self) {
                                row(choice, tag).id(tag)
                            } else {
                                Divider().padding(.vertical, NookDesign.Spacing.xs).padding(.horizontal, 10)
                            }
                        }
                    }
                }
                .scrollIndicators(height > Self.tallest ? .automatic : .never)
                .frame(height: min(height, Self.tallest))
                .onAppear { list.scrollTo(selection); focused = true }
                .focusable()
                .focusEffectDisabled()
                .focused($focused)
                .onKeyPress(keys: [.upArrow, .downArrow, .return, .space]) { press in
                    guard !tags.isEmpty else { return .ignored }
                    let current = marked ?? selection
                    if press.key == .return || press.key == .space {
                        choose(current)
                    } else {
                        let step = press.key == .upArrow ? -1 : 1
                        let next = tags.firstIndex(of: current).map { min(max($0 + step, 0), tags.count - 1) } ?? 0
                        marked = tags[next]
                        list.scrollTo(tags[next])
                    }
                    return .handled
                }
            }
        }
        .frame(minWidth: 180)
        .padding(NookDesign.Spacing.md)
    }

    private func row(_ choice: Subview, _ tag: Value) -> some View {
        let on = (marked ?? selection) == tag
        return Button { choose(tag) } label: {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).frame(width: 14).opacity(tag == selection ? 1 : 0)
                choice.lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: Self.rowHeight)
            .background { if on { NookDesign.Radius.shape(NookDesign.Tab.radius).fill(.tint) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { marked = tag } }
        .accessibilityAddTraits(tag == selection ? .isSelected : [])
    }

    private func choose(_ tag: Value) {
        selection = tag
        close()
    }
}
#endif
