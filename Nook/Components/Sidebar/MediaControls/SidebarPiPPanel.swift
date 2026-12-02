// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarPiPPanel.swift
//  Nook
//
//  Picture-in-picture: when a playing video's tab is left, its live web view opens in a floating
//  panel (or in the sidebar above the media controls, if that is where it was last put) and can
//  be dragged between the two. The page is not cloned: one live view changes superview.
//

import AppKit
import SwiftUI
import WebKit
import os
import NookDesign
import NookUI
import NookWeb

// MARK: - Controller

/// One per window. Owns which page is showing in the sidebar and the page-side isolation that
/// makes the video fill it.
@MainActor
@Observable
final class SidebarPiPController: PictureInPictureHolder {
    private static let logger = Logger(subsystem: "com.gstudios.nook", category: "SidebarPiP")
    /// Every PiP script runs here, out of the page's reach.
    static let world = WKContentWorld.world(name: "NookPiP")

    private(set) var isFloating = false
    /// While the float panel is being dragged the sidebar shows its drop zone.
    private(set) var isDragging = false
    private(set) var isOverDock = false
    @ObservationIgnored private var floatWindow: NSPanel?
    @ObservationIgnored weak var dockZoneView: NSView?
    /// Whether the panel shrinks into that zone: the full sidebar's box is the video's size, the icon sidebar is not.
    @ObservationIgnored var snapsIntoDock = true
    /// The float panel's width and place, kept across launches. Height follows the video.
    private static var lastFloatWidth: CGFloat {
        get { UserDefaults.standard.object(forKey: "sidebarPiP.floatWidth") as? CGFloat ?? 420 }
        set { UserDefaults.standard.set(newValue, forKey: "sidebarPiP.floatWidth") }
    }
    private static var lastFloatOrigin: CGPoint? {
        get { UserDefaults.standard.string(forKey: "sidebarPiP.floatOrigin").map(NSPointFromString) }
        set { UserDefaults.standard.set(newValue.map(NSStringFromPoint), forKey: "sidebarPiP.floatOrigin") }
    }
    /// FORK: where a video goes when picture-in-picture starts: afloat (the default) or in the
    /// sidebar. Docking it sets the sidebar, pulling it out sets afloat again.
    private static var prefersFloat: Bool {
        get { UserDefaults.standard.object(forKey: "sidebarPiP.prefersFloat") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "sidebarPiP.prefersFloat") }
    }
    /// Bumped on every enter and exit, so a late script reply for an earlier video is dropped.
    @ObservationIgnored private var generation = 0
    /// Only the newest `next()` wait may act.
    @ObservationIgnored private var followToken = 0

    @ObservationIgnored private weak var windowState: BrowserWindowState?

    private(set) var itemID: UUID?
    private(set) var webView: WKWebView?
    private(set) var session: PageSession?
    /// False until the isolated video has been presented, so no frame from before is ever shown.
    private(set) var isReady = false

    /// Where the video is painted, in view points relative to the web view. The host crops and
    /// scales to exactly this rect.
    private(set) var videoRect: CGRect = .zero

    /// The frame holding the video, where an embedded player does; nil for one in the page itself.
    @ObservationIgnored private var frame: WKFrameInfo?
    /// For a framed video: its rect within the frame, and the frame's within the page.
    @ObservationIgnored private var inner = CGRect.zero
    @ObservationIgnored private var outer = CGRect.zero

    /// The page the sidebar media surface is about, kept after minimising so the bar describes
    /// the same video the panel was showing. The bar cannot re-derive this on its own: it finds
    /// a tab by "is playing", which skips a paused video and leaves the previous one on screen.
    private(set) var barSession: PageSession?

    /// The call on the page, if it is one.
    let call = CallControls()

    var isShowing: Bool { itemID != nil }
    var isDocked: Bool { isShowing && !isFloating }
    var pictureInPictureItemID: UUID? { itemID }
    var aspect: CGFloat { videoRect.height > 1 ? max(videoRect.width / videoRect.height, 0.1) : 16 / 9 }

    init(windowState: BrowserWindowState) {
        self.windowState = windowState
        followCall()
    }

    /// A call's window is taller by its row of buttons.
    private func followCall() {
        withObservationTracking { _ = call.isCall } onChange: { [weak self] in
            DispatchQueue.main.async {
                self?.shapeFloat()
                self?.closeIfCallEnded()
                self?.followCall()
            }
        }
    }

    /// A call that ends leaves its picture empty. A moment's wait: changing microphone drops the old one first.
    private func closeIfCallEnded() {
        guard isShowing, !call.isCall else { return }
        let generation = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.generation == generation, !self.call.isCall else { return }
            self.run("return !!v && v.isConnected && !v.paused && !v.ended && v.readyState >= 2;") { [weak self] result in
                guard let self, self.generation == generation, (try? result.get()) as? Bool != true else { return }
                self.exit()
            }
        }
    }

    /// The floating window's height at a width, and its width at a height.
    func floatHeight(_ width: CGFloat) -> CGFloat {
        call.isCall ? (width - 2 * FloatRootView.inset) / aspect + FloatRootView.inset + NookDesign.Size.bar : width / aspect
    }
    func floatWidth(_ height: CGFloat) -> CGFloat {
        call.isCall ? (height - FloatRootView.inset - NookDesign.Size.bar) * aspect + 2 * FloatRootView.inset : height * aspect
    }

    private func shapeFloat() {
        guard let floatWindow, let root = floatWindow.contentView as? FloatRootView else { return }
        root.isCall = call.isCall
        floatWindow.keepShape(of: call.isCall ? nil : aspect)
        guard !isOverDock else { return }
        var frame = floatWindow.frame
        let height = floatHeight(frame.width)
        // The top stays where it is.
        frame.origin.y = max(frame.maxY - height, floatWindow.screen?.visibleFrame.minY ?? frame.maxY - height)
        frame.size.height = height
        floatWindow.setFrame(frame, display: true)
    }

    /// Feeds play whatever scrolls past. Facebook serves long videos under /reel/ too, so its
    /// reels are told apart by the page script's portrait check.
    static func allowsAutomatic(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return true }
        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if on("instagram.com") || on("tiktok.com") { return false }
        return !(on("youtube.com") && url.path.lowercased().hasPrefix("/shorts"))
    }

    // MARK: - Enter

    /// Moves the live view into the sidebar and isolates its video; `automatic` refuses paused,
    /// muted, looping or portrait video. `onFailure` lets the caller fall back to system PiP.
    func enter(session: PageSession, webView: WKWebView, automatic: Bool, onFailure: @escaping () -> Void) {
        // Only Nook's own view class stops the pointer and restores the page on the way back.
        guard webView is FocusableWKWebView else { return onFailure() }
        exit()
        generation += 1
        // Published before the compositor's pass, so the view moves between containers in one
        // update and the page never goes hidden. The slot stays clear until the video is ready.
        withAnimation(NookDesign.Motion.spring) {
            self.session = session
            barSession = session
            self.webView = webView
            itemID = session.itemID
        }
        call.watch(webView)
        frame = session.hasPlayingVideo || session.videoFrame?.info.webView !== webView ? nil : session.videoFrame?.info
        if webView.window?.firstResponder === webView { webView.window?.makeFirstResponder(nil) }
        isolate(webView, automatic: automatic, onFailure: onFailure)
        followNavigation(of: session, generation: generation)
    }

    private func isolate(_ webView: WKWebView, automatic: Bool, onFailure: @escaping () -> Void) {
        let generation = generation
        // Before the script, so a reply dropped by a quick return still leaves a restore behind.
        (webView as? FocusableWKWebView)?.isPictureInPictureIsolated = true
        (webView as? FocusableWKWebView)?.isolatedFrame = frame
        isolateElement(in: webView, frame: frame, size: nil, automatic: automatic, onFailure: onFailure) { [weak self] rect, info in
            guard let self else { return }
            guard let frame = self.frame else { return self.present(rect, in: webView, generation: generation) }
            self.inner = rect
            // Then the frame itself, in the page, told apart by its size.
            let size = [info["vw"] as? Double ?? 0, info["vh"] as? Double ?? 0]
            self.isolateElement(in: webView, frame: nil, size: size, automatic: false, onFailure: onFailure) { [weak self] rect, _ in
                guard let self, self.frame === frame else { return }
                self.outer = rect
                self.present(self.framed, in: webView, generation: generation)
            }
        }
    }

    /// Reduces `frame` (the page where nil) to its video, or to the frame of that `size` that holds it.
    private func isolateElement(in webView: WKWebView, frame: WKFrameInfo?, size: [Double]?, automatic: Bool,
                                onFailure: @escaping () -> Void, then: @escaping (CGRect, [String: Any]) -> Void) {
        let generation = generation
        webView.callAsyncJavaScript(
            Self.pageScript + "return __nookPiP.isolate(zoom, automatic, size, canvas);",
            // A call's pictures are muted, with the sound elsewhere, and Zoom draws on a canvas.
            arguments: ["zoom": Double(webView.pageZoom), "automatic": automatic && !CallControls.isCapturing(webView), "size": size as Any? ?? NSNull(),
                        "canvas": CallControls.isMeetingSite(webView.url)],
            in: frame, in: Self.world
        ) { [weak self] result in
            guard let self, self.generation == generation, self.webView === webView else { return }
            let info = (try? result.get()) as? [String: Any]
            guard let info, let rect = Self.rect(from: info) else {
                Self.logger.notice("no video to isolate: \(String(describing: info), privacy: .public)")
                self.exit()
                if info?["skip"] as? Bool != true { onFailure() }
                return
            }
            then(rect, info)
        }
    }

    /// A framed video's rect in the page: where it sits in the frame, from where the frame sits.
    private var framed: CGRect { inner.offsetBy(dx: outer.minX, dy: outer.minY) }

    private func present(_ rect: CGRect, in webView: WKWebView, generation: Int) {
        setCrop(rect)
        followToken += 1
        guard !isReady else { return followAll(webView) }
        Self.afterNextPresentation(of: webView) { [weak self] in
            guard let self, self.generation == generation else { return }
            withAnimation(NookDesign.Motion.spring) { self.isReady = true }
            self.followAll(webView)
            // Starts afloat unless the person last put the video in the sidebar, and always with no sidebar to be in.
            if self.windowState?.isSidebarVisible != true { self.popOut(remember: false) }
            else if Self.prefersFloat, !self.isFloating { self.popOut() }
        }
    }

    private func followAll(_ webView: WKWebView) {
        followToken += 1
        follow(webView, in: nil)
        if let frame { follow(webView, in: frame) }
    }

    /// Keeps the crop on the video as the page changes: the next video, an ad, a resize.
    private func follow(_ webView: WKWebView, in target: WKFrameInfo?) {
        let token = followToken, generation = generation
        webView.callAsyncJavaScript("return await __nookPiP.next();", arguments: [:], in: target, in: Self.world) {
            [weak self] result in
            guard let self, self.generation == generation, self.followToken == token, self.webView === webView
            else { return }
            let info = (try? result.get()) as? [String: Any]
            if let rect = Self.rect(from: info) {
                if self.frame == nil { self.setCrop(rect) }
                else {
                    if target == nil { self.outer = rect } else { self.inner = rect }
                    self.setCrop(self.framed)
                }
                self.follow(webView, in: target)
            } else if info?["ended"] as? Bool != true {
                // The document changed or the video left it: pick again, or end.
                self.refresh()
            }
        }
    }

    /// A navigation, even a single-page one to the next video, can replace the player.
    private func followNavigation(of session: PageSession, generation: Int) {
        withObservationTracking { _ = session.url } onChange: { [weak self, weak session] in
            DispatchQueue.main.async {
                guard let self, let session, self.generation == generation else { return }
                self.refresh()
                self.followNavigation(of: session, generation: generation)
            }
        }
    }

    private func refresh() {
        guard let webView else { return }
        isolate(webView, automatic: false) {}
    }

    private func setCrop(_ rect: CGRect) {
        guard rect != videoRect else { return }
        videoRect = rect
        guard let root = floatWindow?.contentView as? FloatRootView else { return }
        root.container.crop = rect
        shapeFloat()
    }

    private static func rect(from info: [String: Any]?) -> CGRect? {
        guard let info, info["ok"] as? Bool == true,
            let x = info["x"] as? Double, let y = info["y"] as? Double,
            let width = info["w"] as? Double, let height = info["h"] as? Double,
            width > 1, height > 1
        else { return nil }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Runs `body` once WebKit has put the page's latest frame on screen, or after a short wait
    /// for a page that is not presenting (an occluded window).
    private static func afterNextPresentation(of webView: WKWebView, _ body: @escaping () -> Void) {
        var done = false
        let once = { if !done { done = true; body() } }
        let selector = NSSelectorFromString("_doAfterNextPresentationUpdate:")
        if webView.responds(to: selector) {
            typealias Call = @convention(c) (AnyObject, Selector, @escaping @convention(block) () -> Void) -> Void
            unsafeBitCast(webView.method(for: selector), to: Call.self)(webView, selector) { once() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { once() }
    }

    // MARK: - Exit

    /// The page is restored when its view next lands outside a crop, in its tab or a split pane;
    /// minimising leaves it isolated off screen until then.
    /// The close button: the video stops with the window. (Returning to the tab, a hidden sidebar and the like still
    /// use `exit()`, which lets it carry on.)
    func closeAndPause() {
        run("if (v && !v.paused) v.pause();")
        exit()
    }

    /// The close button, whichever this is: a call goes on in its tab.
    func close() {
        if call.isCall { exit() } else { closeAndPause() }
    }

    func exit() {
        guard itemID != nil else { return }
        closeFloat()
        clear()
    }

    private func clear() {
        generation += 1
        call.stop()
        isFloating = false
        isReady = false
        itemID = nil
        webView = nil
        session = nil
        videoRect = .zero
        frame = nil
    }

    /// Exits when the sidebar is showing `itemID`, and in either case stops the bar describing
    /// that page: reaching the tab again, or closing it, ends the sidebar's claim on it.
    func exitIfShowing(_ itemID: UUID) {
        if barSession?.itemID == itemID { barSession = nil }
        guard self.itemID == itemID else { return }
        exit()
    }

    /// Brings this window forward on the video's tab; selecting the tab plays the video inline again.
    func returnToTab() {
        guard let session, let windowState, let tabs = session.controller else { return }
        windowState.window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        tabs.select(session.itemID, in: windowState)
    }

    // MARK: - Floating

    /// Called mid-drag from the sidebar: the panel appears under the pointer and keeps following.
    /// `remember` is false where the sidebar's going, not the person, floats it.
    func popOut(remember: Bool = true) {
        guard let webView, isReady, !isFloating else { return }
        if remember { Self.prefersFloat = true }
        let size = CGSize(width: Self.lastFloatWidth, height: floatHeight(Self.lastFloatWidth))
        let mouse = NSEvent.mouseLocation
        var free = CGRect(origin: CGPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2), size: size)
        // Back where it last floated, unless that screen is gone. The first time, the bottom right
        // corner of the window's screen, where system picture-in-picture opens.
        if let origin = Self.lastFloatOrigin,
           NSScreen.screens.contains(where: { $0.visibleFrame.intersects(CGRect(origin: origin, size: size)) }) {
            free = CGRect(origin: origin, size: size)
        } else if NSEvent.pressedMouseButtons & 1 == 0,
                  let screen = (webView.window?.screen ?? NSScreen.main)?.visibleFrame {
            let margin: CGFloat = 24
            free = CGRect(x: screen.maxX - size.width - margin, y: screen.minY + margin, width: size.width, height: size.height)
        }
        // Opens over the docked video: a drag starts snapped into the dock box it is leaving.
        let docked = webView.superview.flatMap { view in
            view.window.map { $0.convertToScreen(view.convert(view.bounds, to: nil)) }
        } ?? free
        let dragging = NSEvent.pressedMouseButtons & 1 == 1
        // The icon sidebar's pop-up, where the video is leaving one. It goes at once: SwiftUI closes it only after the
        // drag, and until then its emptied box stayed on screen.
        let popup = webView.window.flatMap { $0 === windowState?.window ? nil : $0 }
        let panel = SidebarPiPFloatPanel(contentRect: docked)
        panel.keepShape(of: call.isCall ? nil : aspect)
        let root = FloatRootView(controller: self, frame: CGRect(origin: .zero, size: docked.size))
        root.container.crop = videoRect
        root.isCall = call.isCall
        panel.contentView = root
        // With the web view as first responder, YouTube's search box took focus within a second
        // of every pop-out and dropped its history over the video.
        panel.initialFirstResponder = root

        // Set before the move: the docked host must see it and leave the view alone.
        isFloating = true
        isDragging = dragging
        isOverDock = dragging
        webView.autoresizingMask = []
        root.container.addSubview(webView)
        panel.orderFrontRegardless()
        popup?.orderOut(nil)
        floatWindow = panel
        if dragging {
            DispatchQueue.main.async { self.trackDrag(freeSize: size) }
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NookDesign.Motion.standardDuration
                panel.animator().setFrame(free, display: true)
            }
        }
    }

    /// Back into the sidebar: the docked host adopts the view once it is orphaned. A hidden
    /// sidebar has no host, so the video stays afloat.
    /// `remember` is false when the panel sits snapped in the dock box, which is not its place.
    func dock(remember: Bool = true) {
        guard isFloating, windowState?.isSidebarVisible == true else { return }
        Self.prefersFloat = false
        closeFloat(remember: remember)
        isFloating = false
    }

    /// Called when the panel comes to rest: after a drag, a resize, or as it closes.
    func rememberFloat() {
        guard let floatWindow, !isOverDock else { return }
        Self.lastFloatWidth = floatWindow.frame.width
        Self.lastFloatOrigin = floatWindow.frame.origin
    }

    private func closeFloat(remember: Bool = true) {
        guard let floatWindow else { return }
        if remember { rememberFloat() }
        webView?.removeFromSuperview()
        floatWindow.close()
        self.floatWindow = nil
    }

    /// Moves the panel with the mouse until release, docking when released over the drop zone.
    /// `freeSize` is the panel's size outside the dock box, when it starts snapped inside it.
    func trackDrag(freeSize: CGSize? = nil) {
        guard let window = floatWindow else { return }
        guard NSEvent.pressedMouseButtons & 1 == 1 else {
            // Let go before tracking began, still in the box: nothing left the sidebar.
            if isOverDock {
                isDragging = false
                isOverDock = false
                dock(remember: false)
            }
            return
        }
        let start = NSEvent.mouseLocation
        let size = freeSize ?? window.frame.size
        // As a share of the panel, so one snapped small grows back around the same spot.
        let grab = CGPoint(x: (start.x - window.frame.minX) / window.frame.width,
                           y: (start.y - window.frame.minY) / window.frame.height)
        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: NSEvent.foreverDuration,
                           mode: .eventTracking) { [weak self] event, stop in
            guard let self, let event, event.type == .leftMouseDragged else {
                stop.pointee = true
                guard let self else { return }
                let shouldDock = self.isOverDock
                self.isDragging = false
                self.isOverDock = false
                if shouldDock {
                    self.dock(remember: false)
                    // A resize before the drag still counts; the snapped size does not.
                    Self.lastFloatWidth = size.width
                } else {
                    self.rememberFloat()
                    (window.contentView as? FloatRootView)?.syncHover()
                }
                return
            }
            let mouse = NSEvent.mouseLocation
            // A press that barely moves is a click or a held edge, not a drag: nothing moves, and the panel never
            // collapses into the dock box from a held press.
            if !self.isDragging, hypot(mouse.x - start.x, mouse.y - start.y) < 4 { return }
            if !self.isDragging { self.isDragging = true }
            let zone = self.dockZone
            // The box is drawn a frame after the drag starts; until then the panel stays put.
            let over = zone.map { $0.contains(mouse) } ?? self.isOverDock
            let free = CGRect(origin: CGPoint(x: mouse.x - grab.x * size.width, y: mouse.y - grab.y * size.height),
                              size: size)
            if !self.snapsIntoDock {
                self.isOverDock = over
                // The whole frame: one dragged out of the pop-up starts at the pop-up's size.
                window.setFrame(free, display: true)
            } else if over != self.isOverDock {
                self.isOverDock = over
                // Shrinks into the box on the way in, grows back under the pointer on the way out.
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = NookDesign.Motion.standardDuration
                    window.animator().setFrame(over ? zone ?? free : free, display: true)
                }
            } else if !over {
                window.setFrameOrigin(free.origin)
            }
        }
    }

    private var dockZone: CGRect? {
        guard let view = dockZoneView, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    /// Takes over another window's video, docked or floating, when this window gains focus.
    func adopt(from other: SidebarPiPController) {
        videoRect = other.videoRect
        frame = other.frame
        inner = other.inner
        outer = other.outer
        session = other.session
        barSession = other.barSession
        webView = other.webView
        floatWindow = other.floatWindow
        (floatWindow?.contentView as? FloatRootView)?.controller = self
        isFloating = other.isFloating
        itemID = other.itemID
        if let webView { call.watch(webView) }
        let ready = other.isReady
        other.floatWindow = nil
        other.barSession = nil
        other.clear()
        generation += 1
        isReady = ready
        if ready, let webView { followAll(webView) }
        if let session { followNavigation(of: session, generation: generation) }
    }

    var isPlaying: Bool {
        guard let session else { return false }
        return session.hasPlayingVideo || session.hasPlayingAudio || session.isPlayingFrameVideo
    }

    /// Runs `body` with the isolated video as `v`, in whichever frame holds it.
    private func run(_ body: String, reply: ((Result<Any, Error>) -> Void)? = nil) {
        webView?.evaluateJavaScript("(() => { const v = window.__nookPiP?.video(); \(body) })();",
                                    in: frame, in: Self.world, completionHandler: reply)
    }

    func togglePlay() {
        run("if (v) v.paused ? v.play() : v.pause();")
    }

    func seek(_ seconds: Int) {
        run("if (v) v.currentTime = Math.max(0, Math.min(v.duration || Infinity, v.currentTime + (\(seconds))));")
    }

    /// Position and length in seconds; nil for a live stream, which has no length.
    func playback(_ reply: @escaping ((time: Double, duration: Double)?) -> Void) {
        run("return v && isFinite(v.duration) && v.duration > 0 ? [v.currentTime, v.duration] : null;") { result in
            let pair = (try? result.get()) as? [Double]
            reply(pair?.count == 2 ? (pair![0], pair![1]) : nil)
        }
    }

    func scrub(to seconds: Double) {
        run("if (v) v.currentTime = \(seconds);")
    }

    /// Undoes `pageScript` in a page whose view has left the crop.
    static func restorePage(in webView: WKWebView, frame: WKFrameInfo? = nil) {
        webView.evaluateJavaScript("window.__nookPiP?.restore(true);", in: nil, in: world)
        if let frame { webView.evaluateJavaScript("window.__nookPiP?.restore(true);", in: frame, in: world) }
    }

    // MARK: - Page script

    /// Picks the video a person is watching: in system PiP, then playing, audible, largest.
    /// Shared with `PiPManager`, which runs it in the page's world.
    static let pickerScript = """
    const nookPlaying = v => !v.paused && !v.ended && v.readyState >= 2;
    // Feed autoplay, shorts and reels: nobody chose to watch these.
    const nookRefusesAutomatic = v => !nookPlaying(v) || v.muted || v.volume === 0 || v.loop
        || v.videoHeight > v.videoWidth;
    function nookPickVideo() {
        const playing = nookPlaying;
        const area = v => { const r = v.getBoundingClientRect(); return r.width * r.height; };
        const found = [...document.querySelectorAll('video')];
        if (!found.some(playing)) {
            // Some players keep the video in an open shadow root.
            const roots = [document];
            while (roots.length) {
                for (const el of roots.pop().querySelectorAll('*')) {
                    if (!el.shadowRoot) continue;
                    roots.push(el.shadowRoot);
                    found.push(...el.shadowRoot.querySelectorAll('video'));
                }
            }
        }
        const score = v => (v.webkitPresentationMode === 'picture-in-picture' ? 8 : 0)
            + (playing(v) ? 4 : 0) + (!v.muted && v.volume > 0 ? 2 : 0);
        return found.filter(v => area(v) > 1 || v.webkitPresentationMode === 'picture-in-picture')
            .sort((a, b) => score(b) - score(a) || area(b) - area(a))[0] || null;
    }
    """

    /// Defines `__nookPiP`: hides the rest of the player and anything over the video, in place.
    /// Visibility is used because a descendant can override it and stacking contexts cannot.
    static let pageScript = """
    if (!window.__nookPiP) window.__nookPiP = (() => {
        \(pickerScript)
        const S = { styles: [], covers: [] };
        const css = '[data-nook-pip-root] *, [data-nook-pip-root]::before, [data-nook-pip-root]::after, '
            + '[data-nook-pip-cover] { visibility: hidden !important; } '
            + '[data-nook-pip-video] { visibility: visible !important; }';
        const parentOf = n => n.parentElement || (n.parentNode && n.parentNode.host) || null;

        // The video's painted frame in CSS pixels, which letterboxing makes smaller than its box.
        function painted(v) {
            const cs = getComputedStyle(v), r = v.getBoundingClientRect();
            const px = k => parseFloat(cs[k]) || 0;
            let x = r.x + px('borderLeftWidth') + px('paddingLeft');
            let y = r.y + px('borderTopWidth') + px('paddingTop');
            let w = r.width - px('borderLeftWidth') - px('borderRightWidth') - px('paddingLeft') - px('paddingRight');
            let h = r.height - px('borderTopWidth') - px('borderBottomWidth') - px('paddingTop') - px('paddingBottom');
            const vw = v.videoWidth, vh = v.videoHeight;
            const s = { contain: Math.min(w / vw, h / vh), 'scale-down': Math.min(1, w / vw, h / vh), none: 1 }[cs.objectFit];
            if (vw > 0 && vh > 0 && s) {
                const [ox, oy] = (cs.objectPosition || '').split(' ');
                const offset = (t, free) => t && t.endsWith('%') ? free * parseFloat(t) / 100
                    : t && t.endsWith('px') ? parseFloat(t) : free / 2;
                x += offset(ox, w - vw * s);
                y += offset(oy, h - vh * s);
                w = vw * s;
                h = vh * s;
            }
            return { x, y, w, h };
        }

        // Only what is inside the viewport is drawn.
        function clip(p) {
            const x = Math.max(p.x, 0), y = Math.max(p.y, 0);
            return { x, y, w: Math.min(p.x + p.w, innerWidth) - x, h: Math.min(p.y + p.h, innerHeight) - y };
        }

        // The frame an embedded player sits in, told apart by the size it reported.
        // shortcut: one level deep; a player in a frame within a frame falls back to the system's window.
        function pickFrame([w, h]) {
            return [...document.querySelectorAll('iframe')]
                .filter(f => Math.abs(f.clientWidth - w) <= 2 && Math.abs(f.clientHeight - h) <= 2 && f.clientWidth > 1)[0] || null;
        }

        function rect() {
            if (!S.video || !S.video.isConnected) return { ok: false };
            const p = clip(painted(S.video)), vv = visualViewport, k = S.zoom * (vv ? vv.scale : 1);
            const ox = vv ? vv.offsetLeft : 0, oy = vv ? vv.offsetTop : 0;
            return { ok: true, x: (p.x - ox) * k, y: (p.y - oy) * k, w: p.w * k, h: p.h * k, vw: innerWidth, vh: innerHeight };
        }

        // Scrolls only when the video is mostly out of view, and remembers where the page was.
        function bringIntoView(v) {
            const p = painted(v), c = clip(p);
            if (Math.max(0, c.w) * Math.max(0, c.h) >= 0.9 * p.w * p.h) return;
            // Every scroller the scroll may move, not only the window.
            if (!S.scroll) {
                S.scroll = { url: location.href, at: [] };
                for (let n = parentOf(v); n; n = parentOf(n)) S.scroll.at.push([n, n.scrollLeft, n.scrollTop]);
            }
            v.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
        }

        // The highest ancestor that is still about the video's size: the player.
        function playerRoot(v) {
            const box = v.getBoundingClientRect();
            let root = v;
            for (let n = parentOf(v); n && n !== document.body && n !== document.documentElement; n = parentOf(n)) {
                const r = n.getBoundingClientRect();
                if (r.width > box.width * 1.25 + 8 || r.height > box.height * 1.5 + 8) break;
                root = n;
            }
            return root;
        }

        // Anything outside the player painted over the video: a sticky header, a banner.
        function markCovers() {
            const p = clip(painted(S.video)), stop = new Set();
            for (let n = S.root; n; n = parentOf(n)) stop.add(n);
            for (const fx of [0.02, 0.5, 0.98]) for (const fy of [0.02, 0.5, 0.98]) {
                for (const el of document.elementsFromPoint(p.x + p.w * fx, p.y + p.h * fy)) {
                    if (stop.has(el) || S.root.contains(el)) break;
                    if (el.hasAttribute('data-nook-pip-cover')) continue;
                    el.setAttribute('data-nook-pip-cover', '');
                    S.covers.push(el);
                }
            }
        }

        // A meeting site with no video element: its largest canvas.
        function pickCanvas() {
            const area = c => { const r = c.getBoundingClientRect(); return r.width * r.height; };
            return [...document.querySelectorAll('canvas')].filter(c => area(c) > 40000).sort((a, b) => area(b) - area(a))[0] || null;
        }

        function isolate(zoom, automatic, size, canvas) {
            restore(false);
            S.size = size;
            S.canvas = canvas;
            const v = size ? pickFrame(size) : nookPickVideo() || (canvas ? pickCanvas() : null);
            if (!v) return { ok: false };
            if (automatic && nookRefusesAutomatic(v)) return { ok: false, skip: true };
            S.zoom = zoom;
            S.video = v;
            bringIntoView(v);
            S.root = playerRoot(v);
            S.root.setAttribute('data-nook-pip-root', '');
            v.setAttribute('data-nook-pip-video', '');
            for (const node of new Set([document, S.root.getRootNode(), v.getRootNode()])) {
                const style = document.createElement('style');
                style.textContent = css;
                (node.head || node.documentElement || node).appendChild(style);
                S.styles.push(style);
                // A site's style-src rule blocks a <style>; a sheet of the script's own is not asked.
                if (!style.sheet && node.adoptedStyleSheets) {
                    const sheet = new CSSStyleSheet();
                    sheet.replaceSync(css);
                    node.adoptedStyleSheets = [...node.adoptedStyleSheets, sheet];
                    S.styles.push({ remove() { node.adoptedStyleSheets = [...node.adoptedStyleSheets].filter(s => s !== sheet); } });
                }
            }
            if (v.controls) { S.controls = true; v.controls = false; }
            markCovers();
            // A page reduced to its video must not hold text focus: a focused search box drops
            // its suggestions over the video.
            const a = document.activeElement;
            if (a && (a.tagName === 'INPUT' || a.tagName === 'TEXTAREA' || a.isContentEditable)) a.blur();
            watch();
            return rect();
        }

        // Reports the next change to the video's rect, re-isolating when the page swaps the
        // element out. Event driven: nothing runs while the page is still.
        function watch() {
            const bump = () => {
                if (S.queued) return;
                S.queued = true;
                requestAnimationFrame(() => {
                    S.queued = false;
                    if (!S.video) return;
                    if (!S.video.isConnected) {
                        isolate(S.zoom, false, S.size, S.canvas);
                    } else {
                        // A page can scroll itself while its video floats: bring the video back, or the crop
                        // narrows to the strip left in view.
                        bringIntoView(S.video);
                        for (const el of S.covers) el.removeAttribute('data-nook-pip-cover');
                        S.covers = [];
                        markCovers();
                    }
                    S.dirty = true;
                    flush();
                });
            };
            const observer = new ResizeObserver(bump);
            observer.observe(S.video);
            const video = S.video;
            const events = ['resize', 'loadedmetadata', 'emptied'];
            events.forEach(e => video.addEventListener(e, bump));
            // Only scrollers that carry the video: a chat scrolling beside it moves nothing.
            const scrolled = e => {
                for (let n = video; n; n = parentOf(n)) if (n === e.target) return bump();
                if (e.target === document) bump();
            };
            addEventListener('resize', bump);
            addEventListener('scroll', scrolled, { capture: true, passive: true });
            S.unwatch = () => {
                observer.disconnect();
                events.forEach(e => video.removeEventListener(e, bump));
                removeEventListener('resize', bump);
                removeEventListener('scroll', scrolled, { capture: true });
            };
        }

        function flush() {
            if (!S.dirty || !S.waiter) return;
            S.dirty = false;
            const r = rect(), key = JSON.stringify(r);
            if (r.ok && key === S.sent) return;
            S.sent = key;
            const waiter = S.waiter;
            S.waiter = null;
            waiter(r);
        }

        function next() {
            if (S.waiter) S.waiter({ ok: false, ended: true });
            return new Promise(resolve => { S.waiter = resolve; flush(); });
        }

        function restore(finished) {
            if (S.unwatch) S.unwatch();
            if (S.root) S.root.removeAttribute('data-nook-pip-root');
            if (S.video) {
                S.video.removeAttribute('data-nook-pip-video');
                if (S.controls) S.video.controls = true;
            }
            for (const el of S.covers) el.removeAttribute('data-nook-pip-cover');
            for (const el of S.styles) el.remove();
            Object.assign(S, { root: null, video: null, controls: false, covers: [], styles: [], unwatch: null, sent: null });
            if (!finished) return;
            if (S.scroll && S.scroll.url === location.href) {
                for (const [n, x, y] of S.scroll.at) n.scrollTo({ left: x, top: y, behavior: 'instant' });
            }
            S.scroll = null;
            if (S.waiter) {
                const waiter = S.waiter;
                S.waiter = null;
                waiter({ ok: false, ended: true });
            }
        }

        return { isolate, next, restore, video: () => S.video };
    })();
    """
}

// MARK: - View

/// The video itself, sized to the real aspect ratio of the media so nothing letterboxes, sitting
/// directly above `MediaControlsView`.
struct SidebarPiPView: View {
    @Environment(BrowserWindowState.self) var windowState

    @State private var isHovering = false

    private var controller: SidebarPiPController? { windowState.sidebarPiPController }

    var body: some View {
        if let controller, controller.isDocked, let webView = controller.webView {
            let isCall = controller.call.isCall
            VStack(spacing: 0) {
                SidebarPiPWebViewHost(controller: controller, webView: webView, videoRect: controller.videoRect)
                    .aspectRatio(controller.aspect, contentMode: .fit)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .nookElevation(isCall ? .flat : .raised)
                    .overlay {
                        if isHovering, controller.isReady, !isCall { controls(controller) }
                    }
                if isCall {
                    CallBar(controller: controller, corner: ("Pop Out", "pip.exit", { controller.popOut() }), size: 30)
                        .padding(.top, NookDesign.Spacing.xs)
                }
            }
            .padding(isCall ? NookDesign.Spacing.xs : 0)
            .background { if isCall { NookDesign.Radius.shape(NookDesign.Tab.folderRadius).fill(NookDesign.Surface.card) } }
                // The video is watched from other apps, so hover must not wait for a click.
                .onHoverTracking(always: true) { hovering in
                    withAnimation(NookDesign.Motion.quick) { isHovering = hovering }
                }
                .gesture(DragGesture(minimumDistance: NookDesign.Spacing.md)
                    .onChanged { _ in controller.popOut() })
                // The view is hosted from the start so the page never leaves the window; the video
                // rises out of the bar once its isolated frame is on screen.
                .modifier(CollapseModifier(heightScale: controller.isReady ? 1 : CollapseModifier.collapsed))
                .opacity(controller.isReady ? 1 : 0)
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                .transition(.asymmetric(insertion: .identity, removal: .collapseIntoBar))
        } else if let controller, controller.isFloating, controller.isDragging {
            dropZone(controller)
        }
    }

    private func dropZone(_ controller: SidebarPiPController) -> some View {
        NookDesign.Radius.shape(NookDesign.Tab.radius)
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [NookDesign.Spacing.sm, NookDesign.Spacing.xs]))
            .overlay { Label("Dock video", systemImage: "pip.enter").font(NookDesign.Font.caption) }
            .foregroundStyle(controller.isOverDock ? .primary : .tertiary)
            .aspectRatio(controller.aspect, contentMode: .fit)
            .background(DockZoneReporter(controller: controller, snaps: true))
            .padding(.horizontal, NookDesign.Spacing.sidebarInset)
    }

    private func controls(_ controller: SidebarPiPController) -> some View {
        PiPControls(controller: controller, corner: ("Pop Out", "pip.exit", { controller.popOut() })) {
            withAnimation(NookDesign.Motion.quick) {
                isHovering = false
                controller.closeAndPause()
            }
        }
        .transition(.opacity)
    }
}

// MARK: - Icon sidebar

/// A docked video as the icon sidebar shows it: beside its cell, with the controls under it, clear of the picture.
struct SidebarPiPCard: View {
    let controller: SidebarPiPController

    var body: some View {
        if controller.isDocked, let webView = controller.webView, let session = controller.session {
            let playing = controller.isPlaying
            VStack(spacing: NookDesign.Spacing.md) {
                SidebarPiPWebViewHost(controller: controller, webView: webView, videoRect: controller.videoRect)
                    .aspectRatio(controller.aspect, contentMode: .fit)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .gesture(DragGesture(minimumDistance: NookDesign.Spacing.md)
                        .onChanged { _ in controller.popOut() })
                if controller.call.isCall {
                    CallBar(controller: controller, corner: ("Pop Out", "pip.exit", { controller.popOut() }))
                } else {
                    PiPScrubber(controller: controller, scale: 1, isActive: true)
                    HStack(spacing: 0) {
                        button("Rewind", "gobackward.10") { controller.seek(-10) }
                        button(playing ? "Pause" : "Play", playing ? "pause.fill" : "play.fill") { controller.togglePlay() }
                        button("Forward", "goforward.10") { controller.seek(10) }
                        button(session.isAudioMuted ? "Unmute" : "Mute",
                               session.isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") { session.toggleMute() }
                        Spacer(minLength: 0)
                        button("Pop Out", "pip.exit") { controller.popOut() }
                        button("Return to Tab", "arrow.up.forward.app") { controller.returnToTab() }
                        button("Close", "xmark") { controller.closeAndPause() }
                    }
                }
            }
            .padding(.horizontal, NookDesign.Spacing.md)
            // Media controls stay dark, as over the video.
            .environment(\.colorScheme, .dark)
        }
    }

    private func button(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
        }
        .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: NookDesign.Radius.sm))
        .vegaHelp(label)
        .accessibilityLabel(label)
    }
}

/// The whole icon sidebar takes a dragged video; `SidebarPiPSlot` shows where its cell will be.
struct SidebarPiPRailDrop: View {
    let controller: SidebarPiPController

    var body: some View {
        if controller.isFloating, controller.isDragging { DockZoneReporter(controller: controller, snaps: false) }
    }
}

/// The cell a dragged video would become.
struct SidebarPiPSlot: View {
    let controller: SidebarPiPController

    var body: some View {
        NookDesign.Radius.shape(NookDesign.Tab.radius)
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [NookDesign.Spacing.sm, NookDesign.Spacing.xs]))
            .overlay { Image(systemName: "pip.enter").font(.system(size: NookDesign.Size.rowGlyph, weight: .medium)) }
            .foregroundStyle(controller.isOverDock ? .primary : .tertiary)
            .frame(width: NookDesign.Size.chromeControl, height: NookDesign.Size.iconButton)
            .accessibilityLabel("Dock video")
    }
}

// MARK: - Web view host

/// Crops the web view down to the video's rectangle. The page lays out at a normal desktop size
/// and keeps it; a layer transform on the clipping container scales the video's rect to fill the
/// sidebar slot.
private struct SidebarPiPWebViewHost: NSViewRepresentable {
    let controller: SidebarPiPController
    let webView: WKWebView
    let videoRect: CGRect

    func makeNSView(context: Context) -> SidebarPiPCropView {
        SidebarPiPCropView(frame: .zero)
    }

    func updateNSView(_ container: SidebarPiPCropView, context: Context) {
        // A host on its way out still gets updates; it must not take back a view that floated.
        guard !controller.isFloating, controller.webView === webView else { return }
        if webView.superview !== container {
            // No autoresizing and no frame change: the page must keep the layout it was measured
            // in. Cropping needs no particular size, and reflowing costs a white repaint.
            webView.autoresizingMask = []
            container.addSubview(webView)
        }
        container.crop = videoRect
    }

    static func dismantleNSView(_ container: SidebarPiPCropView, coordinator: ()) {
        container.subviews.forEach { $0.removeFromSuperview() }
    }
}

/// Flipped so its coordinates match the page's. A web view inside one ignores the pointer
/// (`FocusableWKWebView`), since AppKit would map it without the crop's transform.
final class SidebarPiPCropView: NSView {
    var crop: CGRect = .zero { didSet { needsLayout = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // Drawn over the tab list's hidden rows, whose drags would otherwise start from here.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { NookDragSessionManager.shared.addDragBarrier(self) }
    }

    // The page gets no clicks or scrolls: a click would select its tab, a scroll would move
    // the video out from under the crop.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func layout() {
        super.layout()
        guard crop.width > 1, crop.height > 1, bounds.width > 1, bounds.height > 1, let layer else { return }
        // Fill on both axes, centred, so a rect whose aspect lags the slot trims video rather
        // than showing page around it.
        let scale = max(bounds.width / crop.width, bounds.height / crop.height)
        let inset = CGPoint(x: (bounds.width - crop.width * scale) / 2, y: (bounds.height - crop.height * scale) / 2)
        layer.sublayerTransform = CATransform3DConcat(
            CATransform3DConcat(CATransform3DMakeTranslation(-crop.minX, -crop.minY, 0),
                                CATransform3DMakeScale(scale, scale, 1)),
            CATransform3DMakeTranslation(inset.x, inset.y, 0))
    }
}

// MARK: - Controls

/// The system PiP window's controls: scrim squircles at its sizes, scaled down below a 300pt-wide
/// player. Close sends the video back to its tab still playing, which the media bar then holds.
private struct PiPControls: View {
    weak var controller: SidebarPiPController?
    /// Top right: pop out when docked, back to the sidebar when afloat.
    let corner: (label: String, symbol: String, action: () -> Void)
    let onClose: () -> Void
    /// Each button's frame, so the float panel can keep every other click for its drag.
    var onButtonFrames: ([CGRect]) -> Void = { _ in }
    /// False while the float panel keeps the controls hidden.
    var isActive = true

    private let referenceWidth: CGFloat = 300

    var body: some View {
        GeometryReader { proxy in
            let scale = min(1, max(0.6, proxy.size.width / referenceWidth))
            ZStack {
                HStack(spacing: NookDesign.Spacing.lg * scale) {
                    button("Rewind", "gobackward.10", NookDesign.Size.pipSkip * scale) { controller?.seek(-10) }
                    button(isPlaying ? "Pause" : "Play", isPlaying ? "pause.fill" : "play.fill",
                           NookDesign.Size.pipPlay * scale) { controller?.togglePlay() }
                    button("Forward", "goforward.10", NookDesign.Size.pipSkip * scale) { controller?.seek(10) }
                }

                HStack(spacing: NookDesign.Spacing.sm * scale) {
                    button("Close", "xmark", NookDesign.Size.chromeControl * scale, action: onClose)
                    Spacer()
                    button("Return to Tab", "arrow.up.forward.app", NookDesign.Size.chromeControl * scale) {
                        controller?.returnToTab()
                    }
                    button(corner.label, corner.symbol, NookDesign.Size.chromeControl * scale, action: corner.action)
                }
                .padding(NookDesign.Spacing.sm * scale)
                .frame(maxHeight: .infinity, alignment: .top)

                PiPScrubber(controller: controller, scale: scale, isActive: isActive)
                    .padding(NookDesign.Spacing.sm * scale)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        // Media controls stay dark over any video, whatever the app's appearance.
        .environment(\.colorScheme, .dark)
        .onPreferenceChange(PiPButtonFrames.self) { onButtonFrames($0) }
    }

    private var isPlaying: Bool { controller?.isPlaying == true }

    private static let animatedIcons = ["pip.exit": "pip-exit", "xmark": "error", "arrow.up.forward.app": "external-link"]

    private func button(_ label: String, _ symbol: String, _ diameter: CGFloat,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                // Vega's own animated icons where there is one; the rest stay SF Symbols.
                if let animation = Self.animatedIcons[symbol] {
                    AnimatedIcon(animation, fallback: symbol, size: diameter * 0.5, ink: .white)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: diameter * 0.4, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
                .frame(width: diameter, height: diameter)
                .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .nookMediaControl(in: NookDesign.Radius.shape(NookDesign.Tab.radius))
        .vegaHelp(label)
        .accessibilityLabel(label)
        .background(GeometryReader {
            Color.clear.preference(key: PiPButtonFrames.self, value: [$0.frame(in: .global)])
        })
    }
}

/// Position, length and seeking; nothing for a live stream.
private struct PiPScrubber: View {
    weak var controller: SidebarPiPController?
    let scale: CGFloat
    /// False while it is not seen, so the page is not asked.
    let isActive: Bool

    @State private var playback: (time: Double, duration: Double)?
    /// The time under the pointer during a drag; the video seeks on release.
    @State private var scrubTime: Double?

    var body: some View {
        // A stack, not a group: an empty group runs no task. Its height is held from the start, since a pop-up is
        // measured before the first answer.
        ZStack {
            if let playback { bar(playback) }
        }
        .frame(minHeight: NookDesign.Size.rowButton * scale)
        // ponytail: asked twice a second while the controls show; switch to the page's timeupdate events if this
        // ever shows in a profile.
        .task(id: isActive) {
            while isActive, !Task.isCancelled {
                controller?.playback { playback = $0 }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func bar(_ playback: (time: Double, duration: Double)) -> some View {
        let time = scrubTime ?? playback.time
        let shape = NookDesign.Radius.shape(NookDesign.Size.pipScrub / 2)
        return HStack(spacing: NookDesign.Spacing.sm * scale) {
            Text(Self.clock(time))
            GeometryReader { proxy in
                let at = { (x: CGFloat) in playback.duration * min(1, max(0, x / proxy.size.width)) }
                ZStack(alignment: .leading) {
                    shape.fill(.tertiary)
                    shape.fill(.white).frame(width: proxy.size.width * min(1, time / playback.duration))
                }
                .frame(height: NookDesign.Size.pipScrub)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { scrubTime = at($0.location.x) }
                    .onEnded {
                        let target = at($0.location.x)
                        controller?.scrub(to: target)
                        self.playback?.time = target
                        scrubTime = nil
                    })
            }
            Text(Self.clock(playback.duration))
        }
        .font(NookDesign.Font.caption.monospacedDigit())
        .foregroundStyle(.white)
        .frame(height: NookDesign.Size.rowButton * scale)
        .padding(.horizontal, NookDesign.Spacing.sm * scale)
        .nookMediaControl(in: NookDesign.Radius.shape(NookDesign.Tab.radius))
        .background(GeometryReader {
            Color.clear.preference(key: PiPButtonFrames.self, value: [$0.frame(in: .global)])
        })
    }

    private static func clock(_ seconds: Double) -> String {
        Duration.seconds(Int(seconds)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

struct PiPButtonFrames: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

/// Clicks on a panel that never becomes key are all first clicks.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Tells the controller where the sidebar's drop zone is on screen.
private struct DockZoneReporter: NSViewRepresentable {
    let controller: SidebarPiPController
    let snaps: Bool

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        controller.dockZoneView = view
        controller.snapsIntoDock = snaps
    }
}

// MARK: - Float panel

/// Above every app and on every space, fullscreen ones included, without taking focus.
private final class SidebarPiPFloatPanel: NSPanel {
    init(contentRect: CGRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel, .resizable],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true   // the resize cursors follow the pointer over the edges
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
    }
}

private extension NSPanel {
    /// The shape the system's own edge resize keeps. Not taken from the panel's first rect: that is the docked slot, which can
    /// be the slim media bar, and shrinking from an edge then pulled the panel into a thin horizontal pill.
    /// nil for a call, whose row of buttons keeps its height.
    func keepShape(of aspect: CGFloat?) {
        guard let aspect else {
            contentResizeIncrements = CGSize(width: 1, height: 1)
            contentMinSize = CGSize(width: 240, height: 120)
            return
        }
        contentAspectRatio = CGSize(width: aspect, height: 1)
        contentMinSize = CGSize(width: 240, height: 240 / aspect)
    }
}

/// Sets the cursor over the panel's edges. It takes no clicks; the root view's mouse-down starts the resize.
private final class PiPEdgeCursorView: NSView {
    var cursorAt: ((NSPoint) -> NSCursor?)?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }

    private func update(_ event: NSEvent) {
        guard let cursor = cursorAt?(convert(event.locationInWindow, from: nil)) else { return }
        cursor.set()
    }

    override func mouseMoved(with event: NSEvent) { update(event) }
    override func mouseEntered(with event: NSEvent) { update(event) }
    override func cursorUpdate(with event: NSEvent) { update(event) }
}

/// The panel's content: the cropped video, hover controls, and the mouse-down that starts a drag.
private final class FloatRootView: NSView {
    weak var controller: SidebarPiPController? { didSet { controls.rootView = makeControls(active: !controls.isHidden) } }
    let container = SidebarPiPCropView(frame: .zero)
    private lazy var controls = FirstMouseHostingView(rootView: makeControls())
    /// A call's picture has this round it, and a row of buttons under it.
    static let inset: CGFloat = NookDesign.Spacing.xs
    private var callBar: NSView?
    var isCall = false {
        didSet {
            guard isCall != oldValue else { return }
            callBar?.removeFromSuperview()
            callBar = nil
            buttonFrames = []
            layer?.cornerRadius = isCall ? NookDesign.Tab.folderRadius : NookDesign.Tab.radius
            layer?.backgroundColor = isCall ? NSColor(Color.spacePanel(VegaTheme.shared.accent, dark: true)).cgColor : NSColor.black.cgColor
            container.layer?.cornerRadius = isCall ? NookDesign.Tab.radius : 0
            container.layer?.cornerCurve = .continuous
            if isCall, let controller {
                let bar = FirstMouseHostingView(rootView: CallBar(
                    controller: controller, corner: ("Return to Sidebar", "pip.enter", { [weak self] in self?.controller?.dock() }),
                    onButtonFrames: { [weak self] in self?.buttonFrames = $0 })
                    .padding(.horizontal, Self.inset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.colorScheme, .dark))
                addSubview(bar, positioned: .below, relativeTo: subviews.last)
                callBar = bar
            }
            controls.isHidden = true
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        // AppKit counts from the bottom.
        let bar = NookDesign.Size.bar, inset = Self.inset
        container.frame = isCall
            ? CGRect(x: inset, y: bar, width: max(0, bounds.width - 2 * inset), height: max(0, bounds.height - bar - inset)) : bounds
        callBar?.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bar)
        controls.frame = bounds
    }
    /// In the controls' flipped space; a click anywhere else starts a drag.
    private var buttonFrames: [CGRect] = []

    init(controller: SidebarPiPController, frame: CGRect) {
        self.controller = controller
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.cornerRadius = NookDesign.Tab.radius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        controls.isHidden = true
        for view in [container, controls] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        // On top: the video's page and the hover controls set their own cursors and covered the resize ones.
        let edges = PiPEdgeCursorView(frame: bounds)
        edges.autoresizingMask = [.width, .height]
        edges.cursorAt = { [weak self] point in self.flatMap { $0.cursor(for: $0.edge(at: point)) } }
        addSubview(edges)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func makeControls(active: Bool = false) -> PiPControls {
        PiPControls(
            controller: controller,
            corner: ("Return to Sidebar", "pip.enter", { [weak self] in self?.controller?.dock() }),
            onClose: { [weak self] in self?.controller?.closeAndPause() },
            onButtonFrames: { [weak self] in self?.buttonFrames = $0 },
            isActive: active
        )
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let callBar, let superview {
            let local = callBar.convert(point, from: superview)
            if buttonFrames.contains(where: { $0.contains(local) }) { return super.hitTest(point) }
            return frame.contains(point) ? self : nil
        }
        guard !controls.isHidden, let superview else { return super.hitTest(point) }
        let local = controls.convert(point, from: superview)
        if buttonFrames.contains(where: { $0.contains(local) }) { return super.hitTest(point) }
        return frame.contains(point) ? self : nil
    }

    override var acceptsFirstResponder: Bool { true }

    // The panel never becomes key, so every click is a first click.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The band along each edge, in points, where the panel resizes instead of moving.
    private static let edgeBand: CGFloat = 8

    private enum Edge { case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight }

    private func edge(at point: NSPoint) -> Edge? {
        let band = Self.edgeBand
        let left = point.x <= band, right = point.x >= bounds.width - band
        let bottom = point.y <= band, top = point.y >= bounds.height - band
        switch (left, right, top, bottom) {
        case (true, _, true, _): return .topLeft
        case (_, true, true, _): return .topRight
        case (true, _, _, true): return .bottomLeft
        case (_, true, _, true): return .bottomRight
        case (true, _, _, _): return .left
        case (_, true, _, _): return .right
        case (_, _, true, _): return .top
        case (_, _, _, true): return .bottom
        default: return nil
        }
    }

    private func cursor(for edge: Edge?) -> NSCursor? {
        guard let edge else { return nil }
        let position: NSCursor.FrameResizePosition
        switch edge {
        case .left: position = .left
        case .right: position = .right
        case .top: position = .top
        case .bottom: position = .bottom
        case .topLeft: position = .topLeft
        case .topRight: position = .topRight
        case .bottomLeft: position = .bottomLeft
        case .bottomRight: position = .bottomRight
        }
        return NSCursor.frameResize(position: position, directions: .all)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { controller?.dock(); return }
        if let edge = edge(at: convert(event.locationInWindow, from: nil)) { resize(from: edge) } else { controller?.trackDrag() }
    }

    override func mouseMoved(with event: NSEvent) {
        (cursor(for: edge(at: convert(event.locationInWindow, from: nil))) ?? .arrow).set()
    }

    override func cursorUpdate(with event: NSEvent) { mouseMoved(with: event) }

    /// Resizes with the video's shape kept, the side or corner opposite the one held staying where it is.
    private func resize(from edge: Edge) {
        guard let window else { return }
        let start = NSEvent.mouseLocation
        let original = window.frame
        let controller = controller
        let widthAt = { (height: CGFloat) in controller?.floatWidth(height) ?? height * original.width / original.height }
        let minWidth = window.contentMinSize.width
        let maxWidth = (window.screen?.visibleFrame.width ?? 1600)
        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: NSEvent.foreverDuration,
                           mode: .eventTracking) { event, stop in
            guard let event, event.type == .leftMouseDragged else {
                stop.pointee = true
                return
            }
            let mouse = NSEvent.mouseLocation
            let dx = mouse.x - start.x, dy = mouse.y - start.y
            // The width the drag asks for, from whichever axis it moves along.
            var width: CGFloat
            switch edge {
            case .right, .topRight, .bottomRight: width = original.width + dx
            case .left, .topLeft, .bottomLeft: width = original.width - dx
            case .top: width = widthAt(original.height + dy)
            case .bottom: width = widthAt(original.height - dy)
            }
            if edge == .topRight || edge == .topLeft { width = max(width, widthAt(original.height + dy)) }
            if edge == .bottomRight || edge == .bottomLeft { width = max(width, widthAt(original.height - dy)) }
            width = min(max(width, minWidth), maxWidth)
            let height = controller?.floatHeight(width) ?? width * original.height / original.width
            var frame = CGRect(x: original.minX, y: original.minY, width: width, height: height)
            switch edge {
            case .left, .topLeft, .bottomLeft: frame.origin.x = original.maxX - width
            case .top, .bottom: frame.origin.x = original.midX - width / 2
            default: break
            }
            switch edge {
            case .bottom, .bottomLeft, .bottomRight: frame.origin.y = original.maxY - height
            case .left, .right: frame.origin.y = original.midY - height / 2
            default: break
            }
            window.setFrame(frame, display: true)
        }
        controller?.rememberFloat()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }

    /// A panel that opens or stops under the pointer gets no mouseEntered.
    func syncHover() {
        guard let window else { return }
        setHovered(bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)))
    }

    private func setHovered(_ hovered: Bool) {
        guard !isCall, controls.isHidden == hovered else { return }
        controls.isHidden = !hovered
        controls.rootView = makeControls(active: hovered)
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        controller?.rememberFloat()
    }
}

// MARK: - Transition

private struct CollapseModifier: ViewModifier {
    /// The bar's height as a share of the video's: where the video rises from and returns to.
    static let collapsed: CGFloat = 0.04
    let heightScale: CGFloat

    func body(content: Content) -> some View {
        // Height only, at full width, anchored to the bottom: the video flattens down into the
        // bar's shape rather than shrinking toward a point in the middle. scaleEffect is a
        // render transform, so the web view is never re-laid out mid-animation.
        content.scaleEffect(x: 1, y: heightScale, anchor: .bottom)
    }
}

extension AnyTransition {
    /// The video collapsing into the media bar that takes its place.
    static var collapseIntoBar: AnyTransition {
        .modifier(active: CollapseModifier(heightScale: CollapseModifier.collapsed),
                  identity: CollapseModifier(heightScale: 1))
    }
}
