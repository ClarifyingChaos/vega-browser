// Licensed under GPL-3.0. See LICENSE.
//
//  BlockedPageView.swift
//  Nook
//
//  The card over a page the ad blocker stopped from loading. Native buttons, so a page cannot
//  press Continue for itself.
//

import NookUI
import SwiftUI
import NookWeb

struct BlockedPageView: View {
    let session: PageSession

    var body: some View {
        if let url = session.blockedURL {
            let host = url.host ?? url.absoluteString
            DialogCard {
                VegaDialogLayout("Vega blocked this page", "\(host) is on a filter list", symbol: "hand.raised") {
                } buttons: {
                    Button("Continue") { session.continueToBlockedPage() }
                    Button(session.hasCommittedPage ? "Go Back" : "Close") { session.leaveBlockedPage() }.buttonStyle(.vegaDialogMain)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
