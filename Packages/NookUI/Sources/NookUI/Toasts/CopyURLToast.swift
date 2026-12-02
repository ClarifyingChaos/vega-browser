// Licensed under GPL-3.0. See LICENSE.
//
//  CopyURLToast.swift
//  Nook
//
//  Created on 2025-01-XX.
//

import SwiftUI
import NookDesign
import NookWeb

public struct CopyURLToast: View {
    @Environment(BrowserWindowState.self) private var windowState: BrowserWindowState?

    private let title: String

    public init(title: String? = nil) {
        self.title = title ?? "Copied Current URL"
    }

    public var body: some View {
        ToastView {
            HStack(spacing: NookDesign.Spacing.xs) {
                ToastIcon(symbol: "link")
                Text(title).font(NookDesign.Font.body)
            }
        }
        .transition(.toast)
        .onAppear {
            // Auto-dismiss after 2 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                windowState?.isShowingCopyURLToast = false
            }
        }
        .onTapGesture {
            windowState?.isShowingCopyURLToast = false
        }
    }
}

