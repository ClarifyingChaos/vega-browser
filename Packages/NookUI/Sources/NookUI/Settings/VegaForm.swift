// Licensed under GPL-3.0. See LICENSE.
//
//  VegaForm.swift
//  NookUI
//
//  The settings pages' form: rows of 40 in a raised box, nothing between them.
//

import SwiftUI
import NookDesign

public struct VegaFormStyle: FormStyle {
    /// A dialog's form takes the height of its rows; a page scrolls.
    var inDialog = false
    /// A page's boxes from its left and right edges.
    public static let pageMargin: CGFloat = 28

    public func makeBody(configuration: Configuration) -> some View {
        Group {
            if inDialog {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.md) { sections(configuration) }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) { sections(configuration) }
                        .padding(.horizontal, Self.pageMargin)
                        .padding(.bottom, 40)
                }
            }
        }
        // On the whole form: a row's own environment is settled before it is laid out here.
        .environment(\.vegaOnBox, true)
        .toggleStyle(.vega)
        .buttonStyle(.vega)
        .textFieldStyle(.vega)
        .labeledContentStyle(VegaRowStyle(inDialog: inDialog))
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
            row
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, NookDesign.Spacing.xs)
                .frame(minHeight: NookDesign.Size.bar)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if section.header.isEmpty {
                if !compact { Color.clear.frame(height: 16) }
            } else {
                HStack { ForEach(section.header) { $0 } }
                    .font(NookDesign.Font.captionStrong)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, NookDesign.Spacing.xxl)
                    .padding(.bottom, NookDesign.Spacing.sm)
            }
            if !section.content.isEmpty {
                // Lazy on a page: saved passwords can run to hundreds of rows. A dialog needs every row's height at once.
                Group {
                    if compact { VStack(spacing: 0) { rows } } else { LazyVStack(spacing: NookDesign.Spacing.xs) { rows } }
                }
                // With each row's own 4 and 10, what a box holds is 14 from all four of its sides.
                .padding(.horizontal, NookDesign.Spacing.xs)
                .padding(.vertical, compact ? NookDesign.Spacing.xs : 10)
                .background(NookDesign.Radius.shape(NookDesign.Tab.folderRadius).fill(NookDesign.Surface.card))
                .clipShape(NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
            }
            if !section.footer.isEmpty {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) { ForEach(section.footer) { $0 } }
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, NookDesign.Spacing.md)
            }
        }
    }
}

private struct VegaRowStyle: LabeledContentStyle {
    /// A dialog is narrow: its short label keeps to one line and the value takes the rest.
    let inDialog: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: inDialog ? NookDesign.Spacing.lg : NookDesign.Spacing.xxxl) {
            configuration.label.fixedSize(horizontal: inDialog, vertical: false).frame(maxWidth: inDialog ? nil : .infinity, alignment: .leading)
            if inDialog { Spacer(minLength: 0) }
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
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
            if let note {
                Text(note).font(NookDesign.Font.secondary).foregroundStyle(.secondary)
            }
        }
    }
}
