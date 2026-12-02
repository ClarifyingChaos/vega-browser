// Licensed under GPL-3.0. See LICENSE.
//
//  SettingsDialog.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//

import SwiftUI
import NookUI
import NookDesign

struct SettingsDialog: DialogPresentable {
    @State private var autoSave: Bool
    @State private var notifications: Bool
    @State private var theme: String
    @State private var fontSize: Double

    let onSave: (Bool, Bool, String, Double) -> Void
    let onCancel: () -> Void

    init(
        autoSave: Bool,
        notifications: Bool,
        theme: String,
        fontSize: Double,
        onSave: @escaping (Bool, Bool, String, Double) -> Void,
        onCancel: @escaping () -> Void
    ) {
        _autoSave = State(initialValue: autoSave)
        _notifications = State(initialValue: notifications)
        _theme = State(initialValue: theme)
        _fontSize = State(initialValue: fontSize)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    func dialogHeader() -> DialogHeader {
        DialogHeader(
            icon: "gear",
            title: "Settings",
            subtitle: "Customize your Vega experience"
        )
    }

    @ViewBuilder
    func dialogContent() -> some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xxl) {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
                Text("Theme")
                    .font(NookDesign.Font.body)
                VegaPicker("Theme", selection: $theme) {
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                    Text("Auto").tag("auto")
                }
                .vegaSegmented()
            }

            VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
                Text("Font Size")
                    .font(NookDesign.Font.body)
                HStack {
                    VegaSlider("Font size", value: $fontSize, in: 12...20, step: 1)
                    Text("\(Int(fontSize))")
                        .font(NookDesign.Font.secondary)
                        .foregroundColor(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
                Toggle("Auto-save tabs", isOn: $autoSave)
                Toggle("Enable notifications", isOn: $notifications)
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
                    text: "Save Settings",
                    iconName: "checkmark",
                    variant: .primary,
                    action: {
                        onSave(autoSave, notifications, theme, fontSize)
                    }
                )
            ]
        )
    }
}
