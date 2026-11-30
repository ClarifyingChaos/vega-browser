// Licensed under GPL-3.0. See LICENSE.
//
//  VegaForm.swift
//  NookUI
//
//  The settings pages' form: roomy rows in a rounded box, with separators the full width of it.
//  The system's grouped style insets them and fixes the row height.
//

import SwiftUI
import NookDesign

public struct VegaFormStyle: FormStyle {
    /// A dialog's form takes the height of its rows; a page scrolls.
    var inDialog = false

    public func makeBody(configuration: Configuration) -> some View {
        Group {
            if inDialog {
                VStack(alignment: .leading, spacing: 0) { sections(configuration) }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) { sections(configuration) }
                        .padding(.horizontal, 28)
                        .padding(.bottom, 40)
                }
            }
        }
        .toggleStyle(VegaToggleStyle())
        .labeledContentStyle(VegaRowStyle())
    }

    private func sections(_ configuration: Configuration) -> some View {
        Group(sections: configuration.content) { sections in
            ForEach(sections) { VegaSection(section: $0, compact: inDialog) }
        }
    }
}

extension FormStyle where Self == VegaFormStyle {
    public static var vega: VegaFormStyle { VegaFormStyle() }
    public static var vegaDialog: VegaFormStyle { VegaFormStyle(inDialog: true) }
}

extension View {
    /// A control with its name on the left and itself on the right.
    public func vegaRow(_ title: String) -> some View {
        LabeledContent(title) { labelsHidden().fixedSize() }
    }
}

private struct VegaSection: View {
    let section: SectionConfiguration
    let compact: Bool

    private var rows: some View {
        ForEach(section.content) { row in
            if row.id != section.content.first?.id { Divider() }
            row
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, compact ? 16 : 20)
                .padding(.vertical, compact ? 8 : 12)
                .frame(minHeight: compact ? 48 : 56)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if section.header.isEmpty {
                Color.clear.frame(height: compact ? 16 : 24)
            } else {
                HStack { ForEach(section.header) { $0 } }
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.top, compact ? 16 : 30)
                    .padding(.bottom, compact ? 8 : 12)
            }
            if !section.content.isEmpty {
                // Lazy on a page: saved passwords can run to hundreds of rows. A dialog needs every row's height at once.
                Group {
                    if compact { VStack(spacing: 0) { rows } } else { LazyVStack(spacing: 0) { rows } }
                }
                .background(NookDesign.Radius.shape(16).fill(.quinary))
                .overlay(NookDesign.Radius.shape(16).strokeBorder(.quinary))
                .clipShape(NookDesign.Radius.shape(16))
            }
            if !section.footer.isEmpty {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) { ForEach(section.footer) { $0 } }
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
            }
        }
    }
}

private struct VegaToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 24) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }
}

private struct VegaRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 24) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            configuration.content
        }
    }
}

/// A setting's name, with a line under it only where the setting has a privacy or security cost.
public struct VegaLabel: View {
    let title: String
    let note: String?

    public init(_ title: String, _ note: String? = nil) {
        self.title = title
        self.note = note
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            if let note {
                Text(note).font(NookDesign.Font.caption).foregroundStyle(.secondary)
            }
        }
    }
}
