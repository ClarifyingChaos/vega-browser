// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceDeleteConfirmationDialog.swift
//  Nook
//
//  Destructive confirmation for deleting a Space.
//

import SwiftUI
import NookDesign
import NookUI

struct SpaceDeleteConfirmationDialog: DialogPresentable {
    let spaceName: String
    let tabsCount: Int
    let isLastSpace: Bool
    let onDelete: () -> Void
    let onCancel: () -> Void

    func dialogHeader() -> DialogHeader {
        DialogHeader(
            icon: "trash",
            title: "Delete Space",
            subtitle: "This action cannot be undone"
        )
    }

    @ViewBuilder
    func dialogContent() -> some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            Text(spaceName)
                .font(NookDesign.Font.title)
                .padding(.bottom, NookDesign.Spacing.xs)

            HStack(spacing: NookDesign.Spacing.md) {
                Label(tabsCount == 1 ? "1 tab" : "\(tabsCount) tabs", nookIcon: "rectangle.stack")
            }
            .font(NookDesign.Font.caption)
            .foregroundStyle(.secondary)

            Divider().opacity(0.4)

            VStack(alignment: .leading, spacing: NookDesign.Spacing.sm) {
                Label("All tabs in this space will be permanently deleted.", nookIcon: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(NookDesign.Font.caption)
                if isLastSpace {
                    Label("You cannot delete the last remaining space.", systemImage: "hand.raised.fill")
                        .foregroundStyle(NookDesign.Surface.danger)
                        .font(NookDesign.Font.caption)
                }
            }
        }
    }

    func dialogFooter() -> DialogFooter {
        DialogFooter(
            rightButtons: [
                DialogButton(
                    text: "Cancel",
                    variant: .secondary,
                    action: onCancel
                ),
                DialogButton(
                    text: "Delete Space",
                    iconName: "trash",
                    variant: isLastSpace ? .secondary : .primary,
                    isEnabled: !isLastSpace,
                    action: onDelete
                )
            ]
        )
    }
}
