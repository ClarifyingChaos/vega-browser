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
    @Environment(\.nookSidebarPalette) private var palette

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
                    AnimatedIcon(animation, fallback: isActive ? activeImage : image, size: 20, ink: palette?.ink)
                } else {
                    Image(systemName: isActive ? activeImage : image)
                        .font(NookDesign.Font.titleLarge)
                        .foregroundStyle(.primary)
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
        .background(isActive ? NookDesign.Surface.lift : isHovering ? NookDesign.Surface.hover : .clear, in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
        .contentShape(NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
        .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
        .animation(NookDesign.Motion.standard, value: isActive)
    }
}
