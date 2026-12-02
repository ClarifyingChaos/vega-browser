// Licensed under GPL-3.0. See LICENSE.
//
//  TabClosureToast.swift
//  Nook
//
//  Created by Jonathan Caudill on 02/10/2025.
//

import SwiftUI
import NookDesign

public struct TabClosureToast: View {
    @Environment(\.tabActions) private var actions

    private var count: Int { actions?.tabClosureToastCount ?? 0 }

    public init() {}

    public var body: some View {
        ToastView {
            HStack(spacing: NookDesign.Spacing.xs) {
                ToastIcon(symbol: "arrow.counterclockwise")
                Text("\(count) tab\(count > 1 ? "s" : "") closed").font(NookDesign.Font.body)
                Text("\u{2318}Z to undo").font(NookDesign.Font.secondary).foregroundStyle(.secondary).padding(.leading, NookDesign.Spacing.xs)
            }
        }
        .transition(.toast)
        .onAppear {
            // Auto-dismiss after 3 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                actions?.hideTabClosureToast()
            }
        }
        .onTapGesture {
            actions?.hideTabClosureToast()
        }
    }
}
