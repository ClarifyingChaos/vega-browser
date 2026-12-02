// Licensed under GPL-3.0. See LICENSE.
//
//  AppearancePreview.swift
//  NookUI
//
//  FORK: Settings > Appearance's preview: a Vega window at its real sizes, drawn small, holding the chosen
//  space's own favorites, pinned tabs and tabs, as the choices on the page would show them. Nothing in it works.
//

#if os(macOS)
import NookDesign
import NookSettings
import NookTabsCore
import NookWeb
import SwiftUI

struct WindowPreview: View {
    let settings: NookSettingsService
    let space: SpaceRecord?

    @Environment(TabsController.self) private var tabs
    @Environment(\.colorScheme) private var systemScheme

    /// The window's real size, and how small it is drawn.
    private static let size = CGSize(width: 860, height: 580)
    private static let scale: CGFloat = 0.66
    private static let sidebarWidth: CGFloat = 247
    private static let railWidth: CGFloat = 52

    private var accent: Color { space?.accentColor ?? .accentColor }
    private var dark: Bool { space?.theme?.isDark(systemDark: systemScheme == .dark) ?? (systemScheme == .dark) }
    /// Liquid Glass keeps the system's own text colours, as the sidebar does.
    private var palette: SidebarPalette? {
        guard !settings.chromeGlass else { return nil }
        // The sidebar's own, from the space's first colour.
        let source = space?.theme?.points.first.map { Color(SpaceTheme.puckColor($0, dark: false)) } ?? accent
        return SidebarPalette(accent: source, dark: dark)
    }
    private var desktop: some View {
        LinearGradient(colors: dark ? [Color(red: 0.16, green: 0.24, blue: 0.42), Color(red: 0.36, green: 0.2, blue: 0.36)]
                           : [Color(red: 0.7, green: 0.82, blue: 1), Color(red: 1, green: 0.8, blue: 0.84)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    private var onRight: Bool { settings.sidebarPosition == .right }
    private var icons: Bool { settings.sidebarIconsOnly }

    var body: some View {
        let content = Content(space: space, tabs: tabs)
        HStack(spacing: 0) {
            if onRight { page(content); side(content) } else { side(content); page(content) }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            // Over a stand-in desktop: a real blur would sample the Settings window.
            if settings.chromeGlass {
                desktop.overlay((dark ? Color.black : .white).opacity(0.05 + 0.55 * settings.glassFrost)).overlay(accent.opacity(min(1, (0.08 + 0.62 * settings.glassColour) * (0.4 + (space?.theme?.intensity ?? 0.6)))))
            } else {
                SpaceChromeBackground(theme: space?.theme, accent: accent, isActive: true, blursBehind: false, vivid: true)
                    .opacity(settings.themeTranslucency ? 0.55 : 1)
                    .background(desktop)
            }
        }
        .environment(\.colorScheme, dark ? .dark : .light)
        .clipShape(NookDesign.Radius.shape(NookDesign.Tab.panelRadius))
        .overlay(NookDesign.Radius.shape(NookDesign.Tab.panelRadius).strokeBorder(Color.primary.opacity(0.16)))
        .scaleEffect(Self.scale, anchor: .topLeading)
        .frame(width: Self.size.width * Self.scale, height: Self.size.height * Self.scale, alignment: .topLeading)
        .nookElevation(.floating)
        .allowsHitTesting(false)
        .animation(NookDesign.Motion.standard, value: [icons, onRight, settings.hideWebContentBorder, settings.topBarAddressView])
    }

    /// What the window would hold, a few of each so it fits.
    @MainActor
    private struct Content {
        var favorites: [Item] = []
        var folder: [Row] = []
        var apart: [Row] = []
        var open: [Row] = []
        var selected: UUID?

        init(space: SpaceRecord?, tabs: TabsController) {
            guard let space else { return }
            favorites = Array(tabs.favorites(of: space.id).prefix(8))
            var isApart = false
            for row in tabs.rows(space: space.id) {
                if row.section == .tabs { open.append(row); continue }
                if row.depth == 0 { isApart = row.item.pinnedApart == true }
                if isApart { apart.append(row) } else { folder.append(row) }
            }
            folder = Array(folder.prefix(3))
            apart = Array(apart.prefix(2))
            // The one shown first, so it is never past the foot of the window.
            open = Array(open.prefix(3))
            let current = tabs.activeWindowSession?.itemID
            let shown = (folder + apart + open).filter { !$0.item.isFolder }
            selected = shown.contains { $0.id == current } ? current : (open + shown).first { !$0.item.isFolder }?.id
        }
    }

    // MARK: - Sidebar

    @ViewBuilder
    private func side(_ content: Content) -> some View {
        let column = Group { if icons { rail(content) } else { full(content) } }
        if let palette {
            column.nookForeground(palette.ink, palette.second, palette.third)
        } else {
            column
        }
    }

    private var field: Color { palette?.field ?? NookDesign.Surface.fill }
    private var ground: Color { palette?.ground ?? Color.black.opacity(dark ? 0.22 : 0.08) }
    private var selection: Color { palette?.selection ?? NookDesign.Surface.selection }
    private var mark: Color { palette?.mark ?? accent }

    private var windowButtons: some View {
        let layout = icons ? AnyLayout(VStackLayout(spacing: 11)) : AnyLayout(HStackLayout(spacing: NookDesign.Spacing.md))
        let colours: [Color] = [.red, .yellow, .green]
        return layout {
            ForEach(onRight && !icons ? colours.reversed() : colours, id: \.self) { colour in
                Circle().fill(settings.windowButtonStyle == .glass ? Color.primary.opacity(0.35) : colour)
                    .frame(width: icons ? 14 : 12, height: icons ? 14 : 12)
            }
        }
        .opacity(settings.windowButtonStyle == .onHover ? 0 : 1)
    }

    private func glyph(_ name: String, dim: Bool = false) -> some View {
        Group {
            // Vega's own icons, drawn a size up and smoothed: at the preview's scale their hairlines broke up.
            if name == "plus" {
                plus
            } else if let image = NookStaticIcons.image(forSymbol: name) {
                Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high).scaledToFit().frame(width: 22, height: 22)
            } else {
                Image(systemName: name).font(.system(size: 15, weight: .medium))
            }
        }
            .frame(width: NookDesign.Size.iconButton, height: NookDesign.Size.iconButton)
            .opacity(dim ? palette?.disabledOpacity ?? 0.3 : 1)
    }

    private var profile: UUID? { space.flatMap { tabs.tree.dataStoreID(for: $0.id) } }

    /// As in the title row: only with more than one profile.
    @ViewBuilder
    private var profilePicture: some View {
        if let profile, tabs.profiles.count > 1 {
            ProfileAvatarView(id: profile, size: 20).frame(width: 24, height: 24)
        }
    }

    private var plus: some View {
        Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
    }

    /// A list as tall as the window leaves it: rows past the foot are cut off, as in the real sidebar's.
    private func list<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> some View {
        let drawn = rows()
        return Color.clear
            .overlay(alignment: .top) { VStack(spacing: NookDesign.Tab.verticalInset * 2) { drawn }.fixedSize(horizontal: false, vertical: true) }
            .clipped()
    }

    /// Rows with each folder and what is in it on its own darker ground.
    @ViewBuilder
    private func grouped<Cell: View>(_ rows: [Row], @ViewBuilder cell: @escaping (Row) -> Cell) -> some View {
        ForEach(Self.chunks(rows), id: \.first?.id) { chunk in
            // Only a folder with rows showing has ground, as in the sidebar.
            if chunk.count > 1 {
                // As in the sidebar: 4 pt of ground all round the rows, its corners sharing theirs.
                VStack(spacing: NookDesign.Tab.verticalInset * 2) { ForEach(chunk) { cell($0) } }
                    .padding(.horizontal, icons ? 0 : NookDesign.Spacing.xs)
                    .padding(.vertical, NookDesign.Spacing.xs)
                    .frame(width: icons ? NookDesign.Size.chromeControl + NookDesign.Spacing.md : nil)
                    .background(ground, in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
            } else {
                ForEach(chunk) { cell($0) }
            }
        }
    }

    private static func chunks(_ rows: [Row]) -> [[Row]] {
        var out: [[Row]] = []
        for row in rows {
            if let top = out.last?.first, top.item.isFolder, row.depth > top.depth { out[out.count - 1].append(row) }
            else { out.append([row]) }
        }
        return out
    }

    private func full(_ content: Content) -> some View {
        VStack(spacing: NookDesign.Spacing.rowGap) {
            HStack(spacing: NookDesign.Spacing.xxs) {
                // Mirrored on the right, as the sidebar's title row is.
                if onRight {
                    if !settings.topBarAddressView { glyph("arrow.clockwise"); glyph("arrow.backward", dim: true); glyph("arrow.right", dim: true) }
                    Spacer(minLength: 0)
                    profilePicture; glyph("sidebar.right")
                    windowButtons
                } else {
                    windowButtons
                    glyph("sidebar.left"); profilePicture
                    Spacer(minLength: 0)
                    if !settings.topBarAddressView { glyph("arrow.backward", dim: true); glyph("arrow.right", dim: true); glyph("arrow.clockwise") }
                }
            }
            .frame(height: 44)
            .padding(.horizontal, NookDesign.Spacing.xs)

            if !settings.topBarAddressView {
                Text(content.selected.flatMap { tabs.item($0) }.flatMap { tabs.currentURL(for: $0)?.host } ?? "Search or enter address")
                    .font(NookDesign.Tab.font)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, NookDesign.Tab.textInset(height: NookDesign.Size.chromeControl, fontSize: 13))
                    .frame(height: NookDesign.Size.chromeControl)
                    .background(field, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .padding(.bottom, NookDesign.Spacing.sm)
            }

            if content.favorites.isEmpty {
                VStack(spacing: NookDesign.Spacing.md) {
                    Image(systemName: "star.circle.fill").font(.title2)
                    Text("Drag to add Favorites").font(NookDesign.Font.label)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, NookDesign.Spacing.xl)
                .background {
                    NookDesign.Radius.shape(NookDesign.Tab.radius)
                        .strokeBorder(NookDesign.Surface.dropBorderIdle,
                                      style: StrokeStyle(lineWidth: NookDesign.Size.hairlineWidth, dash: [NookDesign.Spacing.sm, NookDesign.Spacing.xs]))
                }
                .padding(.bottom, NookDesign.Spacing.sm)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NookDesign.Spacing.favoriteGap), count: min(4, max(2, content.favorites.count))),
                          spacing: NookDesign.Spacing.favoriteGap) {
                    ForEach(content.favorites) { item in
                        favicon(item, size: 20)
                            .frame(maxWidth: .infinity)
                            .frame(height: NookDesign.Size.favoriteTile)
                            .background(item.id == content.selected ? selection : field, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
                    }
                }
                .padding(.bottom, NookDesign.Spacing.sm)
            }

            list {
                VStack(spacing: NookDesign.Tab.verticalInset * 2) {
                    HStack(spacing: NookDesign.Tab.iconInset) {
                        // As in the sidebar, a plain dot is not drawn beside the name.
                        if let icon = space?.icon, !SpaceIcon.isDot(icon) { spaceMark.frame(width: NookDesign.Size.favicon) }
                        Text(space?.name ?? "").font(NookDesign.Tab.font.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, NookDesign.Tab.iconInset)
                    .frame(height: NookDesign.Tab.height)
                    grouped(content.folder) { row($0, selected: content.selected) }
                }
                .padding(NookDesign.Spacing.xs)
                // A folder's own ground last inside it takes one more step out, as in the sidebar.
                .background(ground, in: NookDesign.Radius.shape(
                    NookDesign.Tab.folderRadius + ((Self.chunks(content.folder).last?.count ?? 0) > 1 ? NookDesign.Spacing.xs : 0)))

                Color.clear.frame(height: NookDesign.Spacing.xs)
                if !content.apart.isEmpty {
                    grouped(content.apart) { row($0, selected: content.selected) }
                    Color.clear.frame(height: NookDesign.Spacing.xs)
                }

                HStack(spacing: NookDesign.Tab.iconInset) {
                    plus.frame(width: NookDesign.Size.favicon)
                    Text("New Tab").font(NookDesign.Tab.font)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.tertiary)
                .padding(.horizontal, NookDesign.Tab.iconInset)
                .frame(height: NookDesign.Tab.height)
                grouped(content.open) { row($0, selected: content.selected) }
            }

            HStack {
                glyph("tray")
                if settings.showAIAssistant { glyph("message") }
                Spacer()
                HStack(spacing: NookDesign.Spacing.lg) {
                    ForEach(tabs.spaces(ofProfile: profile).filter { !$0.isAgent }.prefix(5)) { other in
                        Circle().fill(mark.opacity(other.id == space?.id ? 1 : 0.45)).frame(width: 8, height: 8)
                    }
                }
                Spacer()
                glyph("plus")
            }
            .frame(height: NookDesign.Size.chromeControl)
        }
        .padding(.horizontal, NookDesign.Spacing.sidebarInset)
        .padding(.bottom, NookDesign.Spacing.sm)
        .frame(width: Self.sidebarWidth)
    }

    private func rail(_ content: Content) -> some View {
        VStack(spacing: NookDesign.Spacing.rowGap) {
            windowButtons.padding(.top, NookDesign.Spacing.xl).padding(.bottom, NookDesign.Spacing.md)
            glyph(onRight ? "sidebar.right" : "sidebar.left")
            if !settings.topBarAddressView {
                glyph("arrow.backward", dim: true); glyph("arrow.right", dim: true); glyph("arrow.clockwise")
            }
            rule
            cell(selected: false) { FourSparkles().frame(width: FourSparkles.side, height: FourSparkles.side) }
            rule
            list {
                VStack(spacing: NookDesign.Spacing.rowGap) {
                    cell(selected: false) { spaceMark }
                    ForEach(content.folder.filter { $0.depth == 0 }.prefix(3)) { iconCell($0, selected: content.selected) }
                }
                .padding(.vertical, NookDesign.Spacing.xs)
                .frame(width: NookDesign.Size.chromeControl + NookDesign.Spacing.md)
                .background(ground, in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
                if !content.apart.isEmpty {
                    rule
                    ForEach(content.apart.filter { $0.depth == 0 }.prefix(2)) { iconCell($0, selected: content.selected) }
                }
                rule
                cell(selected: false) { plus }
                grouped(content.open) { iconCell($0, selected: content.selected) }
            }
            spaceMark.frame(height: NookDesign.Size.iconButton)
            glyph("tray")
        }
        .padding(.bottom, NookDesign.Spacing.sm)
        .frame(width: Self.railWidth)
    }

    private var rule: some View {
        Rectangle().fill(palette?.line ?? NookDesign.Surface.hairline)
            .frame(height: NookDesign.Size.hairlineWidth)
            .padding(.horizontal, NookDesign.Spacing.lg)
            .padding(.vertical, NookDesign.Spacing.xxs)
    }

    @ViewBuilder
    private var spaceMark: some View {
        if let icon = space?.icon, !SpaceIcon.isDot(icon) {
            SpaceIcon(icon)
        } else {
            Circle().fill(mark).frame(width: NookDesign.Spacing.sm, height: NookDesign.Spacing.sm)
        }
    }

    private func favicon(_ item: Item, size: CGFloat = NookDesign.Size.favicon) -> some View {
        ItemFavicon(item: item, session: tabs.session(for: item.id))
            .frame(width: size, height: size)
            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
    }

    @ViewBuilder
    private func symbol(_ item: Item) -> some View {
        if item.isFolder {
            Image(systemName: "folder").font(.system(size: 14, weight: .medium)).foregroundStyle(mark)
        } else {
            favicon(item)
        }
    }

    private func row(_ row: Row, selected: UUID?) -> some View {
        HStack(spacing: NookDesign.Tab.iconInset) {
            if row.item.isFolder {
                Image(systemName: tabs.isOpen(folder: row.id) ? "chevron.down" : "chevron.right")
                    .font(.system(size: NookDesign.Size.rowGlyph, weight: .semibold)).foregroundStyle(.tertiary)
            }
            symbol(row.item).frame(width: NookDesign.Size.favicon)
            Text(tabs.title(for: row.item)).font(NookDesign.Tab.font).lineLimit(1)
            Spacer(minLength: 0)
            if row.item.isFolder {
                Text(tabs.children(of: .folder(itemID: row.id)).count.formatted()).font(NookDesign.Font.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.leading, NookDesign.Tab.iconInset + CGFloat(row.depth) * NookDesign.Spacing.folderIndent)
        .padding(.trailing, NookDesign.Tab.textInset)
        .frame(height: NookDesign.Tab.height)
        .background(row.id == selected ? selection : .clear, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
    }

    private func cell<Icon: View>(selected: Bool, @ViewBuilder icon: () -> Icon) -> some View {
        icon()
            .frame(width: NookDesign.Size.chromeControl, height: NookDesign.Tab.height)
            .background(selected ? selection : .clear, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
    }

    private func iconCell(_ row: Row, selected: UUID?) -> some View {
        cell(selected: row.id == selected) { symbol(row.item) }
    }

    // MARK: - Page

    private func page(_ content: Content) -> some View {
        let item = content.selected.flatMap { tabs.item($0) }
        let title = item.map { tabs.title(for: $0) } ?? "New Tab"
        let host = item.flatMap { tabs.currentURL(for: $0)?.host } ?? ""
        let line = Color.primary.opacity(0.1)
        let bordered = !settings.hideWebContentBorder
        return VStack(spacing: 0) {
            if settings.topBarAddressView {
                HStack(spacing: NookDesign.Spacing.xs) {
                    glyph("arrow.backward", dim: true); glyph("arrow.right", dim: true); glyph("arrow.clockwise")
                    Text(host).font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, NookDesign.Spacing.lg)
                        .frame(height: NookDesign.Size.iconButton)
                        .background(line, in: NookDesign.Radius.shape(NookDesign.Radius.md))
                }
                .padding(NookDesign.Spacing.sm)
                line.frame(height: 1)
            }
            // A page, stood in for: the title of the tab shown, lines, a picture and three cards.
            VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
                Text(title).font(NookDesign.Font.ui(24, .bold)).lineLimit(1)
                Capsule().fill(line).frame(width: 380, height: 10)
                Capsule().fill(line).frame(width: 290, height: 10)
                NookDesign.Radius.shape(NookDesign.Tab.radius)
                    .fill(LinearGradient(colors: [accent.opacity(0.55), accent.opacity(0.14)], startPoint: .leading, endPoint: .trailing))
                    .frame(height: 150)
                HStack(spacing: NookDesign.Spacing.lg) {
                    ForEach(0..<3, id: \.self) { _ in NookDesign.Radius.shape(NookDesign.Radius.page).fill(line).frame(height: 90) }
                }
                Spacer(minLength: 0)
            }
            .padding(36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dark ? Color(white: 0.11) : .white)
        .foregroundStyle(Color.primary)
        .clipShape(NookDesign.Radius.shape(bordered ? NookDesign.Radius.page : 0))
        .padding(.vertical, bordered ? NookDesign.Spacing.md : 0)
        .padding(onRight ? .leading : .trailing, bordered ? NookDesign.Spacing.md : 0)
    }
}
#endif
