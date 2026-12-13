// Licensed under GPL-3.0. See LICENSE.
//
//  SavePasswordBar.swift
//  Nook
//
//  FORK: "Save password?" above the sidebar's media controls, like the Cast bar. Shown on the tab
//  where the login happened until the person answers, or after two minutes.
//

import NookDesign
import NookUI
import NookWeb
import SwiftUI

struct SavePasswordBar: View {
    @Environment(\.nookBareCard) private var isBare
    @Environment(BrowserWindowState.self) private var windowState
    @State private var prompter = PasswordPrompter.shared
    @State private var never = false

    var body: some View {
        if let pending = prompter.pending, pending.itemID == windowState.selectedItemID {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
                HStack(alignment: .top, spacing: 10) {
                    DialogTile(symbol: "key.fill")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(pending.isUpdate ? "Update password?" : "Save password?").font(NookDesign.Font.title)
                        Text("Vega can fill it in next time.").font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                    }
                }

                // What it is about: the site and the user name, so it can be told at a glance.
                VStack(alignment: .leading, spacing: 1) {
                    Text(pending.host)
                        .font(NookDesign.Font.body)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(pending.username.isEmpty ? (pending.isUpdate ? "Replaces the saved password" : "No user name") : pending.username)
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .padding(NookDesign.Spacing.xs)
                .background(NookDesign.Surface.bright, in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))

                if !pending.isUpdate {
                    Toggle("Never for this site", isOn: $never).toggleStyle(.vegaCheckbox).font(NookDesign.Font.secondary)
                }

                HStack(spacing: NookDesign.Spacing.md) {
                    Spacer(minLength: 0)
                    // Never is kept when the question is put away, and nothing can be saved with it.
                    Button(never ? "Done" : "Not Now") { never ? prompter.neverSavePending() : prompter.dismiss() }
                        .buttonStyle(.vega)
                    Button(pending.isUpdate ? "Update" : "Save") { prompter.savePending() }
                        .buttonStyle(.vegaProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(never)
                }
            }
            .foregroundStyle(Color.primary)
            .padding(NookDesign.Spacing.lg)
            .onChange(of: pending.host) { never = false }
            .sidebarBoxSurface(in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius), bare: isBare)
            .padding(.horizontal, NookDesign.Spacing.sidebarInset)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .accessibilityElement(children: .contain)
        }
    }
}
