// Licensed under GPL-3.0. See LICENSE.
//
//  SiteDataPage.swift
//  Nook
//
//  What sites keep (Settings › Privacy › Cookies, Cache): a name that stays put, one line to search and sort, one list.
//

import SwiftUI
import NookDesign
import NookUI
import NookWeb

extension EnvironmentValues {
    @Entry var settingsBack: () -> Void = {}
}

struct SettingsBackButton: View {
    @Environment(\.settingsBack) private var back

    var body: some View {
        Button(action: back) { Image(systemName: "chevron.backward") }
            .buttonStyle(.vega)
            .vegaHelp("Back")
            .accessibilityLabel("Back")
            .keyboardShortcut("[", modifiers: .command)
    }
}

struct SiteDataPage<Clear: View, Tools: View, Rows: View>: View {
    let title: String
    let summary: String
    let isLoading: Bool
    let isEmpty: Bool
    @Binding var query: String
    @ViewBuilder let clear: () -> Clear
    @ViewBuilder let tools: Tools
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(spacing: NookDesign.Spacing.md) {
            HStack(spacing: NookDesign.Spacing.lg) {
                SettingsBackButton()
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(NookDesign.Font.title).accessibilityAddTraits(.isHeader)
                    Text(summary).font(NookDesign.Font.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                VegaMenu("Clear", content: clear).buttonStyle(.vegaSelect).fixedSize()
            }
            .padding(.bottom, NookDesign.Spacing.md)
            HStack(spacing: NookDesign.Spacing.md) {
                TextField("Search sites", text: $query, prompt: Text("Search sites")).textFieldStyle(.vega).labelsHidden()
                tools.buttonStyle(.vegaSelect).fixedSize()
            }
            list
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(NookDesign.Surface.card)
                .clipShape(NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
        }
        .padding(.horizontal, VegaFormStyle.pageMargin)
        .padding(.top, NookDesign.Spacing.xl)
        .padding(.bottom, VegaFormStyle.pageMargin)
        .navigationTitle(title)
    }

    @ViewBuilder private var list: some View {
        if !isEmpty {
            ScrollView {
                LazyVStack(spacing: NookDesign.Spacing.xs) { rows }
                    .padding(NookDesign.Spacing.xs)
            }
        } else if isLoading {
            ProgressView()
        } else {
            Text(query.isEmpty ? "Nothing kept" : "Nothing matches \u{201C}\(query)\u{201D}").foregroundStyle(.secondary)
        }
    }
}

/// One row: a site, or under an open site one of the things it keeps. Its bin shows under the pointer, and while the site is open.
struct SiteDataRow: View {
    var site: String?
    var isOpen: Bool?
    let name: String
    var tag: String?
    var detail = ""
    var size = ""
    let open: () -> Void
    let clear: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Tab.radius)
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    if let isOpen {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                            .frame(width: 10)
                    }
                    if let site { SiteDataIcon(site: site) } else { Color.clear.frame(width: 40, height: 1) }
                    Text(name).foregroundStyle(site == nil ? .secondary : .primary).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: NookDesign.Spacing.md)
                    if let tag {
                        Text(tag)
                            .font(NookDesign.Font.micro)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, NookDesign.Spacing.sm)
                            .padding(.vertical, NookDesign.Spacing.xxs)
                            .background(NookDesign.Radius.shape(NookDesign.Radius.sm).fill(Color.orange.opacity(NookDesign.Surface.tintOpacity)))
                    }
                    Text(detail).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    if !size.isEmpty { Text(size).foregroundStyle(.secondary).monospacedDigit().frame(width: 72, alignment: .trailing) }
                }
                .frame(maxWidth: .infinity, minHeight: NookDesign.Size.bar)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen.map { $0 ? "Expanded" : "Collapsed" } ?? "")
            .accessibilityAction(named: Text("Clear"), clear)
            Button(action: clear) { NookSymbol("trash", size: 14).foregroundStyle(NookDesign.Surface.danger) }
                .buttonStyle(NookIconButtonStyle(size: 24, radius: NookDesign.Radius.sm))
                .opacity(hovering || isOpen == true ? 1 : 0)
                .vegaHelp("Clear")
                .accessibilityLabel("Clear \(name)")
        }
        .font(NookDesign.Font.body)
        .padding(.horizontal, 10)
        .background(shape.fill(hovering ? NookDesign.Surface.hover : .clear))
        .onHoverTracking { hovering = $0 }
        .vegaContextMenu { Button("Clear", role: .destructive, action: clear) }
    }
}

/// The site's icon when Vega has it already, else its letter. Nothing is fetched for a list.
private struct SiteDataIcon: View {
    let site: String
    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                image.resizable().scaledToFit()
            } else {
                Text(site.prefix(1).uppercased())
                    .font(NookDesign.Font.captionStrong)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(NookDesign.Radius.shape(NookDesign.Radius.xs).fill(NookDesign.Surface.bright))
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
        .task(id: site) {
            image = nil
            for host in [site, "www." + site] {
                guard let url = URL(string: "https://\(host)") else { return }
                if let icon = await FaviconCache.shared.cachedImage(forPage: url) { return image = Image(platformImage: icon) }
            }
        }
    }
}
