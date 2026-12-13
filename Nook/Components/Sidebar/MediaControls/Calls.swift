// Licensed under GPL-3.0. See LICENSE.
//
//  Calls.swift
//  Nook
//
//  What counts as a call or meeting. Vega gives one no floating or docked video: it goes on in its tab.
//

import NookWeb
import WebKit

enum Calls {
    static func isMeetingSite(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return ["meet.google.com", "zoom.us", "zoom.com", "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "webex.com",
                "discord.com", "app.slack.com", "whereby.com", "meet.jit.si", "app.goto.com", "app.gather.town", "chime.aws"]
            .contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The page has the camera or microphone, or is a meeting site with something playing.
    @MainActor static func isCall(_ session: PageSession) -> Bool {
        let capturing = (session.assignedWebView ?? session.webView).map { $0.microphoneCaptureState != .none || $0.cameraCaptureState != .none } == true
        return capturing || isMeetingSite(session.url) && (session.hasPlayingAudio || session.hasPlayingVideo)
    }
}
