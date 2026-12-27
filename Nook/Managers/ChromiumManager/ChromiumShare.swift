// Licensed under GPL-3.0. See LICENSE.
//
// A Chromium page's screen share (getDisplayMedia): Vega's picker, and the one share going on, which the sidebar shows.

import AppKit
import NookDesign
import NookUI
import NookWeb
import ScreenCaptureKit
import SwiftUI

@MainActor @Observable
final class ChromiumShare {
    static let shared = ChromiumShare()

    enum Kind: String, CaseIterable {
        case tab, window, screen
        var title: String { switch self { case .tab: "Tab"; case .window: "Window"; case .screen: "Entire Screen" } }
    }
    struct Choice { let kind: Kind, name: String, audio: Bool, host: String }

    /// What is shared; nil when nothing is.
    private(set) var choice: Choice?
    /// The page it goes to, and the tab it shows (nil for a window or screen).
    private(set) weak var page: ChromiumTabPage?
    private(set) weak var source: ChromiumTabPage?
    /// The site lets the shared tab change.
    private var canSwitch = false
    @ObservationIgnored private var asked: (page: String, choice: Choice)?

    var name: String { source?.session?.title ?? choice?.name ?? "" }

    func canShowInstead(_ other: ChromiumTabPage) -> Bool {
        canSwitch && source != nil && other !== source && other !== page && page.map(other.sharesProfile) == true
    }

    // MARK: What the helper says

    func changed(page id: String, source: ChromiumTabPage?, page: ChromiumTabPage?, canSwitch: Bool) {
        if let asked, asked.page == id { choice = asked.choice; self.asked = nil }
        self.page = page
        self.source = source
        self.canSwitch = canSwitch
    }
    func ended() { choice = nil; page = nil; source = nil; canSwitch = false }
    func stop() { page?.send("stopShare") }

    // MARK: Asking

    /// Vega's picker over the page's window. `answer` gets the method's message; an empty one refuses.
    func ask(for page: ChromiumTabPage, tabs: [ChromiumTabPage], host: String, audio: Bool, hiding helper: pid_t?, over window: NSWindow,
             answer: @escaping ([String: Any]) -> Void) {
        let picker = SharePicker(tabs: tabs, helper: helper)
        let alert = VegaAlert()
        alert.messageText = "Share your screen?"
        alert.informativeText = host
        alert.symbol = "display"
        let share = alert.addButton(withTitle: "Share")
        alert.addButton(withTitle: "Cancel")
        if audio {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Share audio"
        }
        share.isEnabled = false
        picker.onChoice = { [weak share] in share?.isEnabled = $0 }
        let view = NSHostingView(rootView: SharePickerView(picker: picker, confirm: { [weak share] in share?.performClick(nil) }))
        view.frame.size = SharePickerView.size
        alert.accessoryView = view
        alert.beginSheetModal(for: window) { [weak self] response in
            picker.close()
            guard response == .alertFirstButtonReturn, let chosen = picker.chosen else { return answer([:]) }
            let audio = audio && alert.suppressionButton?.state == .on
            self?.asked = (page.id, Choice(kind: picker.kind, name: chosen.name, audio: audio, host: host))
            answer(["what": picker.kind.rawValue, "source": chosen.source, "audio": audio])
        }
    }
}

/// What the picker offers: the profile's other Chromium tabs, the windows on screen and the screens, with a picture of each.
@MainActor @Observable
private final class SharePicker {
    struct Source: Identifiable {
        let id: String
        let name: String
        let icon: Image?
        /// What the helper takes: a tab's id, or macOS's number for the window or screen.
        let source: Any
        var picture: NSImage?
    }

    var kind = ChromiumShare.Kind.tab { didSet { selected = nil; if kind != .tab { loadScreen() } } }
    var selected: String? { didSet { onChoice?(chosen != nil) } }
    private(set) var sources: [ChromiumShare.Kind: [Source]] = [:]
    private(set) var isAllowed = CGPreflightScreenCaptureAccess()
    @ObservationIgnored var onChoice: ((Bool) -> Void)?
    @ObservationIgnored private let helper: pid_t?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var activated: NSObjectProtocol?

    var shown: [Source] { sources[kind] ?? [] }
    var chosen: Source? { shown.first { $0.id == selected } }

    init(tabs: [ChromiumTabPage], helper: pid_t?) {
        self.helper = helper
        sources[.tab] = tabs.compactMap { page in
            page.session.map { Source(id: page.id, name: $0.title, icon: $0.favicon, source: page.id) }
        }
        for page in tabs { page.takePicture { [weak self] in self?.put($0, on: page.id, in: .tab) } }
        // Allowed in System Settings meanwhile: the windows show once Vega is back in front.
        activated = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, !self.isAllowed, self.kind != .tab { self.loadScreen() } }
        }
    }

    func close() {
        loading?.cancel()
        activated.map(NotificationCenter.default.removeObserver)
    }

    func move(_ step: Int) {
        guard !shown.isEmpty else { return }
        let at = shown.firstIndex { $0.id == selected }
        selected = shown[min(max(at.map { $0 + step } ?? 0, 0), shown.count - 1)].id
    }

    /// Adds Vega to macOS's list, where the person turns it on.
    func allow() {
        _ = CGRequestScreenCaptureAccess()
        if let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(page) }
    }

    private func put(_ image: NSImage?, on id: String, in kind: ChromiumShare.Kind) {
        guard let image, let at = sources[kind]?.firstIndex(where: { $0.id == id }) else { return }
        sources[kind]?[at].picture = image
    }

    private func loadScreen() {
        isAllowed = CGPreflightScreenCaptureAccess()
        guard isAllowed, loading == nil else { return }
        loading = Task { [weak self] in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true), let self else { return }
            let windows = content.windows.filter { self.offers($0) }
            let displays = content.displays
            sources[.window] = windows.map { window in
                let app = window.owningApplication
                let icon = app.flatMap { NSRunningApplication(processIdentifier: $0.processID)?.icon }.map(Image.init(nsImage:))
                let title = window.title ?? ""
                return Source(id: "\(window.windowID)", name: title.isEmpty ? app?.applicationName ?? "Window" : title, icon: icon, source: window.windowID)
            }
            sources[.screen] = displays.map { display in
                let screen = NSScreen.screens.first { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == display.displayID }
                return Source(id: "\(display.displayID)", name: screen?.localizedName ?? "Screen", icon: nil, source: display.displayID)
            }
            for display in displays { await picture(SCContentFilter(display: display, excludingWindows: []), "\(display.displayID)", .screen) }
            for window in windows { await picture(SCContentFilter(desktopIndependentWindow: window), "\(window.windowID)", .window) }
        }
    }

    /// Ordinary windows: not macOS's own layers, the helper's hidden pages, or Vega's panels and sheets.
    private func offers(_ window: SCWindow) -> Bool {
        guard window.windowLayer == 0, window.frame.width >= 100, window.frame.height >= 60, let app = window.owningApplication,
              app.processID != helper else { return false }
        guard app.processID == ProcessInfo.processInfo.processIdentifier else { return true }
        return NSApp.window(withWindowNumber: Int(window.windowID)).map { !($0 is NSPanel) && $0.sheetParent == nil } ?? false
    }

    private func picture(_ filter: SCContentFilter, _ id: String, _ kind: ChromiumShare.Kind) async {
        guard !Task.isCancelled else { return }
        let size = filter.contentRect.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(1, 440 / size.width)
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int(size.width * scale))
        configuration.height = max(1, Int(size.height * scale))
        configuration.showsCursor = false
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) else { return }
        put(NSImage(cgImage: image, size: .zero), on: id, in: kind)
    }
}

private struct SharePickerView: View {
    static let size = CGSize(width: 468, height: 316)
    @Bindable var picker: SharePicker
    let confirm: () -> Void
    @FocusState private var isFocused: Bool

    private var columns: Int { picker.kind == .screen ? 2 : 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            VegaSegments("Share", selection: $picker.kind, fills: true) {
                ForEach(ChromiumShare.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .frame(height: 36)  // Else VoiceOver's picker reaches down over the pictures.
            if picker.kind != .tab, !picker.isAllowed {
                permission
            } else {
                grid
                if picker.kind == .tab {
                    Text("Only Chromium tabs. For a WebKit tab, share its window.")
                        .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                }
            }
        }
        .font(NookDesign.Font.body)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NookDesign.Spacing.md), count: columns), spacing: NookDesign.Spacing.md) {
                ForEach(picker.shown) { source in
                    ShareTile(source: source, isSelected: picker.selected == source.id) { picker.selected = source.id; isFocused = true }
                        .simultaneousGesture(TapGesture(count: 2).onEnded { picker.selected = source.id; confirm() })
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if picker.shown.isEmpty {
                Text(picker.kind == .tab ? "No other Chromium tabs" : "Looking…").foregroundStyle(.secondary)
            }
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            picker.move(press.key == .leftArrow ? -1 : press.key == .rightArrow ? 1 : press.key == .upArrow ? -columns : columns)
            return .handled
        }
    }

    private var permission: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            DialogTile(symbol: "display")
            VStack(spacing: 2) {
                Text("Allow Vega to record the screen").font(NookDesign.Font.label)
                Text("Turn it on in Privacy & Security. Tabs don\u{2019}t need it.")
                    .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
            }
            Button("Open System Settings") { picker.allow() }.buttonStyle(.vega)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ShareTile: View {
    let source: SharePicker.Source
    let isSelected: Bool
    let select: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: select) {
            VStack(spacing: 0) {
                NookDesign.Surface.lift
                    .aspectRatio(1.6, contentMode: .fit)
                    .overlay {
                        if let picture = source.picture { Image(nsImage: picture).resizable().scaledToFill() }
                        else if let icon = source.icon { icon.resizable().scaledToFit().frame(width: 32, height: 32) }
                    }
                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                HStack(spacing: 6) {
                    if let icon = source.icon {
                        icon.resizable().scaledToFit().frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                    }
                    Text(source.name).font(NookDesign.Font.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .frame(height: 28)
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(NookDesign.Spacing.xs)
            .background(NookDesign.Radius.shape(NookDesign.Tab.folderRadius)
                .fill(isSelected ? NookDesign.Surface.accent : isHovering ? NookDesign.Surface.lift : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHoverTracking { isHovering = $0 }
        .accessibilityLabel(source.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
