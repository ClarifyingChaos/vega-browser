// Licensed under GPL-3.0. See LICENSE.
//
//  ToastView.swift
//  Nook
//
//  Unified toast container component with standardized FindBar-style styling.
//

import SwiftUI
import NookDesign

/// A reusable toast container that provides standardized visual styling.
/// Use with `.transition(.toast)` and `.animation(NookDesign.Motion.standard, value: condition)` in parent.
struct ToastView<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.trailing, NookDesign.Spacing.lg)
            .fixedSize(horizontal: true, vertical: false)
            .vegaBar()
    }
}

/// Custom toast transition matching FindBar animation exactly (opacity + blur)
extension AnyTransition {
    static var toast: AnyTransition {
        let fade = AnyTransition.modifier(
            active: ToastTransitionModifier(opacity: 0, blur: 8),
            identity: ToastTransitionModifier(opacity: 1, blur: 0)
        )
        return .asymmetric(insertion: fade.animation(NookDesign.Motion.toastIn), removal: fade.animation(NookDesign.Motion.toastOut))
    }
}

private struct ToastTransitionModifier: ViewModifier {
    let opacity: Double
    let blur: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            .blur(radius: blur)
    }
}

// MARK: - Toast Content Helpers

/// Standard icon + text toast content with the default icon styling
/// A toast's icon, in the 32 pt place a bar's controls take.
struct ToastIcon: View {
    let symbol: String

    var body: some View {
        NookSymbol(symbol, size: 16)
            .foregroundStyle(.secondary)
            .frame(width: NookDesign.Size.barControl, height: NookDesign.Size.barControl)
    }
}
