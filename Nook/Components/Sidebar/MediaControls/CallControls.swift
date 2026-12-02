// Licensed under GPL-3.0. See LICENSE.
//
//  CallControls.swift
//  Nook
//
//  A call in the floating or docked video: its microphone and camera, off or on, and the way out of it. WebKit turns
//  them off for any site, and tells the site; the meeting sites' own buttons are read and pressed as well, so the two agree.
//

import Combine
import Observation
import SwiftUI
import WebKit
import NookDesign
import NookUI

@MainActor
@Observable
final class CallControls {
    enum Kind: String { case microphone, camera }

    private(set) var isCall = false
    /// nil where the call has none.
    private(set) var microphoneOff: Bool?
    private(set) var cameraOff: Bool?
    /// The site's own leave button was found.
    private(set) var canLeave = false

    @ObservationIgnored private weak var webView: WKWebView?
    @ObservationIgnored private var captures: Set<AnyCancellable> = []
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var site: [String: Bool] = [:]

    /// Where the page's own buttons are looked for.
    static func isMeetingSite(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return ["meet.google.com", "zoom.us", "zoom.com", "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "webex.com",
                "discord.com", "app.slack.com", "whereby.com", "meet.jit.si", "app.goto.com", "app.gather.town", "chime.aws"]
            .contains { host == $0 || host.hasSuffix("." + $0) }
    }

    static func isCapturing(_ webView: WKWebView) -> Bool {
        webView.microphoneCaptureState != .none || webView.cameraCaptureState != .none
    }

    func watch(_ webView: WKWebView) {
        stop()
        self.webView = webView
        for change in [webView.publisher(for: \.microphoneCaptureState), webView.publisher(for: \.cameraCaptureState)] {
            change.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.settle() }.store(in: &captures)
        }
        settle()
        watching = Task { [weak self] in
            while !Task.isCancelled {
                await self?.readSite()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        watching?.cancel()
        watching = nil
        captures = []
        webView = nil
        site = [:]
        settle()
    }

    private func readSite() async {
        guard let webView, Self.isMeetingSite(webView.url) else {
            site = [:]
            return settle()
        }
        site = await ask("return __vegaCall.read();") as? [String: Bool] ?? [:]
        settle()
    }

    private func settle() {
        func off(_ state: WKMediaCaptureState?, _ kind: Kind) -> Bool? {
            let theirs = site[kind.rawValue]
            switch state {
            case .muted: return true
            case .active: return theirs ?? false
            default: return theirs
            }
        }
        let microphone = off(webView?.microphoneCaptureState, .microphone), camera = off(webView?.cameraCaptureState, .camera)
        let leave = site["leave"] == true, call = leave || webView.map(Self.isCapturing) == true
        if microphoneOff != microphone { microphoneOff = microphone }
        if cameraOff != camera { cameraOff = camera }
        if canLeave != leave { canLeave = leave }
        if isCall != call { isCall = call }
    }

    private func ask(_ body: String, _ arguments: [String: Any] = [:]) async -> Any? {
        guard let webView else { return nil }
        return try? await webView.callAsyncJavaScript(Self.script + body, arguments: arguments, in: nil, contentWorld: SidebarPiPController.world)
    }

    func toggle(_ kind: Kind) {
        guard let webView, let off = kind == .microphone ? microphoneOff : cameraOff else { return }
        Task {
            if off {
                // WebKit first, which tells the site; its own button only where that was not enough.
                if state(kind, webView) == .muted { await set(kind, .active, webView) }
                try? await Task.sleep(for: .milliseconds(400))
                await readSite()
                if site[kind.rawValue] == true { await press(kind) }
            } else {
                if site[kind.rawValue] == false { await press(kind) }
                // Whatever the site did, off means nothing is sent.
                if site[kind.rawValue] != true, state(kind, webView) == .active { await set(kind, .muted, webView) }
            }
            settle()
        }
    }

    private func press(_ kind: Kind) async {
        _ = await ask("return __vegaCall.press(kind);", ["kind": kind.rawValue])
        try? await Task.sleep(for: .milliseconds(400))
        await readSite()
    }

    private func state(_ kind: Kind, _ webView: WKWebView) -> WKMediaCaptureState {
        kind == .microphone ? webView.microphoneCaptureState : webView.cameraCaptureState
    }

    private func set(_ kind: Kind, _ state: WKMediaCaptureState, _ webView: WKWebView) async {
        if kind == .microphone { await webView.setMicrophoneCaptureState(state) } else { await webView.setCameraCaptureState(state) }
    }

    func leave() {
        Task { _ = await ask("return await __vegaCall.leave();") }
    }

    /// Finds the meeting site's own buttons by the names it gives them, in English. Another language finds none, and WebKit
    /// alone does the work. Zoom's client is a frame of its own origin.
    static let script = """
    if (!window.__vegaCall) window.__vegaCall = (() => {
        const all = (doc, out = []) => {
            out.push(...doc.querySelectorAll('button, [role=button], [role=switch], [role=menuitem]'));
            for (const f of doc.querySelectorAll('iframe')) { try { if (f.contentDocument) all(f.contentDocument, out); } catch (e) {} }
            return out;
        };
        const name = el => (el.getAttribute('aria-label') || el.title || el.textContent || '').trim().replace(/\\s+/g, ' ').slice(0, 80);
        const other = /\\b(all|everyone|participant|settings?|options?|notifications?|volume|select|device|more|speaker|sound|tab|background|effects?|layout|recording|message|someone|user)\\b/i;
        const LEAVE = /^(just )?(leave|hang ?up|disconnect)( the)?( call| meeting| huddle| room)?( \\(.*\\))?$/i;
        const find = kind => all(document).find(el => {
            const n = name(el);
            if (!n || other.test(n)) return false;
            if (kind === 'leave') return LEAVE.test(n) || el.id === 'hangup-button';
            if (kind === 'microphone') return /\\b(un)?mute\\b|\\bmic(rophone)?\\b/i.test(n) && !/\\bvideo|camera\\b/i.test(n);
            return /\\b(camera|video)\\b/i.test(n) && /\\b(turn|start|stop|enable|disable|off|on)\\b/i.test(n) && !/share|screen|call\\b/i.test(n);
        });
        // True for off; undefined where the button does not say.
        const off = el => {
            if (!el) return undefined;
            const is = el.getAttribute('data-is-muted');
            if (is) return is === 'true';
            const n = name(el);
            if (/\\bunmute\\b|\\bturn (\\w+ )*on\\b|\\bstart\\b|\\benable\\b/i.test(n)) return true;
            if (/\\bmute\\b|\\bturn (\\w+ )*off\\b|\\bstop\\b|\\bdisable\\b/i.test(n)) return false;
            return undefined;
        };
        const read = () => {
            const out = {};
            for (const kind of ['microphone', 'camera']) { const v = off(find(kind)); if (v !== undefined) out[kind] = v; }
            if (find('leave')) out.leave = true;
            return out;
        };
        const press = kind => { const el = find(kind); if (el && off(el) !== undefined) el.click(); return !!el; };
        // Some sites ask again in a menu or a box: the plain "leave" in it, never one that ends the call for everyone.
        const leave = async () => {
            const first = find('leave');
            if (!first) return false;
            const before = new Set(all(document));
            first.click();
            for (let i = 0; i < 10; i++) {
                await new Promise(r => setTimeout(r, 150));
                const next = all(document).find(el => !before.has(el) && LEAVE.test(name(el)));
                if (next) { next.click(); break; }
            }
            return true;
        };
        return { read, press, leave };
    })();
    """
}

/// The row under a call's picture, so nothing covers it: what the call needs on the left, the window on the right.
struct CallBar: View {
    let controller: SidebarPiPController
    /// Pop out when docked, back to the sidebar when afloat.
    let corner: (label: String, symbol: String, action: () -> Void)
    var size: CGFloat = NookDesign.Size.barControl
    var onButtonFrames: ([CGRect]) -> Void = { _ in }
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let call = controller.call
        HStack(spacing: NookDesign.Spacing.xxs) {
            if let off = call.microphoneOff {
                button(off ? "Unmute Microphone" : "Mute Microphone", off ? "mic.slash.fill" : "mic.fill", off: off) { call.toggle(.microphone) }
            }
            if let off = call.cameraOff {
                button(off ? "Turn Camera On" : "Turn Camera Off", off ? "video.slash.fill" : "video.fill", off: off) { call.toggle(.camera) }
            }
            if call.canLeave {
                button("Leave Call", "phone.down.fill", ink: NookDesign.Surface.danger) { call.leave() }
            }
            Spacer(minLength: 0)
            button(corner.label, corner.symbol, action: corner.action)
            button("Return to Tab", "arrow.up.forward.app") { controller.returnToTab() }
            button("Close", "xmark") { controller.close() }
        }
        .onPreferenceChange(PiPButtonFrames.self) { onButtonFrames($0) }
    }

    private func button(_ label: String, _ symbol: String, off: Bool = false, ink: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                .foregroundStyle(off ? (colorScheme == .dark ? .black : .white) : ink)
        }
        .buttonStyle(NookIconButtonStyle(size: size, radius: NookDesign.Radius.md))
        .background(NookDesign.Radius.shape(NookDesign.Radius.md).fill(off ? Color.primary : .clear))
        .vegaHelp(label)
        .accessibilityLabel(label)
        .background(GeometryReader { Color.clear.preference(key: PiPButtonFrames.self, value: [$0.frame(in: .global)]) })
    }
}
