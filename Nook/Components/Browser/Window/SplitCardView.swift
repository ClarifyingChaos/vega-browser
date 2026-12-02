// Licensed under GPL-3.0. See LICENSE.
//
//  SplitCardView.swift
//  Nook
//
//  Created by Maciek Bagiński on 09/12/2025.
//

import SwiftUI
import NookDesign

struct SplitCardView: View {
    var icon: String
    var text: String
    var isTabHovered: Bool
    var accentColor: Color = .blue
    
    private var currentTextColor: Color {
        isTabHovered ? accentColor : .primary
    }
    
    var body: some View {
        ZStack {
            VStack(spacing: NookDesign.Spacing.lg) {
                Image(systemName: icon)
                    .font(NookDesign.Font.heading)
                    .foregroundStyle(currentTextColor)
                Text(text)
                    .font(NookDesign.Font.secondary)
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(currentTextColor)
                    .frame(maxWidth: .infinity)
            }
            .opacity(0.6)
            
            NookDesign.Radius.shape(NookDesign.Tab.radius)
                .strokeBorder(currentTextColor, style: StrokeStyle(lineWidth: 2, dash: [7,10]))
                .opacity(0.3)
        }
        .frame(width: 237, height: 394)
        .padding(NookDesign.Spacing.md)
        .background(
            Color(currentTextColor)
                .opacity(0.1)
        )
        .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Tab.radius))
        .animation(NookDesign.Motion.standard, value: currentTextColor)
    }
}
