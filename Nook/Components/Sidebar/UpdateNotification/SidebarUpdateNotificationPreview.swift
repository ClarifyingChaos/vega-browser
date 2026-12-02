// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarUpdateNotificationPreview.swift
//  Nook
//
//  Created by Jonathan Caudill on 27/09/2025.
//

import SwiftUI
import NookDesign

#Preview {
    VStack(spacing: NookDesign.Spacing.xl) {
        Text("Expanded State")
            .font(NookDesign.Font.caption)
            .foregroundColor(.secondary)

        // Expanded notification view
        HStack(spacing: NookDesign.Spacing.lg) {
            Image(systemName: "arrow.down.circle.dotted")
                .font(NookDesign.Font.title)
                .foregroundColor(.white)
                .frame(width: 32, height: 32)
                .background(Color.blue.opacity(0.8))
                .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))

            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                Text("A new version of Vega is available!")
                    .font(NookDesign.Font.label)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)

                Text("Click to restart and update")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(action: {}) {
                Text("Restart and Update")
                    .font(NookDesign.Font.secondary)
                    .foregroundColor(.white)
                    .padding(.horizontal, NookDesign.Spacing.lg)
                    .padding(.vertical, NookDesign.Spacing.sm)
                    .background(
                        NookDesign.Radius.shape(NookDesign.Tab.radius)
                            .fill(Color.white.opacity(0.2))
                    )
            }
            .buttonStyle(PlainButtonStyle())
        }
        .padding(.horizontal, NookDesign.Spacing.lg)
        .padding(.vertical, NookDesign.Spacing.md)
        .background(
            NookDesign.Radius.shape(NookDesign.Tab.radius)
                .fill(Color.blue.opacity(0.6))
        )
        .frame(width: 300)

        Text("Collapsed State")
            .font(NookDesign.Font.caption)
            .foregroundColor(.secondary)

        // Collapsed notification view
        Button(action: {}) {
            HStack(spacing: NookDesign.Spacing.md) {
                Image(systemName: "arrow.down.circle.dotted")
                    .font(NookDesign.Font.secondary)
                    .foregroundColor(.white)
                Text("Restart and Update")
                    .font(NookDesign.Font.secondary)
                    .foregroundColor(.white)
            }
            .padding(.horizontal, NookDesign.Spacing.lg)
            .padding(.vertical, NookDesign.Spacing.sm)
            .background(
                NookDesign.Radius.shape(NookDesign.Tab.radius)
                    .fill(Color.blue.opacity(0.6))
            )
        }
        .buttonStyle(PlainButtonStyle())
        .frame(width: 300)
    }
    .padding()
    .frame(width: 400, height: 300)
    .background(Color.gray.opacity(0.1))
}
