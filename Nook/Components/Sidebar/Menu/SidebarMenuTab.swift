// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarMenuTab.swift
//  Nook
//
//  Created by Maciek Bagiński on 23/09/2025.
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

struct SidebarMenuTab: View {
    var image: String
    var activeImage: String
    var title: String
    /// useAnimations icon (Resources/UseAnimations); plays on hover. Falls back to the SF Symbols above.
    var animation: String? = nil
    var isActive: Bool = true
    let action: () -> Void
    @State private var isHovering: Bool = false
    @State private var shouldWiggle: Bool = false

    private let height: CGFloat = 80

    var body: some View {
        Button {
            action()
            shouldWiggle.toggle()
        } label: {
            label
        }
        .buttonStyle(.plain)
        .onHoverTracking { state in
            isHovering = state
        }
    }

    private var label: some View {
        VStack(spacing: NookDesign.Spacing.md) {
            Group {
                if let animation {
                    AnimatedIcon(animation, fallback: isActive ? activeImage : image, size: 28, ink: isActive ? Color.accentColor : nil)
                } else {
                    Image(systemName: isActive ? activeImage : image)
                        .font(NookDesign.Font.titleLarge)
                        .foregroundStyle(isActive ? Color.accentColor : .primary)
                        .symbolRenderingMode(.hierarchical)
                        .symbolEffect(.wiggle, value: shouldWiggle)
                        .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp.byLayer), options: .nonRepeating))
                }
            }

            Text(title)
                .font(NookDesign.Font.secondary)
                .foregroundStyle(.primary)
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        // The chosen tab takes the selected sidebar row's surface, so it takes no hover fill.
        .background(!isActive && isHovering ? NookDesign.Surface.hover : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.xl))
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.xl))
        .nookRowSelection(isActive, radius: NookDesign.Radius.xl)
        .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
        .animation(NookDesign.Motion.standard, value: isActive)
    }
}
