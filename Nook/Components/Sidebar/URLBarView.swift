// Licensed under GPL-3.0. See LICENSE.
//
//  URLBarView.swift
//  Nook
//
//  Created by Maciek Bagiński on 28/07/2025.
//

import SwiftUI
import AppKit
import NookDesign
import NookWeb
import NookUI
import NookSettings

struct URLBarView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject private var hoverManager: HoverSidebarManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) var nookSettings
    @Environment(\.nookSidebarPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering: Bool = false
    @State private var showCheckmark: Bool = false
    @State private var showSiteSettings = false
    @State private var confirmClearSiteData = false
    @State private var isEditing = false
    @State private var addressText = ""
    @State private var selectedSuggestion: SearchManager.SearchSuggestion?
    @State private var prefilledAddress = ""
    @State private var searchManager = SearchManager()
    @FocusState private var addressFocused: Bool
    var isSidebarHovered: Bool
    var splitItemID: UUID? = nil

    var body: some View {
        addressPresentation
        .onChange(of: addressText) { _, value in
            guard isEditing else { return }
            selectedSuggestion = nil
            guard value != prefilledAddress else {
                searchManager.clearSuggestions()
                return
            }
            searchManager.searchSuggestions(for: value, includeWebSuggestions: !isLikelyURL(value))
        }
        .onChange(of: searchManager.suggestions) { _, _ in
            if let selectedSuggestion, !inlineSuggestions.contains(selectedSuggestion) {
                self.selectedSuggestion = nil
            }
        }
        .onChange(of: addressFocused) { _, focused in
            if splitItemID == nil, !focused {
                // Let a suggestion button's click finish before removing its overlay.
                DispatchQueue.main.async {
                    if !addressFocused { cancelEditing() }
                }
            }
        }
        .onChange(of: windowState.selectedItemID) { _, _ in cancelEditing() }
        .onChange(of: windowState.split) { _, split in
            if let splitItemID, split?.leftItemID != splitItemID && split?.rightItemID != splitItemID {
                cancelEditing()
            }
        }
        .onChange(of: windowState.spaceID) { _, _ in cancelEditing() }
        .onChange(of: windowState.commandPalette?.isVisible) { _, visible in
            if visible == true { cancelEditing() }
        }
        .onDisappear { cancelEditing() }
        .background {
            if let manager = browserManager.extensionManager(for: windowState) {
                ActionAnchorView(extensionId: "", extensionSet: manager)
            }
        }
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovering = hovering
            }
        }
        
    }
    
    @ViewBuilder
    private var addressPresentation: some View {
        let session = splitItemID == nil
            ? browserManager.tabs.selectedSession(in: windowState)
            : splitItemID.flatMap { browserManager.tabs.session(for: $0) }
        collapsedAddress(session: session)
        .frame(maxWidth: .infinity, minHeight: controlHeight, maxHeight: controlHeight)
        // FORK: no load bar in the address field; as in Arc, the reload button turns into stop while loading.
        .clipShape(RoundedRectangle(cornerRadius: NookDesign.Tab.radius, style: .continuous))
        .background {
            RoundedRectangle(cornerRadius: NookDesign.Tab.radius, style: .continuous)
                .fill(splitItemID != nil ? .clear
                      : isHovering ? palette?.tileHover ?? NookDesign.Surface.fieldHover : palette?.tile ?? NookDesign.Surface.field)
        }
        // FORK: the load tint, in the space's colour (see PageLoadingProgressBar).
        .background(alignment: .leading) {
            PageLoadingProgressBar(session: session, color: browserManager.gradientColorManager.accentColor)
        }
        // Report the frame in the window space so we can overlay the mini palette above all content
        .background {
            if splitItemID == nil {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: URLBarFramePreferenceKey.self,
                        value: proxy.frame(in: .named("WindowSpace"))
                    )
                }
            }
        }
        .overlay(alignment: nookSettings.sidebarPosition == .right ? .topTrailing : .topLeading) {
            if isEditing, splitItemID == nil {
                // In place (Settings > Appearance): the bar's own width; else the wider pop-up.
                expandedAddressPanel
                    .frame(width: nookSettings.addressEditsInPlace ? nil : expandedPanelWidth)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(AddressOutsideClickRegion(onOutsideClick: cancelEditing))
            }
        }
        .background {
            if isEditing, splitItemID != nil {
                AddressAnchoredPanel(width: expandedPanelWidth) {
                    expandedAddressPanel
                        .frame(width: expandedPanelWidth)
                        .fixedSize(horizontal: false, vertical: true)
                        .environment(\.colorScheme, colorScheme)
                        .vegaText()
                        .background(AddressOutsideClickRegion(onOutsideClick: cancelEditing))
                }
            }
        }
        .zIndex(isEditing ? 100 : 0)
    }

    @ViewBuilder
    private func collapsedAddress(session: PageSession?) -> some View {
        ZStack {
            if let splitItemID, let item = browserManager.tabs.item(splitItemID) {
                HStack(spacing: NookDesign.Spacing.sm) {
                    ItemFavicon(item: item, session: session)
                        .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                    Text(browserManager.tabs.title(for: item))
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .padding(.horizontal, NookDesign.Spacing.rowPadding)
                .frame(height: NookDesign.Size.navRow)
                .contentShape(Rectangle())
                .pointerStyle(.horizontalText)
                .onTapGesture {
                    guard !isEditing else { return }
                    beginEditing(addressText(for: session) ?? item.url?.absoluteString ?? "")
                }
                .modifier(AddressActivationAccessibility(enabled: !isEditing) {
                    beginEditing(addressText(for: session) ?? item.url?.absoluteString ?? "")
                })
                .vegaHelp("Search or Enter URL...")
                .nookGlassSurface(in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
            } else {
                sidebarAddress(session: session)
                    .vegaContextMenu {
                        if let session {
                            Button("Copy Link") { copyURLToClipboard(session.url.absoluteString) }
                                .vegaShortcut("copy_current_url")
                        }
                        Button("Paste and Go") {
                            guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                  !text.isEmpty else { return }
                            submitAddress(SearchManager.SearchSuggestion(text: text, type: isLikelyURL(text) ? .url : .search))
                        }
                        .disabled(NSPasteboard.general.string(forType: .string) == nil)
                    }
            }
        }
    }

    private func sidebarAddress(session: PageSession?) -> some View {
        HStack(spacing: NookDesign.Spacing.sm) {
                // The address edits in place; the global command palette remains separate.
                Group {
                    if session != nil {
                        HStack(spacing: NookDesign.Spacing.xs) {
                            // HTTPS is the norm, so only a page that is not gets a mark.
                            if isInsecure(for: session) {
                                Image(systemName: "lock.open.fill")
                                    .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            // Two texts so a narrow sidebar cuts the path first and then the
                            // host's head: `accounts.google.com.x.evil.tld` must keep `evil.tld`.
                            HStack(spacing: 0) {
                                Text(displayHost(for: session)).foregroundStyle(.primary.opacity(0.8))
                                    .truncationMode(.head)
                                    .layoutPriority(1)
                                Text(displayPath(for: session)).foregroundStyle(.tertiary)
                                    .truncationMode(.tail)
                            }
                            .font(NookDesign.Font.bodyRegular) // FORK: Arc's address text (was 12 medium); a lighter color reads as Arc's lighter weight
                            .lineLimit(1)
                            if let errors = devErrorCount(for: session) {
                                Button {
                                    browserManager.toggleDevPanel(.console)
                                } label: {
                                    Text("\(errors)")
                                        .font(NookDesign.Font.micro.monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, NookDesign.Spacing.xs)
                                        .background(NookDesign.Radius.shape(NookDesign.Radius.xs).fill(.red))
                                }
                                .buttonStyle(.plain)
                                .vegaHelp("Console")
                            }
                        }
                    } else {
                        HStack(spacing: NookDesign.Spacing.xs) {
                            NookSymbol("magnifyingglass", size: 16)
                                .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                                .foregroundStyle(textColor)
                            Text("Search or Enter URL...")
                                .font(NookDesign.Font.secondary)
                                .foregroundStyle(textColor)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .pointerStyle(.horizontalText)
                .onTapGesture {
                    guard !isEditing else { return }
                    beginEditing(addressText(for: session) ?? "")
                }
                .modifier(AddressActivationAccessibility(enabled: !isEditing) {
                    beginEditing(addressText(for: session) ?? "")
                })

                // FORK: Arc's field has no separate site-settings button; Site Controls covers it.
                if false, !isEditing, !windowState.isIncognito, isHovering || showSiteSettings || confirmClearSiteData, let session {
                    SiteSettingsButton(session: session, isPresented: $showSiteSettings, confirmClear: $confirmClearSiteData)
                        .onChange(of: showSiteSettings || confirmClearSiteData) { _, open in
                            hoverManager.setSiteSettingsOpen(open, in: windowState.id)
                        }
                        .onDisappear { hoverManager.setSiteSettingsOpen(false, in: windowState.id) }
                }

                // Reader view (shown on hover for ordinary web pages)
                if !isEditing, isHovering, let session, session.canShowReader {
                    Button { session.toggleReader() } label: {
                        AnimatedIcon("book-open", fallback: "doc.text")
                    }
                    .accessibilityLabel(session.isReaderActive ? "Hide Reader" : "Show Reader")
                    .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: NookDesign.Radius.sm))
                    .foregroundStyle(session.isReaderActive ? NookDesign.Surface.accent : Color.primary)
                    .vegaHelp(session.isReaderActive ? "Hide Reader" : "Show Reader (⌥⌘R)")
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }

                // Copy link button (show on hover when tab is selected)
                if !isEditing, isHovering, let session {
                    Button {
                        copyURLToClipboard(session.url.absoluteString)
                    } label: {
                        if showCheckmark { Image(systemName: "checkmark") } else { AnimatedIcon("copy", fallback: "link") }
                    }
                    .accessibilityLabel("Copy Link")
                    .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: NookDesign.Radius.sm))
                    .foregroundStyle(Color.primary)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .contentTransition(.symbolEffect(.replace))
                }

                // At the right edge, hovered or not, until the page changes. While the pointer is away it is also what
                // the panel hangs from.
                if !isEditing, session?.blockedPopup != nil {
                    BlockedPopupButton(anchorsPanel: !(isHovering || windowState.isExtensionLibraryVisible))
                }

                // Pinned extension buttons + library button
                // FORK: as in Arc, extensions and site controls show while the pointer is over the field
                // (or while the library panel they open is up), not at rest.
                if !isEditing, isHovering || windowState.isExtensionLibraryVisible, let extensionManager = browserManager.extensionManager(for: windowState) {
                    let pinnedIDs = browserManager.nookSettings?.pinnedExtensionIDs ?? []
                    let pinnedExtensions = extensionManager.installedExtensions.filter { pinnedIDs.contains($0.id) }

                    if !pinnedExtensions.isEmpty {
                        ExtensionActionView(extensions: pinnedExtensions)
                            .environmentObject(browserManager)
                    }

                    ExtensionLibraryButton()
                        .environmentObject(browserManager)
                        .onAppear {
                            let installedIDs = extensionManager.installedExtensions
                                .filter { $0.isEnabled }
                                .map { $0.id }
                            browserManager.nookSettings?.migrateExtensionPinStateIfNeeded(installedExtensionIDs: installedIDs)
                        }
                }
            }
            // The text keeps a title's distance from the ends; a button at the end sits as far in as from the top.
            .padding(.leading, textEnd)
            .padding(.trailing, !isEditing && (isHovering || windowState.isExtensionLibraryVisible || session?.blockedPopup != nil)
                     ? (NookDesign.Size.chromeControl - NookDesign.Size.iconButton) / 2 : textEnd)
    }

    private var textEnd: CGFloat {
        NookDesign.Tab.textInset(height: NookDesign.Size.chromeControl, fontSize: 13)
    }

    private var controlHeight: CGFloat {
        splitItemID == nil ? NookDesign.Size.chromeControl : NookDesign.Size.navRow
    }

    private var isComposingAddress: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
    }

    private var inlineSuggestions: [SearchManager.SearchSuggestion] {
        let typed = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty || addressText == prefilledAddress { return initialLocalSuggestions }
        let primary = SearchManager.SearchSuggestion(text: typed, type: isLikelyURL(typed) ? .url : .search)
        let found = searchManager.suggestions.filter {
            $0.text.caseInsensitiveCompare(typed) != .orderedSame
        }
        return [primary] + found.prefix(5)
    }

    private var selectedSuggestionIndex: Int {
        guard let selectedSuggestion else { return showsInitialSuggestions ? -1 : 0 }
        return inlineSuggestions.firstIndex(of: selectedSuggestion) ?? (showsInitialSuggestions ? -1 : 0)
    }

    private func moveSuggestionSelection(by direction: Int) {
        let suggestions = inlineSuggestions
        guard !suggestions.isEmpty else { return }
        let index = min(suggestions.count - 1, max(showsInitialSuggestions ? -1 : 0, selectedSuggestionIndex + direction))
        selectedSuggestion = index < 0 || (!showsInitialSuggestions && index == 0) ? nil : suggestions[index]
    }

    @ViewBuilder
    private var inlineAddressField: some View {
        if splitItemID != nil {
            SplitAddressSearchField(text: $addressText,
                                    onSubmit: { submitAddress() },
                                    onCancel: cancelEditing,
                                    onMove: moveSuggestionSelection,
                                    onEndEditing: cancelEditing)
                .frame(height: 22)
        } else {
            TextField("Search or Enter URL...", text: $addressText)
                .textFieldStyle(.plain)
                // In place it keeps the bar's own address text.
                .font(nookSettings.addressEditsInPlace ? NookDesign.Font.bodyRegular : NookDesign.Font.secondary)
                .focused($addressFocused)
                .onSubmit { submitAddress() }
                .onExitCommand { cancelEditing() }
                .onKeyPress(.downArrow) {
                    guard !isComposingAddress else { return .ignored }
                    moveSuggestionSelection(by: 1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    guard !isComposingAddress else { return .ignored }
                    moveSuggestionSelection(by: -1)
                    return .handled
                }
                .onAppear {
                    addressFocused = true
                    DispatchQueue.main.async {
                        guard isEditing, addressFocused,
                              let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
                        editor.nookShowsSelection()
                        editor.selectAll(nil)
                    }
                }
        }
    }

    private var showsInitialSuggestions: Bool {
        addressText == prefilledAddress || addressText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Local open pages make useful initial rows without disclosing the current URL to a
    /// suggestion provider. The currently displayed page is excluded instead of repeated.
    private var initialLocalSuggestions: [SearchManager.SearchSuggestion] {
        guard let spaceID = windowState.spaceID else { return [] }
        return browserManager.tabs.items(inSpace: spaceID)
            .filter { !$0.isFolder && $0.id != (splitItemID ?? windowState.selectedItemID) }
            .prefix(6).compactMap { item in
                let session = browserManager.tabs.session(for: item.id)
                guard let url = session?.url ?? item.url, url.absoluteString != prefilledAddress else { return nil }
                let title = item.customTitle ?? session?.title ?? item.displayTitle
                let favicon = session?.favicon ?? FaviconCache.shared.swiftUIImage(forPage: url) ?? Image(systemName: "globe")
                let match = SearchManager.TabMatch(itemID: item.id, title: title, url: url, favicon: favicon)
                return SearchManager.SearchSuggestion(text: title, type: .tab(match))
            }
    }

    private var expandedPanelWidth: CGFloat {
        min(440, max(240, (NSApp.keyWindow?.contentView?.bounds.width ?? 480) - 32))
    }

    private var expandedAddressPanel: some View {
        let inPlace = splitItemID == nil && nookSettings.addressEditsInPlace
        return VStack(spacing: 0) {
            HStack(spacing: inPlace ? NookDesign.Spacing.xs : NookDesign.Spacing.lg) {
                NookSymbol("magnifyingglass", size: inPlace ? 16 : 20)
                    .font(.system(size: inPlace ? NookDesign.Size.rowGlyph : 16, weight: .medium))
                    .foregroundStyle(.secondary)
                inlineAddressField
            }
            .padding(.horizontal, inPlace ? NookDesign.Spacing.lg : NookDesign.Spacing.xl)
            .frame(height: inPlace ? controlHeight : 50)
            // No line under the field, as in the new-tab dialog.
            if !inlineSuggestions.isEmpty {
                inlineSuggestionList
            }
        }
        // FORK: glass with a lit edge; the solid #181818 card vanished over dark pages. In the bar's own colour, so it
        // grows out of the bar and shrinks back into it without changing colour.
        .nookGlassSurface(in: NookDesign.Radius.shape(inPlace ? NookDesign.Tab.radius : NookDesign.Tab.panelRadius),
                          tint: palette?.tile ?? NookDesign.Surface.field)
    }

    private var inlineSuggestionList: some View {
        VStack(spacing: 0) {
            ForEach(Array(inlineSuggestions.enumerated()), id: \.offset) { index, suggestion in
                Button {
                    submitAddress(suggestion)
                } label: {
                    HStack(spacing: NookDesign.Spacing.lg) {
                        AddressSuggestionFavicon(suggestion: suggestion)
                            .frame(width: 20, height: 20)
                        HStack(spacing: NookDesign.Spacing.sm) {
                            Text(suggestionTitle(suggestion))
                                .font(NookDesign.Font.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                            if let host = suggestionURL(suggestion)?.host {
                                Text("— " + host)
                                    .font(NookDesign.Font.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.head)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, NookDesign.Spacing.lg)
                    .frame(maxWidth: .infinity, minHeight: 45, maxHeight: 45, alignment: .leading)
                    .background(index == selectedSuggestionIndex ? NookDesign.Surface.fillPressed : .clear)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
        }
        .padding(NookDesign.Spacing.sm)
    }

    private func suggestionURL(_ suggestion: SearchManager.SearchSuggestion) -> URL? {
        switch suggestion.type {
        case .history(let entry): return entry.url
        case .tab(let match): return match.url
        case .url: return URL(string: normalizeURL(suggestion.text, queryTemplate: SearchProvider.google.queryTemplate))
        case .search, .command: return nil
        }
    }

    private func suggestionIcon(_ suggestion: SearchManager.SearchSuggestion) -> String {
        switch suggestion.type {
        case .history: return "clock"
        case .search: return "magnifyingglass"
        case .url, .tab: return "globe"
        case .command: return "command"
        }
    }

    private func suggestionTitle(_ suggestion: SearchManager.SearchSuggestion) -> String {
        if case .history(let entry) = suggestion.type { return entry.displayTitle }
        if case .tab(let match) = suggestion.type { return match.title }
        return suggestion.text
    }

    private func beginEditing(_ address: String) {
        searchManager.setTabs(browserManager.tabs, window: windowState)
        searchManager.setHistoryManager(browserManager.historyManager)
        prefilledAddress = address
        addressText = address
        selectedSuggestion = nil
        searchManager.clearSuggestions()
        isEditing = true
        windowState.isAddressEditing = true
        windowState.isSidebarResizeHovered = false
        hoverManager.setAddressEditing(true, in: windowState.id)
    }

    private func cancelEditing() {
        guard isEditing else { return }
        windowState.isAddressEditing = false
        hoverManager.setAddressEditing(false, in: windowState.id)
        isEditing = false
        addressFocused = false
        searchManager.clearSuggestions()
    }

    private func submitAddress(_ chosen: SearchManager.SearchSuggestion? = nil) {
        guard !isComposingAddress else { return }
        let suggestions = inlineSuggestions
        let selected = selectedSuggestion.flatMap { selection in suggestions.first { $0 == selection } }
        let typed = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = typed.isEmpty ? nil : SearchManager.SearchSuggestion(text: typed, type: isLikelyURL(typed) ? .url : .search)
        guard let suggestion = chosen ?? selected ?? fallback else { return }
        if splitItemID == nil, case .tab(let match) = suggestion.type {
            guard browserManager.tabs.item(match.itemID) != nil else { return }
            cancelEditing()
            browserManager.tabs.select(match.itemID, in: windowState)
            return
        }
        let url: URL?
        switch suggestion.type {
        case .history(let entry): url = entry.url
        case .tab(let match): url = match.url
        case .url, .search:
            let template = browserManager.nookSettings?.resolvedSearchEngineTemplate ?? SearchProvider.google.queryTemplate
            url = URL(string: normalizeURL(suggestion.text, queryTemplate: template))
        case .command: url = nil
        }
        guard let url else { return }
        cancelEditing()
        if let splitItemID {
            guard let split = windowState.split,
                  split.leftItemID == splitItemID || split.rightItemID == splitItemID,
                  !browserManager.tabs.isPageShownElsewhere(splitItemID, from: windowState),
                  let session = browserManager.tabs.ensureSession(for: splitItemID) else { return }
            session.load(url)
            browserManager.tabs.select(splitItemID, in: windowState)
            return
        }
        // Never navigate a live page owned by another window.
        let canReplace = browserManager.tabs.controllableSession(in: windowState) != nil
        browserManager.tabs.open(url: url, in: windowState,
                                 placement: canReplace ? .replaceCurrent : .newTab)
    }

    private var textColor: Color {
        .secondary
    }
    
    private func displayURL(for session: PageSession?) -> String {
        guard let session else { return "" }
        // One of Look It Up's pages shows what was asked, not the file it is kept in.
        return browserManager.lookupRequest(for: session.url) ?? formatURL(session.url)
    }

    /// What editing the address starts from: the request for one of Look It Up's pages.
    private func addressText(for session: PageSession?) -> String? {
        browserManager.lookupRequest(for: session?.url) ?? session?.url.absoluteString
    }

    private func isInsecure(for session: PageSession?) -> Bool { session?.url.scheme == "http" }
    /// The host, carrying the port when the URL names a non-default one. A development
    /// server at `localhost:3000` is a different origin from one at `localhost:8080`, so
    /// dropping the port left the bar showing the wrong thing. `URL.port` reports a port
    /// that was written out even when it is the scheme's default, so `https://x.com:443`
    /// still reads as `x.com`.
    private func displayHost(for session: PageSession?) -> String {
        // FORK: Show Full URL (from Dia) keeps the scheme in front of the host.
        if FullURLDisplay.shared.isOn, let url = session?.url, let host = url.nookDisplayHost, let scheme = url.scheme {
            return "\(scheme)://\(host)"
        }
        return session?.url.nookDisplayHost ?? displayURL(for: session)
    }
    private func displayPath(for session: PageSession?) -> String {
        guard let url = session?.url, url.host != nil else { return "" }
        if FullURLDisplay.shared.isOn {
            var rest = url.path.isEmpty ? "/" : url.path
            if let query = url.query { rest += "?" + query }
            if let fragment = url.fragment { rest += "#" + fragment }
            return rest
        }
        let path = url.path
        // A developer's own server shows its query too: it is usually what is being tested.
        if isDevPage(session), let query = url.query { return path + "?" + query }
        // FORK: as in Arc the field shows the domain alone; the path comes with Show Full URL (above).
        return ""

    }

    private func isDevPage(_ session: PageSession?) -> Bool {
        guard let session, browserManager.nookSettings?.developerModeEnabled == true else { return false }
        return DevHosts.isDevHost(session.url)
    }

    /// Errors since load on a developer's own server, for the badge; nil hides it.
    private func devErrorCount(for session: PageSession?) -> Int? {
        guard isDevPage(session), let count = session?.devCapture?.errorCount, count > 0 else { return nil }
        return count
    }


        private func formatURL(_ url: URL) -> String {
            guard let host = url.host else {
                return url.absoluteString
            }
            
            let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            
            return cleanHost
        }
    
    private func copyURLToClipboard(_ urlString: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(urlString, forType: .string)
        
        // Show checkmark icon briefly
        withAnimation(NookDesign.Motion.standard) {
            showCheckmark = true
        }
        
        // Show toast notification
        windowState.isShowingCopyURLToast = true
        
        // Reset checkmark after 1 second
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            withAnimation(NookDesign.Motion.standard) {
                showCheckmark = false
            }
        }
        
        // Hide toast after 2 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            windowState.isShowingCopyURLToast = false
        }
    }
}

/// Expose the collapsed address as an actionable element without combining or overriding
/// the native text field's accessibility tree while editing.
private struct AddressActivationAccessibility: ViewModifier {
    let enabled: Bool
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { action() }
        } else {
            content
        }
    }
}

private struct AddressSuggestionFavicon: View {
    let suggestion: SearchManager.SearchSuggestion
    @State private var cached: NSImage?

    private var url: URL? {
        switch suggestion.type {
        case .history(let entry): return entry.url
        case .tab(let match): return match.url
        case .url: return URL(string: normalizeURL(suggestion.text, queryTemplate: SearchProvider.google.queryTemplate))
        case .search, .command: return nil
        }
    }

    var body: some View {
        Group {
            if case .tab(let match) = suggestion.type {
                match.favicon.resizable().scaledToFit()
            } else if let cached {
                Image(nsImage: cached).resizable().scaledToFit()
            } else {
                Image(systemName: url == nil ? "magnifyingglass" : "globe")
                    .font(.system(size: 16, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .task(id: url.flatMap(FaviconCache.pageKey)) {
            cached = nil
            if let url { cached = await FaviconCache.shared.cachedImage(forPage: url) }
        }
    }
}

/// A scoped local monitor dismisses the overlay without swallowing the outside click.
/// Its view covers the panel, so field and suggestion clicks stay inside.
private struct AddressOutsideClickRegion: NSViewRepresentable {
    let onOutsideClick: () -> Void

    final class Region: NSView {
        var onOutsideClick: (() -> Void)?
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let window = self.window else { return event }
                if event.window !== window || !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
                    self.onOutsideClick?()
                }
                return event
            }
        }
        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
    func makeNSView(context: Context) -> Region {
        let view = Region()
        view.onOutsideClick = onOutsideClick
        return view
    }
    func updateNSView(_ nsView: Region, context: Context) { nsView.onOutsideClick = onOutsideClick }
    static func dismantleNSView(_ nsView: Region, coordinator: ()) { nsView.stop() }
}

/// Mount above the web content in the same window: a pane's hosting view and mask would
/// otherwise clip the expanded editor. Its top edge stays aligned with the title.
private struct AddressAnchoredPanel<Content: View>: NSViewRepresentable {
    let width: CGFloat
    @ViewBuilder let content: () -> Content

    final class Anchor: NSView {
        var panelContent: Content?
        var panelWidth: CGFloat = 440
        private var hostingView: NSHostingView<Content>?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { removePanel() }
            else { updatePanel() }
        }

        override func layout() {
            super.layout()
            updatePanel()
        }

        func updatePanel() {
            guard let root = window?.contentView, let panelContent else { return }
            let host: NSHostingView<Content>
            if let hostingView {
                host = hostingView
            } else {
                host = NSHostingView(rootView: panelContent)
                host.safeAreaRegions = []
                hostingView = host
                root.addSubview(host, positioned: .above, relativeTo: nil)
            }
            let anchorRect = root.convert(bounds, from: self)
            let height = host.fittingSize.height
            let x = min(max(root.bounds.minX + 8, anchorRect.minX),
                        max(root.bounds.minX + 8, root.bounds.maxX - panelWidth - 8))
            let y = root.isFlipped ? anchorRect.minY : anchorRect.maxY - height
            host.frame = NSRect(x: x, y: y, width: panelWidth, height: height)
        }

        func setContent(_ content: Content) {
            panelContent = content
            hostingView?.rootView = content
            updatePanel()
        }

        func removePanel() {
            hostingView?.removeFromSuperview()
            hostingView = nil
        }
    }

    func makeNSView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.panelWidth = width
        anchor.panelContent = content()
        return anchor
    }

    func updateNSView(_ nsView: Anchor, context: Context) {
        nsView.panelWidth = width
        nsView.setContent(content())
    }

    static func dismantleNSView(_ nsView: Anchor, coordinator: ()) {
        nsView.removePanel()
    }
}

/// The expanded split editor lives in a separate hosting view, so give its native
/// field focus after attachment rather than sharing FocusState across hosting roots.
private struct SplitAddressSearchField: NSViewRepresentable {
    @Binding var text: String
    let onSubmit: () -> Void
    let onCancel: () -> Void
    let onMove: (Int) -> Void
    let onEndEditing: () -> Void

    final class Field: NSTextField {
        private var didRequestFocus = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, !didRequestFocus else { return }
            didRequestFocus = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                if window.makeFirstResponder(self) {
                    (self.currentEditor() as? NSTextView)?.nookShowsSelection()
                    self.currentEditor()?.selectAll(nil)
                }
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SplitAddressSearchField
        init(_ parent: SplitAddressSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            DispatchQueue.main.async { [weak self] in self?.parent.onEndEditing() }
        }

        func control(_ control: NSControl, textView: NSTextView,
                     doCommandBy commandSelector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)): parent.onSubmit()
            case #selector(NSResponder.cancelOperation(_:)): parent.onCancel()
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1)
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1)
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = "Search or Enter URL..."
        field.font = NookDesign.Font.appKit(14)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.stringValue = text
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search or Enter URL...")
        return field
    }

    func updateNSView(_ nsView: Field, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text { nsView.stringValue = text }
    }
}

extension NSTextView {
    /// FORK: the address bar sits on translucent glass, where the system's selection colour is blended into the
    /// material and selected text showed no highlight. The system's solid selection and its text colour read on
    /// every space colour.
    func nookShowsSelection() {
        selectedTextAttributes = [.backgroundColor: NSColor.selectedContentBackgroundColor,
                                  .foregroundColor: NSColor.alternateSelectedControlTextColor]
    }
}

extension URL {
    /// The host as the address bar shows it, with a non-default port; nil when there is no host.
    var nookDisplayHost: String? {
        guard let host else { return nil }
        let defaultPort = scheme == "https" ? 443 : (scheme == "http" ? 80 : nil)
        guard let port, port != defaultPort else { return host }
        return "\(host):\(port)"
    }
}
