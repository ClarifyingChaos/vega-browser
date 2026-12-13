// Licensed under GPL-3.0. See LICENSE.
//
//  FavoritePreview.swift
//  Nook
//
//  The card under a favorite the pointer rests on: on github.com, the person's open pull
//  requests; on Gmail, the unread mail; on a site with a feed, its newest posts. Nothing is
//  fetched until the pointer rests.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

@MainActor
@Observable
final class FavoritePreview {
    static let shared = FavoritePreview()

    struct Row: Identifiable, Hashable {
        let url: URL
        let title: String
        var author: String?
        var summary: String?
        var date: Date?
        var id: URL { url }
    }

    struct Card: Hashable {
        enum Kind: Hashable {
            case pulls, mail(compose: URL, unread: Int), posts(site: String)
        }
        let kind: Kind
        let rows: [Row]
    }

    /// The favorite whose card is up and the window showing it.
    private(set) var itemID: UUID?
    private(set) var windowID: UUID?
    private(set) var card: Card?

    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var tileUnderPointer: UUID?
    @ObservationIgnored private var pointerOverCard = false
    @ObservationIgnored private var cache: [UUID: (at: Date, card: Card?)] = [:]

    private static let restDelay: Duration = .milliseconds(600)
    /// Moving from one favorite to the next while a card is up.
    private static let switchDelay: Duration = .milliseconds(150)
    /// Time to travel from the tile into the card.
    private static let closeDelay: Duration = .milliseconds(200)
    private static let cacheAge: TimeInterval = 60
    private static let rowLimit = 8

    /// Sites whose card stands in for the page preview.
    static func hasOwnCard(_ url: URL?) -> Bool { url?.host == "github.com" || SiteFeed.isGmail(url) }

    func tileHover(_ item: Item, hovering: Bool, in window: BrowserWindowState, tabs: TabsController) {
        guard hovering else {
            if tileUnderPointer == item.id {
                tileUnderPointer = nil
                closeSoon()
            }
            return
        }
        // A repeated enter on the same tile (a hover resync) must not restart a load in flight.
        let again = tileUnderPointer == item.id
        tileUnderPointer = item.id
        guard !again, itemID != item.id, tabs.settings.favoritePreviews, !NookDragSessionManager.shared.isDragging else { return }
        pending?.cancel()
        let delay = itemID == nil ? Self.restDelay : Self.switchDelay
        pending = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, tileUnderPointer == item.id else { return }
            let card = await load(item, tabs: tabs)
            guard !Task.isCancelled, tileUnderPointer == item.id else { return }
            guard let card else { return dismiss() }
            self.card = card
            itemID = item.id
            windowID = window.id
        }
    }

    func cardHover(_ hovering: Bool) {
        pointerOverCard = hovering
        if hovering { pending?.cancel() } else { closeSoon() }
    }

    func dismiss() {
        pending?.cancel()
        itemID = nil
        windowID = nil
        card = nil
    }

    private func closeSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: Self.closeDelay)
            guard !Task.isCancelled, tileUnderPointer == nil, !pointerOverCard else { return }
            dismiss()
        }
    }

    /// Nil: no card for this favorite (signed out, no feed, nothing to list).
    private func load(_ item: Item, tabs: TabsController) async -> Card? {
        if let cached = cache[item.id], Date().timeIntervalSince(cached.at) < Self.cacheAge { return cached.card }
        guard let url = item.url, let spaceID = tabs.spaceID(of: item.id) else { return nil }
        let card: Card?
        if url.host == "github.com" {
            let pulls = await tabs.pullRequests(inSpace: spaceID)
            card = pulls.isEmpty ? nil : Card(kind: .pulls, rows: pulls.prefix(Self.rowLimit).map { Row(url: $0.url, title: $0.title) })
        } else if let feed = await tabs.feed(for: url, inSpace: spaceID) {
            let rows = feed.entries.prefix(Self.rowLimit).map {
                Row(url: $0.url, title: $0.title, author: $0.author, summary: $0.summary, date: $0.date)
            }
            if SiteFeed.isGmail(url) {
                // Shown with nothing unread too, for Compose.
                card = Card(kind: .mail(compose: SiteFeed.gmailCompose(for: url), unread: feed.unread ?? rows.count), rows: rows)
            } else {
                let site = url.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? ""
                card = rows.isEmpty ? nil : Card(kind: .posts(site: site), rows: rows)
            }
        } else {
            card = nil
        }
        // A cancelled fetch says nothing about the site: caching it hid the card for a minute.
        if !Task.isCancelled { cache[item.id] = (Date(), card) }
        return card
    }
}

/// The hovered favorite's frame, reported so the card can hang under it.
struct FavoritePreviewAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// Drawn in the window, like `ExtensionLibraryOverlay` (mockup: docs/mockups/favorite-card.html). A quiet header
/// names the site; the rows below scroll inside the card.
struct FavoritePreviewOverlay: View {
    let anchor: Anchor<CGRect>?

    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let preview = FavoritePreview.shared
    private let cardWidth: CGFloat = 360
    private let headerHeight: CGFloat = 48
    private let listHeight: CGFloat = 400
    private let monogramSize: CGFloat = 32

    var body: some View {
        GeometryReader { proxy in
            if let anchor, let itemID = preview.itemID, let card = preview.card, preview.windowID == windowState.id {
                let tile = proxy[anchor]
                let edge = NookDesign.Spacing.md
                VStack(alignment: .leading, spacing: 0) {
                    header(card, in: itemID)
                    // Short lists hug their rows; long ones scroll inside the card.
                    ViewThatFits(in: .vertical) {
                        list(card, in: itemID)
                        ScrollView { list(card, in: itemID) }.scrollIndicators(.automatic)
                    }
                    .frame(maxHeight: listHeight)
                }
                .frame(width: cardWidth)
                .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Radius.xl))
                .onHoverTracking { preview.cardHover($0) }
                // Placed by padding, not `.offset`: an offset only moves the drawing, so the card's hover area stayed
                // at the window's corner, over the tile, and the card never closed.
                .padding(.leading, min(max(edge, tile.minX), max(edge, proxy.size.width - cardWidth - edge)))
                .padding(.top, tile.maxY + NookDesign.Spacing.sm)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98, anchor: .topLeading)))
            }
        }
        .animation(NookDesign.Motion.quick, value: preview.itemID)
    }

    private func header(_ card: FavoritePreview.Card, in itemID: UUID) -> some View {
        let (title, detail): (String, String) = switch card.kind {
        case .pulls: ("Pull requests", "\(card.rows.count) open")
        case .mail(_, let unread): ("Inbox", unread == 0 ? "Nothing unread" : "\(unread) unread")
        case .posts(let site): (site, "Latest posts")
        }
        return HStack(spacing: NookDesign.Spacing.lg) {
            if let item = tabs.item(itemID) {
                ItemFavicon(item: item, session: tabs.session(for: itemID)).frame(width: 18, height: 18)
            }
            HStack(alignment: .firstTextBaseline, spacing: NookDesign.Spacing.sm) {
                Text(title).font(NookDesign.Font.label).lineLimit(1)
                Text(detail).font(NookDesign.Font.secondary).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if case .mail(let compose, _) = card.kind {
                Button("Compose", nookIcon: "square.and.pencil") { open(compose, in: itemID) }
                    .buttonStyle(.vega)
            }
        }
        .padding(.horizontal, NookDesign.Spacing.xl)
        .frame(height: headerHeight)
    }

    private func list(_ card: FavoritePreview.Card, in itemID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if card.rows.isEmpty {
                Text("You're all caught up")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    .padding(NookDesign.Spacing.lg)
            }
            ForEach(Array(card.rows.enumerated()), id: \.element.id) { index, row in
                // A hairline between rows, inset to the text (owner asked for separators here).
                if index > 0 {
                    Rectangle().fill(NookDesign.Surface.hairline).frame(height: NookDesign.Size.hairlineWidth)
                        .padding(.horizontal, NookDesign.Spacing.lg)
                }
                Button { open(row.url, in: itemID) } label: { rowLabel(row, kind: card.kind) }
                    .buttonStyle(CardRowStyle())
            }
        }
        .padding([.horizontal, .bottom], NookDesign.Spacing.md)
    }

    @ViewBuilder
    private func rowLabel(_ row: FavoritePreview.Row, kind: FavoritePreview.Card.Kind) -> some View {
        switch kind {
        case .pulls:
            HStack(alignment: .firstTextBaseline, spacing: NookDesign.Spacing.md) {
                Image(systemName: "arrow.triangle.pull")
                    .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(row.title).font(NookDesign.Font.label).lineLimit(2)
            }
        case .mail:
            HStack(alignment: .top, spacing: NookDesign.Spacing.lg) {
                monogram(row.author ?? row.title)
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
                    titleLine(row.author ?? row.title, date: row.date, lines: 1)
                    if row.author != nil { Text(row.title).font(NookDesign.Font.secondary).lineLimit(1) }
                    summary(row.summary)
                }
            }
        case .posts:
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
                titleLine(row.title, date: row.date, lines: 2)
                summary(row.summary)
            }
        }
    }

    private func titleLine(_ text: String, date: Date?, lines: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NookDesign.Spacing.md) {
            Text(text).font(NookDesign.Font.label).lineLimit(lines)
            Spacer(minLength: 0)
            if let date {
                Text(Self.ago(date)).font(NookDesign.Font.captionStrong).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func summary(_ text: String?) -> some View {
        if let text, !text.isEmpty {
            Text(text).font(NookDesign.Font.secondary).foregroundStyle(.secondary).lineLimit(2).lineSpacing(NookDesign.Spacing.xxs)
        }
    }

    /// The sender's first letter in the space's accent, as Vega's tags are tinted: the list scans by who wrote.
    private func monogram(_ name: String) -> some View {
        Text(name.first(where: \.isLetter).map { String($0).uppercased() } ?? "•")
            .font(NookDesign.Font.label)
            .foregroundStyle(NookDesign.Surface.accent)
            .frame(width: monogramSize, height: monogramSize)
            .background(Circle().fill(NookDesign.Surface.accent.opacity(NookDesign.Surface.tintOpacity)))
            .accessibilityHidden(true)
    }

    /// 28m, 4h, 3d, then 8 Dec: short enough to sit beside the sender.
    static func ago(_ date: Date, now: Date = .now) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 60 { return "\(max(1, minutes))m" }
        if minutes < 24 * 60 { return "\(minutes / 60)h" }
        if minutes < 7 * 24 * 60 { return "\(minutes / (24 * 60))d" }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    private func open(_ url: URL, in itemID: UUID) {
        preview.dismiss()
        tabs.select(itemID, in: windowState)
        tabs.session(for: itemID)?.load(url)
    }
}

/// A card row as tall as its text, lit under the pointer. `RectNavButtonStyle` fixes the height, which overlapped
/// three-line mail rows.
private struct CardRowStyle: ButtonStyle {
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(NookDesign.Spacing.lg)
            .background(NookDesign.Radius.shape(NookDesign.Radius.md).fill(
                configuration.isPressed ? NookDesign.Surface.fillPressed : isHovering ? NookDesign.Surface.hover : .clear))
            .contentShape(.rect)
            .onHoverTracking { isHovering = $0 }
    }
}
