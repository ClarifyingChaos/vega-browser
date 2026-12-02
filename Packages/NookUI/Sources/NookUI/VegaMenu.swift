// Licensed under GPL-3.0. See LICENSE.
//
//  VegaMenu.swift
//  NookUI
//
//  Vega's menus, written like SwiftUI's: `VegaMenu` for `Menu`, `vegaContextMenu` for `contextMenu`, with the same
//  buttons, toggles, sections and dividers inside. The menu bar stays a `Menu`: macOS draws that one.
//  Arrows move, typing a name jumps to it, Return chooses, right and left open and close a submenu, Escape and a
//  click elsewhere close. With VoiceOver or Switch Control on, macOS draws the menus: its press on a button here
//  runs the button's own action and nothing can close the menu after it.
//

import SwiftUI
import NookDesign
import NookWeb
#if os(macOS)
import AppKit
#endif

// MARK: - Public

/// A button that opens a menu; inside a menu, a row that opens a submenu.
public struct VegaMenu<Content: View, Label: View>: View {
    private let content: () -> Content
    private let label: Label
    private var indicator = false

    public init(@ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {
        self.content = content
        self.label = label()
    }

    public var body: some View {
        #if os(macOS)
        MenuBody(content: content, label: label, indicator: indicator)
        #else
        Menu(content: content) { label }
        #endif
    }
}

public extension VegaMenu where Label == Text {
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(content: content) { Text(title) }
        indicator = true
    }
}

/// The line between a menu's groups, inset as its rows are.
public struct VegaMenuDivider: View {
    public init() {}

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    public var body: some View {
        if voiceOver || switchControl { Divider() }
        else {
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
                .padding(.horizontal, 10).padding(.vertical, NookDesign.Spacing.xxs)
        }
    }
}

/// A named group of a menu's rows.
public struct VegaMenuSection<Content: View>: View {
    private let title: String
    private let content: Content

    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    public var body: some View {
        if voiceOver || switchControl { Section(title) { content } }
        else {
            Text(title)
                .font(NookDesign.Font.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

@MainActor extension EnvironmentValues {
    /// The window's space colour, or that of the space in front where there is no window, as in Settings.
    private var vegaPanelAccent: Color {
        self[BrowserWindowState.self]?.spaceID.flatMap { self[TabsController.self]?.space($0) }?.chromeColour
            ?? VegaTheme.shared.accent
    }
    public var vegaPanelColour: Color { .spacePanel(vegaPanelAccent, dark: colorScheme == .dark) }
    public var vegaPanelSelection: Color { vegaPanelAccent.tone(.selection, colorScheme == .dark ? 38 : 84) }
}

public extension View {
    /// Shows the keys of a `ShortcutAction` beside a menu row, as the person has them set. Nil shows none.
    func vegaShortcut(_ action: String?) -> some View { environment(\.vegaShortcutAction, action) }

    /// `content` as a menu on a right-click or Control-click, and as VoiceOver's "Show Menu".
    @ViewBuilder
    func vegaContextMenu<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        #if os(macOS)
        modifier(ContextMenuModifier(menu: content))
        #else
        contextMenu(menuItems: content)
        #endif
    }

    /// No menu here unless something inside has its own: keeps the menu of what is behind from showing.
    @ViewBuilder
    func vegaNoContextMenu() -> some View {
        #if os(macOS)
        overlay(ContextRegion(anchor: MenuAnchor(), open: nil).accessibilityHidden(true))
        #else
        self
        #endif
    }
}

#if os(macOS)

/// `ShareLink` for a menu row: the system's share sheet opens at the pointer once the menu has gone.
public struct VegaShareButton: View {
    private let url: URL

    public init(_ url: URL) { self.url = url }

    public var body: some View {
        Button("Share…", systemImage: "square.and.arrow.up") { Self.share(url) }
    }

    /// The system's share list, at the pointer.
    public static func share(_ url: URL) {
        guard let window = NSApp.keyWindow, let view = window.contentView else { return }
        let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        NSSharingServicePicker(items: [url]).show(relativeTo: NSRect(origin: point, size: NSSize(width: 1, height: 1)),
                                                  of: view, preferredEdge: .minY)
    }
}

/// An AppKit menu, such as the web page's, drawn as Vega's. `takeOver` while AppKit is about to show it: the items
/// move to a menu of our own, which leaves AppKit nothing to show, and `show` draws that one once it is finished.
@MainActor
public enum VegaAppKitMenu {
    /// False with VoiceOver or Switch Control on, which get macOS's own menus.
    /// Whether a Vega menu is on screen.
    public static var isOpen: Bool { MenuLevel.isOpen }
    public static func close() { MenuLevel.closeOpen() }

    public static var isUsed: Bool {
        !NSWorkspace.shared.isVoiceOverEnabled && !NSWorkspace.shared.isSwitchControlEnabled
    }

    public static func takeOver(_ menu: NSMenu) -> NSMenu {
        let own = NSMenu()
        own.autoenablesItems = menu.autoenablesItems
        for item in menu.items {
            menu.removeItem(item)
            own.addItem(item)
        }
        return own
    }

    public static func show(_ menu: NSMenu, over view: NSView, at point: CGPoint) {
        show(menu, over: view, at: .pointer(point))
    }

    public static func show(_ menu: NSMenu, over view: NSView, at place: MenuPlacement) {
        guard let window = view.window else { return }
        menu.update()
        var environment = EnvironmentValues()
        environment.colorScheme = .dark
        MenuLevel.show(AnyView(AppKitRows(menu: menu)), environment: environment, in: window, at: place)
    }
}

private struct AppKitRows: View {
    let menu: NSMenu

    var body: some View {
        // A menu's separators can double up or end it once hidden items are left out; drop those.
        let shown = menu.items.filter { !$0.isHidden }
        ForEach(Array(shown.enumerated()), id: \.offset) { index, item in
            if item.isSeparatorItem {
                if index > 0, index < shown.count - 1, !shown[index - 1].isSeparatorItem { VegaMenuDivider() }
            } else if let submenu = item.submenu {
                VegaMenu {
                    AppKitRows(menu: Self.filled(submenu))
                } label: { Text(item.title) }
                .disabled(!item.isEnabled)
            } else if !item.title.isEmpty {
                row(item).disabled(!item.isEnabled || item.action == nil)
            }
        }
    }

    @ViewBuilder
    private func row(_ item: NSMenuItem) -> some View {
        if item.state == .on {
            Toggle(item.title, isOn: Binding(get: { true }, set: { _ in Self.perform(item) }))
        } else if let key = item.keyEquivalent.first {
            // The item's keys, shown at the row's end as any menu row shows them.
            Button(item.title) { Self.perform(item) }
                .keyboardShortcut(KeyEquivalent(key), modifiers: Self.modifiers(item.keyEquivalentModifierMask))
        } else {
            Button(item.title) { Self.perform(item) }
        }
    }

    private static func modifiers(_ mask: NSEvent.ModifierFlags) -> SwiftUI.EventModifiers {
        let pairs: [(NSEvent.ModifierFlags, SwiftUI.EventModifiers)] = [(.command, .command), (.shift, .shift),
                                                                        (.option, .option), (.control, .control)]
        return pairs.reduce(into: []) { if mask.contains($1.0) { $0.insert($1.1) } }
    }

    private static func filled(_ menu: NSMenu) -> NSMenu {
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        return menu
    }

    private static func perform(_ item: NSMenuItem) {
        guard let action = item.action else { return }
        NSApp.sendAction(action, to: item.target, from: item)
    }
}

// MARK: - Triggers

private struct MenuBody<Content: View, Label: View>: View {
    let content: () -> Content
    let label: Label
    let indicator: Bool
    @Environment(\.vegaMenuLevel) private var level
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var anchor = MenuAnchor()

    var body: some View {
        if voiceOver || switchControl {
            Menu(content: content) { label }
        } else if let level {
            MenuRow(level: level, submenu: { row in
                level.openSubmenu(of: row, AnyView(content()), environment: anchor.environment)
            }) { label }
            .background(AnchorView(anchor: anchor))
        } else {
            Button {
                guard let view = anchor.view, let window = view.window else { return }
                let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
                MenuLevel.show(AnyView(content()), environment: anchor.environment, in: window, at: .below(frame))
            } label: {
                if indicator {
                    HStack(spacing: NookDesign.Spacing.md) {
                        label
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    }
                } else { label }
            }
            .background(AnchorView(anchor: anchor))
        }
    }
}

/// The AppKit view behind a trigger, and the environment its menu inherits.
private final class MenuAnchor {
    weak var view: NSView?
    var environment = EnvironmentValues()
}

private struct AnchorView: NSViewRepresentable {
    let anchor: MenuAnchor

    func makeNSView(context: Context) -> NSView { PassThroughView() }
    func updateNSView(_ view: NSView, context: Context) {
        anchor.view = view
        anchor.environment = context.environment
    }
}

private final class PassThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct ContextMenuModifier<Menu: View>: ViewModifier {
    let menu: () -> Menu
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var anchor = MenuAnchor()

    func body(content: Content) -> some View {
        if voiceOver || switchControl {
            content.contextMenu(menuItems: menu)
        } else {
            content.overlay(ContextRegion(anchor: anchor, open: { AnyView(menu()) }).accessibilityHidden(true))
        }
    }
}

private struct ContextRegion: NSViewRepresentable {
    let anchor: MenuAnchor
    /// Nil opens nothing.
    let open: (() -> AnyView)?

    func makeNSView(context: Context) -> Region { Region() }
    func updateNSView(_ view: Region, context: Context) {
        anchor.view = view
        anchor.environment = context.environment
        view.show = { [anchor] window, point in
            guard let open else { return }
            MenuLevel.show(open(), environment: anchor.environment, in: window, at: .pointer(point))
        }
    }

    /// Takes only the clicks that ask for a menu; every other event goes to what is under it. Where one region lies
    /// inside another, the smaller one answers.
    final class Region: NSView {
        var show: (NSWindow, CGPoint) -> Void = { _, _ in }
        private static let all = NSHashTable<Region>.weakObjects()

        override init(frame: NSRect) {
            super.init(frame: frame)
            Self.all.add(self)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, Self.asksForMenu(event), super.hitTest(point) != nil else { return nil }
            let inWindow = superview?.convert(point, to: nil) ?? point
            let area = bounds.width * bounds.height
            let inner = Self.all.allObjects.contains { other in
                guard other !== self, other.window === window, !other.isHiddenOrHasHiddenAncestor,
                      other.bounds.width * other.bounds.height < area else { return false }
                // Both: SwiftUI's views do not clip, so what is visible of one can reach far past its bounds.
                let here = other.convert(inWindow, from: nil)
                return other.bounds.contains(here) && other.visibleRect.contains(here)
            }
            return inner ? nil : self
        }

        private static func asksForMenu(_ event: NSEvent) -> Bool {
            event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        }

        override func rightMouseDown(with event: NSEvent) { open(event) }
        override func mouseDown(with event: NSEvent) { open(event) }

        private func open(_ event: NSEvent) {
            guard let window else { return }
            show(window, window.convertPoint(toScreen: event.locationInWindow))
        }
    }
}

// MARK: - One open menu

/// An open menu and, through `child`, the submenu open from it.
@MainActor
final class MenuLevel {
    /// Each row's own highlight, so moving it redraws the two rows it concerns and no others.
    @MainActor @Observable
    final class Mark { var on = false }

    struct Row {
        var top: CGFloat
        var mark: Mark
        var choose: (() -> Void)?
        var submenu: ((UUID) -> Void)?
        var frame: () -> CGRect
    }

    var marked: UUID? {
        didSet {
            guard marked != oldValue else { return }
            oldValue.flatMap { rows[$0] }?.mark.on = false
            marked.flatMap { rows[$0] }?.mark.on = true
        }
    }
    /// The row whose submenu is open.
    private(set) var opened: UUID?
    var rows: [UUID: Row] = [:]
    private(set) var child: MenuLevel?
    private weak var parent: MenuLevel?
    fileprivate let panel = MenuPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                                          backing: .buffered, defer: false)
    private weak var owner: NSWindow?
    /// The Vega window the menus belong to.
    private var frame = CGRect.zero
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    /// What has been typed to jump to a row, and when.
    private var typed = (text: "", at: Date.distantPast)
    private var names: [UUID: String]?
    /// A row waiting to take over from the one whose submenu is open.
    private var waiting: (row: UUID, work: DispatchWorkItem)?

    /// Where the pointer was when it came to the row before.
    private var lastPoint = CGPoint.zero

    private static weak var root: MenuLevel?
    private static var held: MenuLevel?
    static var isOpen: Bool { held != nil }
    static func closeOpen() { root?.close() }

    static func show(_ content: AnyView, environment: EnvironmentValues, in window: NSWindow, at place: MenuPlacement) {
        root?.close()
        let level = MenuLevel()
        root = level
        held = level
        // Typing goes to the key window, which the monitor reads; a menu asked of a window behind brings it forward.
        if !window.isKeyWindow, window.canBecomeKey { window.makeKey() }
        level.present(content, environment: environment, over: window, at: place)
        level.watch(window)
    }

    private func present(_ content: AnyView, environment: EnvironmentValues, over window: NSWindow, at place: MenuPlacement) {
        owner = window
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        // Everything set for the menu goes inside the inherited environment: nearer the rows wins.
        let list = VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) { content }
            .padding(NookDesign.Spacing.md)
            .frame(minWidth: 220, alignment: .leading)
            .fixedSize()
            .buttonStyle(MenuButtonStyle())
            .toggleStyle(MenuToggleStyle())
            .labelStyle(.titleOnly)
            .font(NookDesign.Font.body)
            .controlSize(.regular)
            .foregroundStyle(.primary)
            .tint(environment.vegaPanelSelection)
            .environment(\.vegaMenuLevel, self)
            .environment(\.nookSidebarPalette, nil)
            .environment(\.self, environment)
        var size = NSHostingView(rootView: list).fittingSize
        let tallest = screen.height - 16
        let scrolls = size.height > tallest
        size.height = min(size.height, tallest)
        let shape = NookDesign.Radius.shape(NookDesign.Tab.panelRadius)
        let framed = Group {
            if scrolls { ScrollView { list } } else { list }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(shape.fill(environment.vegaPanelColour))
        .overlay(shape.stroke(Color.primary.opacity(0.14), lineWidth: 0.75))
        .environment(\.colorScheme, environment.colorScheme)
        .clipShape(shape)
        .ignoresSafeArea()

        // A submenu is held to the same window as the menu it comes from.
        frame = parent?.frame ?? window.frame
        let origin = place.origin(of: size, in: frame, on: screen)

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        // Its own fade, below: macOS's is slow to start and does not run on the way out.
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named: environment.colorScheme == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: framed)
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        window.addChildWindow(panel, ordered: .above)
        // Never the key window: keys reach the menu through its monitor, and taking them would close a pop-up that
        // lives only while it has them, such as an extension's.
        panel.alphaValue = 0
        panel.orderFront(nil)
        fade(to: 1, over: 0.12)
    }

    private func fade(to alpha: CGFloat, over seconds: TimeInterval, then done: (@MainActor @Sendable () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : seconds
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated { done?() } }
    }

    /// The pointer came to a row, which is marked at once. Its submenu waits for the pointer to rest, and one open from
    /// another row stays a moment longer while the pointer heads for it.
    func point(at row: UUID, submenu: ((UUID) -> Void)?) {
        // In this menu, the one above keeps the row it opened this from.
        if let parent {
            parent.stopWaiting()
            parent.marked = parent.opened
        }
        stopWaiting()
        marked = row
        defer { lastPoint = NSEvent.mouseLocation }
        guard opened != row, opened != nil || submenu != nil else { return }
        let work = DispatchWorkItem { [weak self] in
            if let submenu { submenu(row) } else { self?.closeChild() }
        }
        waiting = (row, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + (opened == nil ? 0.08 : headsForChild ? 0.2 : 0.02), execute: work)
    }

    func pointerLeft(_ row: UUID) {
        if waiting?.row == row { stopWaiting() }
        // A row the pointer has gone on to is waiting, and closes what is open itself.
        if waiting == nil { closeIfAway() }
        if let parent, parent.waiting == nil { parent.closeIfAway() }
    }

    /// Closes the open submenu unless the pointer is soon on it, or back on its row.
    private func closeIfAway() {
        guard let opened else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.opened == opened else { return }
            waiting = nil
            let pointer = NSEvent.mouseLocation
            guard rows[opened]?.frame().contains(pointer) != true, child?.covers(pointer) != true else { return }
            closeChild()
            if marked == opened { marked = nil }
        }
        waiting = (opened, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    private func covers(_ point: CGPoint) -> Bool {
        panel.frame.insetBy(dx: -NookDesign.Spacing.sm, dy: 0).contains(point) || child?.covers(point) == true
    }

    /// The pointer moves across towards the open submenu, not only up or down the rows.
    private var headsForChild: Bool {
        guard let child else { return false }
        let now = NSEvent.mouseLocation, across = (now.x - lastPoint.x) * (child.panel.frame.midX > now.x ? 1 : -1)
        return across > 2 && across > abs(now.y - lastPoint.y) * 0.3
    }

    private func stopWaiting() {
        waiting?.work.cancel()
        waiting = nil
    }

    func openSubmenu(of row: UUID, _ content: AnyView, environment: EnvironmentValues) {
        stopWaiting()
        guard opened != row, let frame = rows[row]?.frame() else { return }
        closeChild()
        let level = MenuLevel()
        level.parent = self
        child = level
        opened = row
        level.present(content, environment: environment, over: panel, at: .beside(frame))
    }

    func closeChild() {
        child?.dismiss()
        child = nil
        opened = nil
    }

    private func dismiss() {
        stopWaiting()
        closeChild()
        owner?.removeChildWindow(panel)
        // It fades where it is, and takes no more of the pointer.
        panel.ignoresMouseEvents = true
        let panel = panel
        fade(to: 0, over: 0.1) { panel.orderOut(nil) }
    }

    /// Closes every open menu and hands the keys back.
    func close() {
        if let parent { return parent.close() }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        dismiss()
        if Self.held === self { Self.held = nil }
    }

    /// Closes the menus, then runs the choice, so what it opens finds its window key again.
    func choose(_ action: @escaping () -> Void) {
        close()
        DispatchQueue.main.async(execute: action)
    }

    private var deepest: MenuLevel { child?.deepest ?? self }

    private func holds(_ window: NSWindow?) -> Bool { window === panel || child?.holds(window) == true }

    private func watch(_ window: NSWindow) {
        let center = NotificationCenter.default
        // A dialog or another window taking over closes it too: an assistive app's press opens those without `choose`.
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.willCloseNotification,
                     NSWindow.willBeginSheetNotification, NSWindow.didResignKeyNotification] {
            observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            })
        }
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        })
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: clicks.union([.keyDown, .scrollWheel]), handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return event }
                if event.type == .keyDown { return self.deepest.key(event) ? nil : event }
                if self.holds(event.window) { return event }
                // As with a macOS menu, nothing behind it scrolls and scrolling leaves it open: a trackpad sends
                // scroll events from fingers only resting or lifting, which closed the menu their click had opened.
                // Those, with no distance, still reach the view that is tracking the fingers.
                if event.type == .scrollWheel { return event.scrollingDeltaX == 0 && event.scrollingDeltaY == 0 ? event : nil }
                self.close()
                // As with a macOS menu, the click that closes one does nothing else.
                if event.type == .leftMouseDown { NSEvent.swallowRelease() }
                return nil
            }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { monitors.append(monitor) }
    }

    private func key(_ event: NSEvent) -> Bool {
        let ordered = rows.filter { $0.value.choose != nil || $0.value.submenu != nil }
            .sorted { $0.value.top < $1.value.top }.map(\.key)
        let at = marked.flatMap(ordered.firstIndex)
        func move(to index: Int) {
            guard !ordered.isEmpty else { return }
            stopWaiting()
            closeChild()
            marked = ordered[(index + ordered.count) % ordered.count]
        }
        switch event.keyCode {
        case 125: move(to: (at ?? -1) + 1) // down
        case 126: move(to: (at ?? 0) - 1) // up
        case 36, 76, 49, 124: // Return, Enter, Space, right
            guard let marked, let row = rows[marked] else { return true }
            if let submenu = row.submenu {
                submenu(marked)
                // The submenu's rows report themselves after it is drawn.
                DispatchQueue.main.async { [weak child] in
                    child?.marked = child?.rows.min { $0.value.top < $1.value.top }?.key
                }
            } else if event.keyCode != 124, let choose = row.choose {
                choose()
            }
        case 123: parent?.closeChild() // left
        case 53: if let parent { parent.closeChild() } else { close() } // Escape
        default:
            if event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               let text = event.characters, text.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " }) {
                type(text)
            }
        }
        return true
    }

    private func type(_ text: String) {
        typed = (Date.now.timeIntervalSince(typed.at) < 1 ? typed.text + text : text, .now)
        withNames { [weak self] names in
            guard let self, let match = rows.sorted(by: { $0.value.top < $1.value.top }).map(\.key).first(where: {
                names[$0]?.range(of: self.typed.text, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
            }) else { return }
            stopWaiting()
            closeChild()
            marked = match
        }
    }

    /// Each row's name. A row's label is any view, so the names are read back from what SwiftUI tells accessibility,
    /// which it only does while an assistive app, or this flag, asks.
    private func withNames(_ use: @escaping ([UUID: String]) -> Void) {
        if let names { return use(names) }
        let flag = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
        let was = NSApp.accessibilityAttributeValue(flag) as? Bool ?? false
        NSApp.accessibilitySetValue(true, forAttribute: flag)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            defer { NSApp.accessibilitySetValue(was, forAttribute: flag) }
            guard let self, let view = panel.contentView else { return }
            var found: [UUID: String] = [:]
            let frames = rows.mapValues { $0.frame() }
            func walk(_ element: Any) {
                guard let element = element as? NSObject else { return }
                if let label = element.value(forKey: "accessibilityLabel") as? String, !label.isEmpty,
                   let frame = (element.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue,
                   let row = frames.first(where: { $0.value.contains(CGPoint(x: frame.midX, y: frame.midY)) })?.key {
                    found[row] = found[row] ?? label
                }
                (element.value(forKey: "accessibilityChildren") as? [Any])?.forEach(walk)
            }
            walk(view)
            if !found.isEmpty { names = found }
            use(found)
        }
    }
}

fileprivate final class MenuPanel: NSPanel {}

private extension EnvironmentValues {
    @Entry var vegaMenuLevel: MenuLevel? = nil
    @Entry var vegaShortcutAction: String? = nil
}

// MARK: - Rows

private struct MenuRow<Label: View>: View {
    let level: MenuLevel
    var checked: Bool?
    var destructive = false
    var choose: (() -> Void)?
    var submenu: ((UUID) -> Void)?
    @ViewBuilder let label: Label
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.keyboardShortcut) private var shortcut
    @Environment(\.vegaShortcutAction) private var action
    @Environment(\.tabActions) private var actions
    @State private var id = UUID()
    @State private var anchor = MenuAnchor()
    @State private var mark = MenuLevel.Mark()

    var body: some View {
        let on = isEnabled && mark.on
        Button(action: act) { drawn(on).animation(NookDesign.Motion.hover(on), value: on) }
            .buttonStyle(.plain)
            .background(AnchorView(anchor: anchor))
            .onHover { inside in
                guard inside else { return level.pointerLeft(id) }
                guard isEnabled else { return }
                level.point(at: id, submenu: submenu)
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { register(top: $0) }
            .onChange(of: isEnabled) { register(top: level.rows[id]?.top ?? 0) }
            .onDisappear { level.rows[id] = nil }
            .accessibilityAddTraits(checked == true ? .isSelected : [])
    }

    private func drawn(_ on: Bool) -> some View {
        HStack(spacing: 10) {
            label.lineLimit(1)
            Spacer(minLength: submenu == nil && checked == nil && hint == nil ? 0 : NookDesign.Spacing.xxl)
            if let checked { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).opacity(checked ? 1 : 0) }
            // Last, so the keys sit at the far right whatever else the row has.
            if let hint { Text(hint).font(NookDesign.Font.caption).foregroundStyle(.primary.opacity(on ? 0.85 : 0.6)) }
            if submenu != nil { Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).opacity(0.7) }
        }
        .foregroundStyle(destructive && !on ? AnyShapeStyle(NookDesign.Surface.danger) : AnyShapeStyle(.primary))
        .opacity(isEnabled ? 1 : 0.4)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: NookDesign.Size.menuRow, alignment: .leading)
        .background {
            if on { NookDesign.Radius.shape(NookDesign.Tab.radius).fill(destructive ? AnyShapeStyle(NookDesign.Surface.dangerTint) : AnyShapeStyle(.tint)) }
        }
        .contentShape(Rectangle())
    }

    /// The keys that do the same, as a macOS menu shows them.
    private var hint: String? {
        if let action, let keys = actions?.shortcutText(action) { return keys }
        guard let shortcut else { return nil }
        let modifiers: [(SwiftUI.EventModifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let names: [Character: String] = [KeyEquivalent.delete.character: "⌫", KeyEquivalent.return.character: "↩",
                                          KeyEquivalent.escape.character: "⎋", KeyEquivalent.tab.character: "⇥"]
        let key = shortcut.key.character
        return modifiers.filter { shortcut.modifiers.contains($0.0) }.map(\.1).joined() + (names[key] ?? String(key).uppercased())
    }

    private func act() {
        guard isEnabled else { return }
        if let submenu { submenu(id) } else { choose?() }
    }

    private func register(top: CGFloat) {
        let anchor = anchor
        mark.on = level.marked == id
        level.rows[id] = MenuLevel.Row(top: top, mark: mark, choose: isEnabled ? choose : nil, submenu: isEnabled ? submenu : nil) {
            guard let view = anchor.view, let window = view.window else { return .zero }
            return window.convertToScreen(view.convert(view.bounds, to: nil))
        }
    }
}

private struct MenuButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration) }

    private struct Drawn: View {
        let configuration: PrimitiveButtonStyleConfiguration
        @Environment(\.vegaMenuLevel) private var level

        var body: some View {
            if let level {
                MenuRow(level: level, destructive: configuration.role == .destructive,
                        choose: { level.choose { configuration.trigger() } }) { configuration.label }
            }
        }
    }
}

private struct MenuToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration) }

    private struct Drawn: View {
        let configuration: ToggleStyleConfiguration
        @Environment(\.vegaMenuLevel) private var level

        var body: some View {
            if let level {
                MenuRow(level: level, checked: configuration.isOn,
                        choose: { level.choose { configuration.isOn.toggle() } }) { configuration.label }
            }
        }
    }
}
#endif
