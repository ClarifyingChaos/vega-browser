// Licensed under GPL-3.0. See LICENSE.
//
//  CaptureOverlay.swift
//  Nook
//
//  FORK: Arc's Capture. Over the page: point at a part and click, or drag an area, then choose where the picture
//  goes from a menu beside it. Laid on the web view itself, so it lines up in splits too, and the page's picture
//  never includes it.
//

import AppKit
import SwiftUI
import WebKit
import NookDesign
import NookUI

/// One capture under way on one page.
@MainActor
final class CaptureSession {
    private static var active: [ObjectIdentifier: CaptureSession] = [:]

    let webView: WKWebView
    let host: String
    private var overlay: NSView?
    private var keys: Any?
    private var navigation: NSKeyValueObservation?

    /// Starts a capture on the page, or ends the one already on it.
    static func toggle(on webView: WKWebView, host: String, accent: Color, browser: BrowserManager) {
        if let running = active[ObjectIdentifier(webView)] { return running.end() }
        active[ObjectIdentifier(webView)] = CaptureSession(webView: webView, host: host, accent: accent, browser: browser)
    }

    private init(webView: WKWebView, host: String, accent: Color, browser: BrowserManager) {
        self.webView = webView
        self.host = host
        let view = Overlay(rootView: CaptureOverlayView(session: self, accent: accent, browser: browser).vegaText())
        view.onLeave = { [weak self] in self?.end() }
        // The window's title bar must not push the overlay down: its points are the page view's.
        view.safeAreaRegions = []
        view.frame = webView.bounds
        view.autoresizingMask = [.width, .height]
        webView.addSubview(view)
        overlay = view
        webView.window?.makeFirstResponder(view)
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Escape, in this window only.
            guard let self, event.keyCode == 53, event.window === self.webView.window else { return event }
            self.end()
            return nil
        }
        // The picture belongs to this page: another address ends the capture.
        navigation = webView.observe(\.url) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard Self.active.removeValue(forKey: ObjectIdentifier(webView)) != nil else { return }
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
        navigation = nil
        let view = overlay
        overlay = nil
        view?.removeFromSuperview()
        webView.window?.makeFirstResponder(webView)
    }

    /// The box of the page part at `point`, in the view's points. Read in a world the page's scripts cannot reach.
    func part(at point: CGPoint) async -> CGRect? {
        let zoom = webView.pageZoom * webView.magnification
        guard zoom > 0 else { return nil }
        let script = """
        let e = document.elementFromPoint(x, y);
        if (!e) return null;
        let r = e.getBoundingClientRect();
        while (e.parentElement && (r.width < 40 || r.height < 24)) { e = e.parentElement; r = e.getBoundingClientRect(); }
        return [r.x, r.y, r.width, r.height];
        """
        let result = try? await webView.callAsyncJavaScript(
            script, arguments: ["x": Double(point.x / zoom), "y": Double(point.y / zoom)], in: nil, contentWorld: .defaultClient)
        guard let box = result as? [Double], box.count == 4 else { return nil }
        let rect = CGRect(x: box[0] * zoom, y: box[1] * zoom, width: box[2] * zoom, height: box[3] * zoom)
            .intersection(webView.bounds)
        return rect.isEmpty ? nil : rect
    }

    /// The picture of an area of the view, at twice its points.
    func picture(of rect: CGRect) async -> NSImage? {
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        configuration.rect = rect
        configuration.snapshotWidth = NSNumber(value: Double(rect.width * 2))
        return try? await webView.takeSnapshot(configuration: configuration)
    }

    private final class Overlay<Content: View>: NSHostingView<Content> {
        var onLeave: (() -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // The page left the screen (another tab): the capture ends with it.
            if window == nil, superview != nil { DispatchQueue.main.async { [weak self] in self?.onLeave?() } }
        }
    }
}

private struct CaptureOverlayView: View {
    let session: CaptureSession
    let accent: Color
    let browser: BrowserManager

    /// The area framed: under the pointer, being dragged, or taken.
    @State private var frame: CGRect?
    @State private var taken: (image: NSImage, fullPage: Bool)?
    @State private var isDragging = false
    /// The pointer's latest place while the page is still being asked about an earlier one.
    @State private var waiting: CGPoint?
    @State private var isAsking = false
    @State private var query = ""

    private static let menuWidth: CGFloat = 250, edge: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                // Everything but the framed area is lightly dimmed.
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: size))
                    if let frame { path.addRoundedRect(in: frame, cornerSize: CGSize(width: NookDesign.Tab.radius, height: NookDesign.Tab.radius)) }
                }
                .fill(Color.black.opacity(0.18), style: FillStyle(eoFill: true))
                .contentShape(Rectangle())
                .gesture(drag)
                .onContinuousHover { phase in
                    if case .active(let point) = phase { follow(point) }
                }

                if let frame {
                    let outer = frame.insetBy(dx: -Self.edge, dy: -Self.edge)
                    ZStack {
                        NookDesign.Radius.shape(NookDesign.Tab.radius + Self.edge).strokeBorder(Color.black.opacity(0.85), lineWidth: Self.edge)
                        NookDesign.Radius.shape(NookDesign.Tab.radius).strokeBorder(Color.white, lineWidth: 3).padding(Self.edge)
                    }
                    .frame(width: outer.width, height: outer.height)
                    .offset(x: outer.minX, y: outer.minY)
                    .allowsHitTesting(false)
                    .animation(isDragging ? nil : NookDesign.Motion.quick, value: frame)
                }

                if let taken, let frame {
                    menu(for: taken)
                        .frame(width: Self.menuWidth)
                        .offset(menuPlace(beside: frame, in: size))
                } else if !isDragging {
                    hint
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, NookDesign.Spacing.xl)
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Picking

    private func follow(_ point: CGPoint) {
        guard taken == nil, !isDragging else { return }
        waiting = point
        guard !isAsking else { return }
        isAsking = true
        Task { @MainActor in
            while let next = waiting {
                waiting = nil
                let box = await session.part(at: next)
                if taken == nil, !isDragging { frame = box }
            }
            isAsking = false
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard taken == nil, hypot(value.translation.width, value.translation.height) > 4 else { return }
                isDragging = true
                frame = CGRect(x: min(value.startLocation.x, value.location.x), y: min(value.startLocation.y, value.location.y),
                               width: abs(value.translation.width), height: abs(value.translation.height))
            }
            .onEnded { value in
                guard taken == nil else { return }
                Task { @MainActor in
                    // A click takes the part under it; a drag, the area drawn.
                    if !isDragging { frame = await session.part(at: value.location) }
                    isDragging = false
                    guard let area = frame, area.width >= 4, area.height >= 4, let image = await session.picture(of: area) else { return }
                    query = ""
                    taken = (image, false)
                }
            }
    }

    private func takeFullPage() {
        browser.pageImage(of: session.webView, fullPage: true) { image, message in
            guard let image else { return fail(message) }
            frame = session.webView.bounds.insetBy(dx: Self.edge, dy: Self.edge)
            query = ""
            taken = (image, true)
        }
    }

    private var hint: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Text("Click a part or drag an area")
                .font(NookDesign.Font.body)
            Button("Full Page", action: takeFullPage)
            Button("Cancel") { session.end() }
        }
        .buttonStyle(CaptureChip())
        .padding(.leading, NookDesign.Spacing.lg)
        .padding(NookDesign.Spacing.md)
        .captureSurface(accent)
    }

    // MARK: - Menu

    private struct Action: Identifiable {
        let id: String
        let title: String
        let icon: String
        /// Starts a group, with a line above it.
        var divided = false
        let run: () -> Void
    }

    private func actions(for taken: (image: NSImage, fullPage: Bool)) -> [Action] {
        let image = taken.image
        var list = [
            Action(id: "library", title: "Save to Library", icon: "tray.and.arrow.down") { keep(taken) },
            Action(id: "copy", title: "Copy", icon: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([image])
                session.end()
            },
            Action(id: "save", title: "Save…", icon: "square.and.arrow.down") {
                guard let png = Self.png(image), let window = session.webView.window else { return fail(nil) }
                let host = session.host
                session.end()
                browser.savePicture(png, named: "\(host.isEmpty ? "Page" : host) capture.png", over: window)
            },
            Action(id: "message", title: "Send via iMessage…", icon: "message") {
                session.end()
                NSSharingService(named: .composeMessage)?.perform(withItems: [image])
            },
            Action(id: "edit", title: "Edit", icon: "pencil.tip.crop.circle", divided: true) {
                guard let file = keep(taken)?.destinationURL,
                      let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") else { return }
                NSWorkspace.shared.open([file], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration())
            },
            Action(id: "retake", title: "Retake", icon: "arrow.counterclockwise") {
                self.taken = nil
                frame = nil
            },
            Action(id: "new-easel", title: "New Easel", icon: "plus", divided: true) {
                let easel = EaselStore.shared.create(named: "Untitled Easel")
                add(image, to: easel.id)
            },
        ]
        list += EaselStore.shared.easels.prefix(query.isEmpty ? 4 : 50).map { easel in
            Action(id: easel.id.uuidString, title: easel.name, icon: "scribble.variable") { add(image, to: easel.id) }
        }
        return query.isEmpty ? list : list.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    private func menu(for taken: (image: NSImage, fullPage: Bool)) -> some View {
        let list = actions(for: taken)
        return VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
            TextField("Send To…", text: $query)
                .textFieldStyle(.plain)
                .font(NookDesign.Font.body)
                .padding(NookDesign.Spacing.md)
                .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
                .onSubmit { list.first?.run() }
            if list.isEmpty {
                Text("No match")
                    .font(NookDesign.Font.body)
                    .foregroundStyle(.secondary)
                    .padding(NookDesign.Spacing.md)
            }
            ForEach(list) { action in
                if action.divided, query.isEmpty { Divider().padding(.horizontal, NookDesign.Spacing.md) }
                CaptureRow(title: action.title, icon: action.icon, run: action.run)
            }
        }
        .padding(NookDesign.Spacing.md)
        .captureSurface(accent)
    }

    /// Right of the frame if there is room, else left of it, else inside the page's right edge.
    private func menuPlace(beside frame: CGRect, in size: CGSize) -> CGSize {
        let gap = NookDesign.Spacing.xl, tallest: CGFloat = 430
        let right = frame.maxX + gap, left = frame.minX - gap - Self.menuWidth
        let x = right + Self.menuWidth <= size.width - gap ? right : (left >= gap ? left : size.width - Self.menuWidth - gap)
        return CGSize(width: max(gap, x), height: max(gap, min(frame.minY, size.height - tallest)))
    }

    // MARK: - Doing

    /// Into the Library, as Capture Visible Area does: copied, listed and offered by the toast.
    @discardableResult
    private func keep(_ taken: (image: NSImage, fullPage: Bool)) -> Download? {
        guard let png = Self.png(taken.image) else { fail(nil); return nil }
        do {
            let item = try CaptureLibrary.shared.save(png: png, image: taken.image, host: session.host, fullPage: taken.fullPage)
            session.end()
            return item
        } catch {
            fail(error.localizedDescription)
            return nil
        }
    }

    private func add(_ image: NSImage, to easel: UUID) {
        guard EaselManager.shared.add(image, to: easel) else { return fail("The picture could not be added to the easel.") }
        session.end()
    }

    private func fail(_ message: String?) {
        SystemAlert.present(SystemAlert.make("Couldn't capture the page", message ?? "The page has nothing to capture.",
                                             style: .warning, buttons: ["OK"])) { _ in }
    }

    private static func png(_ image: NSImage) -> Data? {
        image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
    }
}

extension View {
    /// Vega's glass in the space's colour, darkened: over a light page the glass alone leaves white text faint.
    func captureSurface(_ accent: Color) -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Tab.panelRadius)
        // The shade goes under the words and over the glass.
        return background(Color.black.opacity(0.55), in: shape)
            .nookGlassSurface(in: shape, tint: accent.opacity(0.35))
            .nookElevation(.floating)
    }
}

private struct CaptureRow: View {
    let title: String
    let icon: String
    let run: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: run) {
            HStack(spacing: NookDesign.Spacing.lg) {
                NookSymbol(icon, size: NookDesign.Size.favicon)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(NookDesign.Font.body)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, NookDesign.Spacing.md)
            .frame(height: NookDesign.Tab.height)
            .background(isHovering ? NookDesign.Surface.hover : .clear, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct CaptureChip: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(NookDesign.Font.secondary)
            .padding(.horizontal, NookDesign.Spacing.lg)
            .padding(.vertical, NookDesign.Spacing.sm)
            .background(configuration.isPressed ? NookDesign.Surface.fillPressed : NookDesign.Surface.hover,
                        in: NookDesign.Radius.shape(NookDesign.Tab.radius))
    }
}
