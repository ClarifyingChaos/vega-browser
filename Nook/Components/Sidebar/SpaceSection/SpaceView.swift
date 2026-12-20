// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceView.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//
//  A space's sidebar outline: pinned section rows, the separator and new-tab button, then
//  tabs section rows. Rows come flattened from `TabsController.rows(space:)`; each section is
//  one drop zone whose rows all share `Tab.stride` height (including vertical card insets), which the
//  drop position math in `NookDragSessionManager` relies on.
//

import AppKit
import SwiftUI
import WebKit
import NookDesign
import NookTabsCore
import NookWeb
import NookUI
import NookSettings

struct SpaceView: View {
    let spaceID: UUID
    let isActive: Bool
    @Binding var isSidebarHovered: Bool
    /// The icon sidebar's form: the same list as icons, folders opening in place.
    var isCompact = false
    var onNewSpace: () -> Void
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(\.nookSettings) private var nookSettings
    @ObservedObject private var dragSession = NookDragSessionManager.shared
    @State private var isNewTabHovering = false
    @State private var isUserScrolling = false
    @State private var showsScrollIndicator = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.nookSidebarPalette) private var palette
    /// FORK: the scroll position, for the slim indicator drawn below (the system one is too thick).
    @State private var scrollMetrics = SlimScrollMetrics()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(spaceID: UUID, isActive: Bool, isSidebarHovered: Binding<Bool>, isCompact: Bool = false, onNewSpace: @escaping () -> Void = {}) {
        self.isCompact = isCompact
        self.onNewSpace = onNewSpace
        self.spaceID = spaceID
        self.isActive = isActive
        self._isSidebarHovered = isSidebarHovered
    }

    private var tabs: TabsController { browserManager.tabs }

    private var outerWidth: CGFloat {
        let visibleWidth = windowState.sidebarWidth
        if visibleWidth > 0 {
            return visibleWidth
        }
        return max(browserManager.getSavedSidebarWidth(for: windowState), 0)
    }

    private var innerWidth: CGFloat {
        // The whole rail takes drops: a 36 pt strip lost a drag that wandered a few points sideways.
        if isCompact { return SidebarWidth.rail }
        return max(outerWidth - NookDesign.Spacing.sidebarInset * 2, 0)
    }

    /// A drag has come to the pinned tabs or New Tab, so the place to pin shows.
    @State private var pinOpen = false

    var body: some View {
        if isCompact { compactBody } else { fullBody }
    }

    /// A locked space shows its title and nothing of what is in it.
    private var spaceRows: [Row] { SpaceLock.shared.isLocked(spaceID) ? [] : tabs.rows(space: spaceID) }

    /// As the full list, in order: the space folder, what is pinned apart from it, New Tab, then the tabs.
    private var compactBody: some View {
        let rows = spaceRows
        let split = splitPair(in: rows)
        return ScrollView(.vertical) {
            VStack(spacing: NookDesign.Spacing.xs) {
                pinnedArea(rows: rows, split: split)
                sectionList(.tabs(spaceID: spaceID), rows: rows.filter { $0.section == .tabs }, split: split, showsTail: true)
            }
            .frame(width: innerWidth)
            .padding(.vertical, NookDesign.Spacing.sm)
            .frame(maxWidth: .infinity)
            .background(SystemScrollerHider())
        }
        // `.never`, not `.hidden`: a Mac set to always show scroll bars ignores the latter.
        .scrollIndicators(.never)
    }

    // MARK: - Space folder and pinned section

    /// The space's folder (its title and the tabs in it), what is pinned apart from it, and New Tab.
    @ViewBuilder
    private func pinnedArea(rows: [Row], split: SplitPair?) -> some View {
        let pinned = rows.filter { $0.section == .pinned }
        let cut = pinned.firstIndex { $0.depth == 0 && $0.item.pinnedApart == true } ?? pinned.endIndex
        let collapsed = tabs.isPinnedCollapsed(space: spaceID)
        // A folded folder still shows its selected tab, as Arc does.
        let selected = windowState.spaceID == spaceID ? windowState.selectedItemID : nil
        let inFolder = pinned[..<cut].filter { !collapsed || $0.id == selected }
        let apart = Array(pinned[cut...])
        // A folder's own ground last in the space folder: the outer one keeps the same 4 pt below it and shares its centres.
        let endsOnGround = !inFolder.isEmpty && NookDragSessionManager.isOnFolderGround(inFolder, inFolder.count - 1)

        VStack(spacing: 0) {
            if isCompact {
                pinnedCell(collapsed: collapsed)
            } else {
                SpaceSwitcherTitle(spaceID: spaceID)
            }
            if !inFolder.isEmpty {
                sectionList(.pinned(spaceID: spaceID), rows: inFolder, split: split, showsTail: false)
                    // Rows stay inside the folder as it opens and closes. A dragged one may leave it.
                    .clipShape(FoldClip(clips: !dragSession.isDragging))
            }
        }
        .padding(.horizontal, isCompact ? 0 : NookDesign.Spacing.xs)
        .padding(.top, NookDesign.Spacing.xxs)
        // A folder's ground is as wide as this one, so a folder ending the list ends with it (its own 4 pt below is taken back).
        .padding(.bottom, endsOnGround ? -NookDesign.Tab.folderPad : NookDesign.Spacing.xxs)
        .frame(maxWidth: .infinity)
        .background {
            // The same corners whatever it holds or however far it opens (owner, 2026-12-17).
            folderShade(top: true, bottom: true)
        }
        // On its title and the ground around its rows; each row has its own.
        .vegaContextMenu {
            SpaceFolderMenu(spaceID: spaceID, onNewSpace: onNewSpace)
                .environmentObject(browserManager)
                .environment(windowState)
                .environment(tabs)
        }
        // The whole folder lights up for a drop on its title, rather than a box inside it.
        .overlay {
            if dragSession.isDragging, dragSession.activeZone == .target(.pinned(spaceID: spaceID)) {
                NookDesign.Radius.shape(NookDesign.Tab.folderRadius)
                    .strokeBorder(palette?.mark ?? tabs.space(spaceID)?.accentColor ?? .accentColor, lineWidth: NookDesign.Tab.dropIndicatorHeight)
                    .frame(width: isCompact ? NookDesign.Size.chromeControl + NookDesign.Spacing.md : nil)
                    .allowsHitTesting(false)
            }
        }

        // What is pinned, between the space's folder and New Tab, with a place for the next once a drag comes near.
        if !apart.isEmpty {
            sectionRule
            VStack(spacing: 0) {
                sectionList(.pinned(spaceID: spaceID), rows: apart, split: split, showsTail: false,
                            zone: .apart(spaceID: spaceID))
                if dragSession.isDragging { openingPinSlot(gap: 0) }
            }
        }
        sectionRule
        VStack(spacing: 0) {
            // Nothing pinned: the place, and the space a section has between it and New Tab.
            if apart.isEmpty, dragSession.isDragging {
                openingPinSlot(gap: isCompact ? NookDesign.Spacing.md : NookDesign.Spacing.sectionGap * 2 + NookDesign.Spacing.md)
            }
            // A drag up from the tabs meets New Tab first, which opens the place above it.
            pinZone {
                if isCompact {
                    IconCell(title: "New Tab", keys: browserManager.shortcutText(ShortcutAction.newTab.rawValue),
                             action: { commandPalette.open() }) {
                        NookSymbol("plus", size: NookDesign.Size.favicon)
                    }
                } else {
                    newTabButton
                }
            }
            .vegaContextMenu {
                pasteAndGo
                VegaMenuDivider()
                newPinnedFolder(after: apart.last { $0.depth == 0 }?.item.id)
            }
        }
        .onChange(of: dragSession.activeZone) { _, zone in
            // Between two places there is none: it stays as it was, or the rows it moves would open and close it.
            guard let zone else { return }
            pinOpen = dragSession.sourceZone != .apart(spaceID: spaceID)
                && (zone == .apart(spaceID: spaceID) || zone == .apartSlot(spaceID: spaceID))
        }
        .onChange(of: dragSession.isDragging) { pinOpen = false }
    }

    /// On New Tab: what was copied, in a new tab in one step. An address goes there, anything else is searched.
    @ViewBuilder
    private var pasteAndGo: some View {
        let pasted = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        Button(isLikelyURL(pasted) ? "Paste and Go" : "Paste and Search", nookIcon: "doc.on.clipboard") {
            let template = browserManager.nookSettings?.resolvedSearchEngineTemplate ?? SearchProvider.google.queryTemplate
            guard let url = URL(string: normalizeURL(pasted, queryTemplate: template)) else { return }
            browserManager.tabs.open(url: url, in: windowState, placement: .newTab)
        }
        .disabled(pasted.isEmpty)
    }

    /// On New Tab, so the pinned section can get a folder while it is still empty.
    private func newPinnedFolder(after: UUID?) -> some View {
        Button {
            tabs.createFolderForRename(in: .pinned(spaceID: spaceID), after: after, apart: true)
        } label: {
            Label("New Pinned Folder", nookIcon: "folder.badge.plus")
        }
    }

    /// The line over today's tabs, as in Arc: the first group's name, and Tidy and Clear when pointed at.
    private func tabsSeparator(_ rows: [Row]) -> some View {
        let organizer = browserManager.tabOrganizerManager
        let first = rows.first.flatMap { $0.depth == 0 && !$0.item.isFolder ? $0.item.groupName : nil }
        let loose = rows.filter { $0.depth == 0 && !$0.item.isFolder }.count
        return SpaceSeparator(
            name: first,
            onTidy: organizer.flatMap { organizer in loose >= 3 ? { Task { await organizer.organizeTabs(in: spaceID, using: tabs) } } : nil },
            onClear: rows.isEmpty ? nil : { browserManager.clearToday() },
            isTidying: organizer?.isOrganizing == true)
    }

    /// Between the sidebar's parts: a line in icons view, where nothing else tells them apart, else a gap.
    @ViewBuilder
    private var sectionRule: some View {
        if isCompact {
            Group {
                // A divider tinted over its own grey came out nearly solid.
                if let palette { Rectangle().fill(palette.line).frame(height: NookDesign.Size.hairlineWidth) } else { Divider() }
            }
            .padding(.horizontal, NookDesign.Spacing.md)
        } else {
            Color.clear.frame(height: NookDesign.Spacing.md)
        }
    }

    /// A drop on `content` pins.
    private func pinZone<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        NookDropZoneHostView(zoneID: .apartSlot(spaceID: spaceID), manager: dragSession, onDrop: { id in
            tabs.pin(id, space: spaceID, apart: true, in: windowState)
        }, content: content)
    }

    /// The place to pin, opening from nothing, with `gap` below it.
    private func openingPinSlot(gap: CGFloat) -> some View {
        pinZone {
            emptySectionSlot(isActive: dragSession.activeZone == .apartSlot(spaceID: spaceID))
                .overlay {
                    if !isCompact {
                        Text("Drag here to pin")
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: innerWidth)
        }
        .frame(height: pinOpen ? NookDesign.Tab.stride + gap : 0, alignment: .top)
        // One box at a time: among the pinned rows, the one they part for.
        .opacity(pinOpen && dragSession.dropPosition?.zone != .apart(spaceID: spaceID) ? 1 : 0)
        .animation(reduceMotion ? nil : NookDesign.Motion.fastSpatial, value: pinOpen)
    }

    /// The darker ground a folder and what is in it sit on: the space's, and any open folder's.
    private func folderShade(top: Bool, bottom: Bool) -> some View {
        let radius = NookDesign.Tab.folderRadius
        return UnevenRoundedRectangle(topLeadingRadius: top ? radius : 0, bottomLeadingRadius: bottom ? radius : 0,
                                      bottomTrailingRadius: bottom ? radius : 0, topTrailingRadius: top ? radius : 0, style: .continuous)
            .fill(palette?.ground ?? Color.black.opacity(colorScheme == .dark ? 0.22 : 0.08))
            .frame(width: isCompact ? NookDesign.Size.chromeControl + NookDesign.Spacing.md : nil)
    }

    private func pinnedCell(collapsed: Bool) -> some View {
        let parent = Parent.pinned(spaceID: spaceID)
        let zone = DropZoneID.target(parent)
        // What is in the space folder, not what is pinned below it.
        let inside = tabs.children(of: parent).filter { $0.pinnedApart != true }
        return NookDropZoneHostView(zoneID: zone, manager: dragSession, onDrop: { id in
            tabs.pin(id, space: spaceID, apart: false, in: windowState)
        }) {
            IconCell(title: tabs.space(spaceID)?.name ?? "Pinned", height: NookDesign.Tab.height, plain: true, action: {
                guard !inside.isEmpty else { return }
                windowState.multiSelection.clear()
                withAnimation(NookDesign.Motion.tabClose) { tabs.setPinnedCollapsed(!collapsed, space: spaceID) }
            }) {
                spaceMark
            }
            .padding(.vertical, NookDesign.Tab.verticalInset)
            .accessibilityValue(collapsed ? "Closed" : "Open")
        }
        .fixedSize()
    }

    @ViewBuilder
    private var spaceMark: some View {
        if let space = tabs.space(spaceID) {
            if space.isAgent {
                Image(systemName: "sparkles").foregroundStyle(NookDesign.Surface.agentGradient)
            } else if SpaceIcon.isDot(space.icon) {
                Circle().fill(palette?.mark ?? space.accentColor).frame(width: NookDesign.Spacing.sm, height: NookDesign.Spacing.sm)
            } else {
                SpaceIcon(space.icon).foregroundStyle(.secondary)
            }
        }
    }

    /// Marks the icon cell a drop would go into.
    private var dropRing: some View {
        NookDesign.Radius.shape(NookDesign.Tab.radius)
            .strokeBorder(palette?.mark ?? tabs.space(spaceID)?.accentColor ?? .accentColor, lineWidth: NookDesign.Tab.dropIndicatorHeight)
            .frame(width: NookDesign.Size.chromeControl, height: NookDesign.Tab.height)
    }

    private func folderCell(_ item: Item, isDropTarget: Bool) -> some View {
        let open = tabs.isOpen(folder: item.id)
        let inside = contents(of: .folder(itemID: item.id))
        // An open folder's icons sit on its ground; the folder's own cell draws no second box there.
        return folderIcon(title: tabs.title(for: item), open: open, inside: inside, plain: open && !inside.isEmpty && !isDropTarget) {
            // Nothing stays selected out of sight.
            if open { windowState.multiSelection.clear() }
            withAnimation(NookDesign.Motion.tabClose) { tabs.toggleFolder(item.id) }
        }
        // Ringed while a drag would drop into it.
        .overlay { if isDropTarget { dropRing } }
        .vegaContextMenu {
            FolderContextMenu(itemID: item.id, onRename: { SidebarRenameState.shared.itemID = item.id })
                .environment(windowState)
                .environment(tabs)
        }
        // The icon has no room for a name field, so the full row opens beside it.
        .vegaPopover(isPresented: Binding(get: { SidebarRenameState.shared.itemID == item.id },
                                      set: { if !$0, SidebarRenameState.shared.itemID == item.id { SidebarRenameState.shared.itemID = nil } }),
                 arrowEdge: .trailing) {
            TabFolderView(item: item, spaceID: spaceID)
                .frame(width: 220)
                .padding(NookDesign.Spacing.md)
                .spacePopover()
                .environment(windowState)
                .environment(tabs)
        }
    }

    /// A folder as one cell, as tall as a tab row so dragging counts it as one.
    private func folderIcon(title: String, open: Bool, inside: [Item], plain: Bool, action: @escaping () -> Void) -> some View {
        let selected = windowState.selectedItemID
        return IconCell(title: title, selected: !open && inside.contains { $0.id == selected }, height: NookDesign.Tab.height,
                        plain: plain, action: action) {
            NookSymbol("folder", size: NookDesign.Size.favicon)
                .foregroundStyle(open ? palette?.mark ?? tabs.space(spaceID)?.accentColor ?? .primary : .primary)
                .overlay(alignment: .bottomTrailing) {
                    if !open {
                        Text("\(inside.filter { !$0.isFolder }.count)")
                            .font(NookDesign.Font.micro)
                            .padding(.horizontal, NookDesign.Spacing.xxs)
                            .background(.black.opacity(0.7), in: NookDesign.Radius.shape(NookDesign.Radius.xs))
                            .foregroundStyle(.white)
                            .offset(x: NookDesign.Spacing.sm, y: NookDesign.Spacing.sm)
                    }
                }
        }
        .padding(.vertical, NookDesign.Tab.verticalInset)
        .accessibilityValue(open ? "Open" : "Closed")
    }

    /// Everything inside, at any depth.
    private func contents(of parent: Parent) -> [Item] {
        tabs.children(of: parent).flatMap { [$0] + contents(of: .folder(itemID: $0.id)) }
    }

    @ViewBuilder
    private var fullBody: some View {
        let rows = spaceRows
        let regular = rows.filter { $0.section == .tabs }
        let split = splitPair(in: rows)

        ScrollView(.vertical) {
            VStack(spacing: NookDesign.Spacing.sectionGap) {
                pinnedArea(rows: rows, split: split)
                VStack(spacing: NookDesign.Spacing.xs) {
                    tabsSeparator(regular)
                    sectionList(.tabs(spaceID: spaceID), rows: regular, split: split, showsTail: true)
                }
            }
            .frame(minWidth: 0, maxWidth: innerWidth, alignment: .leading)
            // Inset the rows, not the scroll viewport: the indicator belongs at the sidebar edge.
            .padding(.horizontal, NookDesign.Spacing.sidebarInset)
            // The system scroller is switched off at the AppKit level too: with "Show scroll bars: Always" it stayed.
            .background(SystemScrollerHider())
        }
        // `.never`: with scroll bars always shown, which a mouse alone brings, `.hidden` keeps a 17 pt scroller column
        // and the rows end short of the address field.
        .scrollIndicators(.never)
        .onScrollGeometryChange(for: SlimScrollMetrics.self) { geometry in
            SlimScrollMetrics(offset: geometry.contentOffset.y + geometry.contentInsets.top, content: geometry.contentSize.height, viewport: geometry.containerSize.height)
        } action: { old, new in
            scrollMetrics = new
            // Any movement of the list shows the indicator, scrolled by hand or by a shortcut.
            if abs(new.offset - old.offset) > 0.5 { showsScrollIndicator = true }
        }
        .task(id: scrollMetrics.offset) {
            // Hides it a moment after the list stops moving.
            guard showsScrollIndicator, !isUserScrolling else { return }
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { showsScrollIndicator = false }
        }
        .overlay(alignment: .topTrailing) {
            // A 6 pt pill instead of the system's thick one; it appears while you scroll and fades after.
            if scrollMetrics.needsIndicator {
                Capsule()
                    .fill(Color.primary.opacity(0.5))
                    .frame(width: 6, height: scrollMetrics.thumbHeight)
                    .offset(y: scrollMetrics.thumbOffset)
                    .padding(.trailing, 3)
                    .opacity(showsScrollIndicator && !windowState.isSidebarResizeHovered ? 1 : 0)
                    .animation(NookDesign.Motion.defaultEffects, value: showsScrollIndicator)
                    .allowsHitTesting(false)
            }
        }
        .onScrollPhaseChange { _, phase in
            // Tracking alone (a finger resting on the pad) is not scrolling.
            isUserScrolling = phase == .interacting || phase == .decelerating
            if isUserScrolling { showsScrollIndicator = true }
        }
        .task(id: isUserScrolling) {
            guard !isUserScrolling else { return }
            do {
                try await Task.sleep(for: .milliseconds(650))
                showsScrollIndicator = false
            } catch {
                // A new scroll cancels the pending hide.
            }
        }
        .onDisappear {
            isUserScrolling = false
            showsScrollIndicator = false
        }
        .contentShape(Rectangle())
        .frame(minWidth: 0, maxWidth: outerWidth, alignment: .leading)
    }

    // MARK: - Sections

    private func sectionList(_ section: Parent, rows allRows: [Row], split: SplitPair?, showsTail: Bool,
                             zone: DropZoneID? = nil) -> some View {
        // The pair is one row at its anchor; the other half's own row is hidden.
        let rows = split.map { split in allRows.filter { !split.contains($0.id) || $0.id == split.anchorID } } ?? allRows
        // The pinned section is two lists: the space folder's, and the one pinned apart from it.
        let apart: Bool? = if case .pinned = section { if case .apart = zone { true } else { false } } else { nil }
        let zone = zone ?? .section(section)
        // The space folder's own list sits on the space's ground: a folder's ground in it is as wide as that one.
        let onSpaceGround = apart == false && !isCompact
        let position = dragSession.dropPosition?.zone == zone ? dragSession.dropPosition : nil
        let isSource = dragSession.isDragging && dragSession.sourceZone == zone
        let isDestination = position != nil || (isSource && dragSession.dropPosition == nil && dragSession.activeZone == zone)
        let boundary = position.map { $0.index + ($0.placement == .after ? 1 : 0) }
        let preview = TabReorderPreview(
            rows: rows, draggedID: dragSession.draggedItem?.tabId ?? spaceID,
            destinationBoundary: boundary, sourceInThisSection: isSource,
            isDestination: isDestination, isIntoFolder: position?.placement == .into
        )
        // Where a drop lands between rows, they part for it. Into a folder nothing moves: it would slide off the pointer.
        let gap = isDestination ? preview.gapIndex : nil
        return NookDropZoneHostView(
            zoneID: zone,
            layout: .rows(rows),
            manager: dragSession,
            onDrop: { itemID, position in
                tabs.drop(itemID, in: windowState, apart: apart) {
                    tabs.drop(itemID, at: position, section: section, rows: rows)
                }
            }
        ) {
            VStack(spacing: 0) {
                let content = Group {
                    // A folder and its rows together: they stay inside it as it opens and closes. A dragged one may leave it.
                    ForEach(Self.groups(rows), id: \.id) { group in
                        VStack(spacing: 0) {
                            ForEach(Array(zip(group.range, rows[group.range])), id: \.1.id) { index, row in
                                let shaded = NookDragSessionManager.isOnFolderGround(rows, index)
                                let pad = NookDragSessionManager.folderPadding(rows, index)
                                let header = NookDragSessionManager.groupHeader(rows, index)
                                let headerHeight = header == nil ? 0 : NookDesign.Tab.groupHeader
                                let offset = dragSession.isFinishingDrag || gap != nil ? CGFloat(preview.rowOffset(for: row.id)) * NookDesign.Tab.stride : 0
                                rowView(row, zone: zone, split: split, isDropTarget: position == DropPosition(zone: zone, index: index, placement: .into))
                                    .padding(.leading, isCompact ? 0 : CGFloat(row.depth) * NookDesign.Spacing.folderIndent)
                                    // A row's own fill stays 4 pt inside its folder's ground.
                                    .padding(.horizontal, shaded && !isCompact && !onSpaceGround ? NookDesign.Spacing.xs : 0)
                                    .padding(.top, pad.top - headerHeight - pad.outsideTop)
                                    .padding(.bottom, pad.bottom - pad.outsideBottom)
                                    .background {
                                        if shaded {
                                            folderShade(top: row.depth == 0,
                                                        bottom: index == rows.count - 1 || rows[index + 1].depth == 0)
                                                .padding(.horizontal, onSpaceGround ? -NookDesign.Spacing.xs : 0)
                                        }
                                    }
                                    // The ground keeps 4 pt from its neighbours, as it does from its own rows.
                                    .padding(.top, pad.outsideTop)
                                    .padding(.bottom, pad.outsideBottom)
                                    // Tidy's separator sits above the row, outside a folder's ground.
                                    .padding(.top, headerHeight)
                                    .overlay(alignment: .top) {
                                        if let header { SpaceSeparator(name: isCompact ? nil : header).frame(height: headerHeight) }
                                    }
                                    .transition(.asymmetric(
                                        insertion: .identity,
                                        removal: .opacity
                                    ))
                                    // In a list that opens for it the box stands in for the row; elsewhere the row stays, dimmed.
                                    .opacity(preview.containsDraggedRow(id: row.id) ? (dragSession.isFinishingDrag || gap != nil ? 0 : 0.3) : 1)
                                    .offset(y: offset)
                                    .animation(reduceMotion ? nil : NookDesign.Motion.tabReorder, value: offset)
                            }
                        }
                        // Rows clip as the folder closes; its ground, wider than its rows, never does.
                        .clipShape(FoldClip(clips: group.folds && !dragSession.isDragging))
                    }
                }
                if dragSession.isDragging {
                    VStack(spacing: 0) { content }
                } else {
                    LazyVStack(spacing: 0) { content }
                        // Keep row identities stable so remaining tabs slide into the gap.
                        // Apply the same layout animation to temporary and pinned rows.
                        .animation(reduceMotion ? nil : NookDesign.Motion.fastSpatial, value: rows.map(\.id))
                }
                // Room for the parted rows. The list pinned apart has it already, in the place to pin below it.
                if !isSource, gap != nil, !rows.isEmpty, apart != true {
                    Color.clear.modifier(OpeningSlot())
                }

                if allRows.isEmpty, !showsTail {
                    emptySectionSlot(isActive: dragSession.activeZone == zone)
                }

                if showsTail {
                    Color.clear
                        .contentShape(Rectangle())
                        .conditionalWindowDrag()
                        .frame(minHeight: NookDesign.Size.dropTail, maxHeight: .infinity)
                }
            }
            // Icons stay centred: the plain stack a drag swaps in is only as wide as its rows.
            .frame(minWidth: 0, maxWidth: innerWidth, alignment: isCompact ? .center : .leading)
            .overlay(alignment: .topLeading) {
                if !dragSession.isFinishingDrag, dragSession.isDragging, let gap, !rows.isEmpty || showsTail {
                    emptySectionSlot(isActive: true, rows: preview.draggedRowCount)
                        .padding(.leading, isCompact ? 0 : CGFloat(dragSession.dropDepth) * NookDesign.Spacing.folderIndent)
                        .frame(maxWidth: .infinity)
                        .offset(y: NookDragSessionManager.rowTop(rows, gap)
                                + (rows.indices.contains(gap) ? NookDragSessionManager.folderPadding(rows, gap).top : 0))
                        .animation(reduceMotion ? nil : NookDesign.Motion.tabReorder, value: gap)
                        .transition(.identity)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
    }

    /// A row at the top level, with the rows inside it.
    private struct RowGroup: Identifiable {
        let id: UUID
        var range: Range<Int>
        let folds: Bool
    }

    private static func groups(_ rows: [Row]) -> [RowGroup] {
        rows.indices.reduce(into: []) { groups, index in
            if rows[index].depth == 0 || groups.isEmpty {
                groups.append(RowGroup(id: rows[index].id, range: index..<index + 1, folds: rows[index].item.isFolder || rows[index].hasChildren))
            } else {
                groups[groups.count - 1].range = groups[groups.count - 1].range.lowerBound..<index + 1
            }
        }
    }

    /// An empty place for a tab, or for as many rows as a folder takes with it.
    private func emptySectionSlot(isActive: Bool, rows: Int = 1) -> some View {
        NookDesign.Radius.shape(NookDesign.Tab.radius)
            .strokeBorder(style: StrokeStyle(lineWidth: NookDesign.Size.hairlineWidth, dash: [NookDesign.Spacing.sm, NookDesign.Spacing.xs]))
            .foregroundStyle(isActive ? NookDesign.Surface.dropBorderActive : NookDesign.Surface.dropBorderIdle)
            .background(NookDesign.Radius.shape(NookDesign.Tab.radius).fill(isActive ? NookDesign.Surface.fillPressed : Color.clear))
            .frame(width: isCompact ? NookDesign.Size.chromeControl : nil, height: CGFloat(max(1, rows)) * NookDesign.Tab.stride - 2 * NookDesign.Tab.verticalInset)
            .padding(.vertical, NookDesign.Tab.verticalInset)
            .animation(NookDesign.Motion.quick, value: isActive)
    }

    @ViewBuilder
    private func rowView(_ row: Row, zone: DropZoneID, split: SplitPair?, isDropTarget: Bool) -> some View {
        if let split, row.id == split.anchorID {
            SplitTabRow(left: split.left, right: split.right, zoneID: zone, compact: isCompact)
        } else {
            let session = tabs.session(for: row.item.id)
            let group = windowState.multiSelection.contains(row.id) ? tabs.selectedItems(in: windowState) : []
            NookDragSourceView(
                item: NookDragItem(tabId: row.item.id, title: tabs.title(for: row.item), urlString: tabs.currentURL(for: row.item)?.absoluteString ?? "",
                                    count: group.contains(row.id) ? group.count : nil),
                icon: row.item.isFolder ? Image(systemName: "folder.fill") : session?.favicon,
                zoneID: zone,
                manager: dragSession
            ) {
                if isCompact, row.item.isFolder {
                    folderCell(row.item, isDropTarget: isDropTarget)
                } else if isCompact {
                    SpaceTab(item: row.item, hasChildren: row.hasChildren, compact: true)
                        .iconSidebarLabel(tabs.title(for: row.item))
                } else if row.item.isFolder {
                    TabFolderView(item: row.item, spaceID: spaceID, isDropTarget: isDropTarget)
                } else {
                    SpaceTab(item: row.item, hasChildren: row.hasChildren)
                }
            }
            .id(row.item.id)
        }
    }

    // MARK: - Split

    private struct SplitPair {
        let left: Item
        let right: Item
        /// The row the pair is drawn at.
        let anchorID: UUID

        func contains(_ id: UUID) -> Bool { id == left.id || id == right.id }
    }

    /// The window's split pair, anchored at the left tab's row, or the right tab's when the left
    /// has no visible row (a favorite, or inside a closed folder).
    private func splitPair(in rows: [Row]) -> SplitPair? {
        guard let split = windowState.split,
              let left = tabs.item(split.leftItemID), let right = tabs.item(split.rightItemID),
              let anchor = [left.id, right.id].first(where: { id in rows.contains { $0.id == id } })
        else { return nil }
        return SplitPair(left: left, right: right, anchorID: anchor)
    }

    // MARK: - New Tab

    private var newTabButton: some View {
        Button {
            commandPalette.open()
        } label: {
            HStack(spacing: NookDesign.Tab.iconInset) {
                NookSymbol("plus", size: 20)
                    .font(.system(size: NookDesign.Size.favicon, weight: .medium))
                Text("New Tab")
                    .font(NookDesign.Tab.font)
                Spacer(minLength: 0)
                if isNewTabHovering {
                    Text("⌘T")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(isNewTabHovering ? .secondary : .tertiary)
            .padding(.leading, NookDesign.Tab.iconInset)
            .padding(.trailing, NookDesign.Tab.textInset)
            .frame(height: NookDesign.Tab.height)
            .frame(maxWidth: .infinity)
            .background(isNewTabHovering ? palette?.hover ?? NookDesign.Surface.hover : Color.clear)
            .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
            .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
            .padding(.vertical, NookDesign.Tab.verticalInset)
        }
        .buttonStyle(NookTabButtonStyle())
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) { isNewTabHovering = hovering }
        }
    }
}


/// Where the sidebar list is scrolled to, and the slim indicator that follows from it.
struct SlimScrollMetrics: Equatable {
    var offset: CGFloat = 0
    var content: CGFloat = 0
    var viewport: CGFloat = 0

    var needsIndicator: Bool { content > viewport + 1 && viewport > 0 }
    var thumbHeight: CGFloat { max(28, viewport * viewport / max(content, 1)) }
    var thumbOffset: CGFloat {
        let travel = max(viewport - thumbHeight, 0)
        let scrollable = max(content - viewport, 1)
        return min(max(offset / scrollable, 0), 1) * travel
    }
}


/// Turns off the vertical scrollers of the sidebar's scroll views, so only the slim indicator shows. The tab list's
/// scroll view is made a moment after the sidebar appears and uses the wide "legacy" scroller on a Mac set to always
/// show scroll bars, so this runs a few times, until the list exists.
private struct SystemScrollerHider: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        for delay in [0.1, 0.6, 1.5, 3.0, 6.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak view] in
                guard let root = view?.window?.contentView else { return }
                func visit(_ v: NSView) {
                    if v is WKWebView { return }   // a page keeps its own scrollbar
                    if let scroll = v as? NSScrollView, scroll.hasVerticalScroller {
                        scroll.hasVerticalScroller = false
                        scroll.verticalScroller?.isHidden = true
                    }
                    v.subviews.forEach(visit)
                }
                visit(root)
            }
        }
    }
}

/// Opens from nothing to a row's height, so what is below slides down rather than jumps.
private struct OpeningSlot: ViewModifier {
    @State private var open = false

    func body(content: Content) -> some View {
        content
            .frame(height: open ? NookDesign.Tab.stride : 0, alignment: .top)
            .opacity(open ? 1 : 0)
            .onAppear { withAnimation(NookDesign.Motion.fastSpatial) { open = true } }
    }
}

/// Clips top and bottom only: rows go under a folder's edge as it opens or closes, and a ground wider than its rows
/// is never cut at the sides.
private struct FoldClip: Shape {
    let clips: Bool
    func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: -4000, dy: clips ? 0 : -4000)) }
}
