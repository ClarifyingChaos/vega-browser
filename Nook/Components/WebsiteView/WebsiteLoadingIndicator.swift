// Licensed under GPL-3.0. See LICENSE.
//
//  WebsiteLoadingIndicator.swift
//  Nook
//
//  Created by Maciek Bagiński on 31/07/2025.
//

import SwiftUI
import NookDesign
import NookWeb

struct WebsiteLoadingIndicator: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    
    var body: some View {
        // FORK: the loading pill is gone; loading shows as a tint in the address field. This keeps the page inset.
        HStack {
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .frame(height: NookDesign.Chrome.pageInsetTop)
    }
}
