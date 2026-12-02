// Licensed under GPL-3.0. See LICENSE.
//
//  FindBarView.swift
//  Nook
//
//  Created by Jonathan Caudill on 28/12/2024.
//

import SwiftUI
import NookDesign
import NookUI

struct FindBarView: View {
    @ObservedObject var findManager: FindManager
    @FocusState private var isTextFieldFocused: Bool

    private var nothingFound: Bool { findManager.matchCount == 0 && !findManager.searchText.isEmpty }
    private var matches: String {
        if findManager.matchCount > 0 { return "\(findManager.currentMatchIndex) of \(findManager.matchCount)" }
        return nothingFound ? "No matches" : ""
    }
    private var barLine: some View {
        Rectangle().fill(NookDesign.Surface.hairline).frame(width: 1, height: 16).padding(.horizontal, NookDesign.Spacing.xxs)
    }

    var body: some View {
        // Transparent background for tap-outside-to-dismiss
        ZStack {
            // Use a GeometryReader to place tap area only around the findbar
            Color.clear
                .allowsHitTesting(false)

            VStack {
                HStack {
                    Spacer()
                    HStack(spacing: NookDesign.Spacing.xs) {
                        NookSymbol("magnifyingglass", size: 14)
                            .foregroundStyle(.secondary)
                            .frame(width: NookDesign.Size.barControl, height: NookDesign.Size.barControl)

                        TextField("Find in page", text: $findManager.searchText)
                            .textFieldStyle(.plain)
                            .font(NookDesign.Font.body)
                            .frame(width: 160)
                            .focused($isTextFieldFocused)
                            .onSubmit { findManager.findNext() }
                            .onChange(of: findManager.searchText) { _, newValue in
                                findManager.search(for: newValue, in: findManager.currentSession)
                            }

                        Text(matches)
                            .font(NookDesign.Font.secondary.monospacedDigit())
                            .foregroundStyle(nothingFound ? NookDesign.Surface.danger : .secondary)
                            .padding(.horizontal, NookDesign.Spacing.sm)
                            .frame(minWidth: 72)

                        barLine
                        Button { findManager.findPrevious() } label: { AnimatedIcon("chevron-up", fallback: "chevron.up", size: 16) }
                            .accessibilityLabel("Previous Match")
                            .disabled(findManager.searchText.isEmpty)
                        Button { findManager.findNext() } label: { AnimatedIcon("chevron-down", fallback: "chevron.down", size: 16) }
                            .accessibilityLabel("Next Match")
                            .disabled(findManager.searchText.isEmpty)
                        barLine
                        Button { findManager.hideFindBar() } label: { AnimatedIcon("error", fallback: "xmark", size: 16) }
                            .accessibilityLabel("Close")
                    }
                    .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.barControl))
                    .vegaBar()
                    .padding(.trailing, NookDesign.Spacing.xl)
                }
                .padding(.top, NookDesign.Spacing.lg)

                Spacer()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        findManager.hideFindBar()
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Fade and blur out on hide
        .opacity(findManager.isFindBarVisible ? 1 : 0)
        .blur(radius: findManager.isFindBarVisible ? 0 : 8)
        .allowsHitTesting(findManager.isFindBarVisible)
        .animation(NookDesign.Motion.standard, value: findManager.isFindBarVisible)
        // Focus management
        .onChange(of: findManager.isFindBarVisible) { _, isVisible in
            if isVisible {
                DispatchQueue.main.async {
                    isTextFieldFocused = true
                }
            } else {
                isTextFieldFocused = false
            }
        }
    }
}
