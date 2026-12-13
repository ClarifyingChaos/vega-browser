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
        enum Kind: Hashable { case pulls, mail(compose: URL, unread: Int), posts(site: String) }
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
        tileUnderPointer = item.id
        guard itemID != item.id, tabs.settings.favoritePreviews, !NookDragSessionManager.shared.isDragging else { return }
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
        cache[item.id] = (Date(), card)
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

/// Drawn in the window, like `ExtensionLibraryOverlay`.
struct FavoritePreviewOverlay: View {
    let anchor: Anchor<CGRect>?

    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState

    private let preview = FavoritePreview.shared
    private let cardWidth: CGFloat = 300

    var body: some View {
        GeometryReader { proxy in
            if let anchor, let itemID = preview.itemID, let card = preview.card, preview.windowID == windowState.id {
                let tile = proxy[anchor]
                let edge = NookDesign.Spacing.md
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    header(card, in: itemID)
                    if card.rows.isEmpty {
                        Text("You're all caught up")
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, NookDesign.Spacing.lg)
                    }
                    ForEach(card.rows) { row in
                        Button {
                            open(row.url, in: itemID)
                        } label: {
                            rowLabel(row, kind: card.kind)
                        }
                        .buttonStyle(RectNavButtonStyle())
                    }
                }
                .padding(NookDesign.Spacing.xs)
                .frame(width: cardWidth)
                .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Tab.radius))
                .onHoverTracking { preview.cardHover($0) }
                .offset(
                    x: min(max(edge, tile.minX), max(edge, proxy.size.width - cardWidth - edge)),
                    y: tile.maxY + NookDesign.Spacing.xs
                )
                .transition(.opacity)
            }
        }
        .animation(NookDesign.Motion.quick, value: preview.itemID)
    }

    private func header(_ card: FavoritePreview.Card, in itemID: UUID) -> some View {
        let (title, detail): (String, String) = switch card.kind {
        case .pulls: ("Pull requests", "\(card.rows.count) open")
        case .mail(_, let unread): ("Inbox", unread == 0 ? "nothing unread" : "\(unread) unread")
        case .posts(let site): ("Latest", site)
        }
        return HStack(spacing: NookDesign.Spacing.sm) {
            Text(title).font(NookDesign.Font.label)
            Text(detail).font(NookDesign.Font.secondary).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            if case .mail(let compose, _) = card.kind {
                Button("Compose", nookIcon: "square.and.pencil") { open(compose, in: itemID) }
                    .buttonStyle(.vega)
            }
        }
        .padding(.horizontal, NookDesign.Spacing.sm)
        .frame(minHeight: 32)
    }

    @ViewBuilder
    private func rowLabel(_ row: FavoritePreview.Row, kind: FavoritePreview.Card.Kind) -> some View {
        switch kind {
        case .pulls:
            HStack(spacing: NookDesign.Spacing.md) {
                Image(systemName: "arrow.triangle.pull")
                    .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(row.title).font(NookDesign.Font.secondary).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
        case .mail:
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: NookDesign.Spacing.sm) {
                    Text(row.author ?? row.title).font(NookDesign.Font.label).lineLimit(1)
                    Spacer(minLength: 0)
                    time(row.date)
                }
                if row.author != nil { Text(row.title).font(NookDesign.Font.secondary).lineLimit(1) }
                if let summary = row.summary, !summary.isEmpty {
                    Text(summary).font(NookDesign.Font.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.vertical, NookDesign.Spacing.xxs)
        case .posts:
            HStack(alignment: .firstTextBaseline, spacing: NookDesign.Spacing.sm) {
                Text(row.title).font(NookDesign.Font.secondary).lineLimit(2)
                Spacer(minLength: 0)
                time(row.date)
            }
        }
    }

    @ViewBuilder
    private func time(_ date: Date?) -> some View {
        if let date {
            Text(Self.when(date)).font(NookDesign.Font.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    /// 10:42 today, Yesterday, a weekday this week, else 8 Dec.
    private static func when(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if let days = calendar.dateComponents([.day], from: date, to: .now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    private func open(_ url: URL, in itemID: UUID) {
        preview.dismiss()
        tabs.select(itemID, in: windowState)
        tabs.session(for: itemID)?.load(url)
    }
}
