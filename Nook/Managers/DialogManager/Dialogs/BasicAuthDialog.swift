// Licensed under GPL-3.0. See LICENSE.
//
//  BasicAuthDialog.swift
//  Nook
//
//  Created by Jonathan Caudill on 2025-09-06.
//

import SwiftUI
import NookDesign
import Observation
import NookUI

@Observable
final class BasicAuthDialogModel {
    var username: String
    var password: String
    var rememberCredential: Bool
    /// `scheme://host:port` of whoever is asking.
    let origin: String
    /// Text chosen by the server; shown labelled as such, never as the site's identity.
    let realm: String
    let isProxy: Bool
    /// The password would cross the network in cleartext.
    let isInsecure: Bool
    /// False where nothing is saved: private windows and proxies.
    let canRemember: Bool

    init(
        origin: String,
        realm: String = "",
        isProxy: Bool = false,
        isInsecure: Bool = false,
        canRemember: Bool = true,
        username: String = "",
        password: String = "",
        rememberCredential: Bool = false
    ) {
        self.origin = origin
        self.realm = realm
        self.isProxy = isProxy
        self.isInsecure = isInsecure
        self.canRemember = canRemember
        self.username = username
        self.password = password
        self.rememberCredential = rememberCredential
    }
}

struct BasicAuthDialog: View {
    @Bindable var model: BasicAuthDialogModel
    let onSubmit: (String, String, Bool) -> Void
    let onCancel: () -> Void

    init(
        model: BasicAuthDialogModel,
        onSubmit: @escaping (String, String, Bool) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.model = model
        self.onSubmit = onSubmit
        self.onCancel = onCancel
    }

    var body: some View {
        DialogCard {
            // The whole origin, so a page cannot pass a server off as another; a proxy says so.
            VegaDialogLayout("Sign in", (model.isProxy ? "Proxy " : "") + model.origin, symbol: "key") {
                if !model.realm.isEmpty || model.isInsecure {
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.sm) {
                        if !model.realm.isEmpty {
                            // verbatim: the realm must not be parsed as Markdown (links).
                            Text(verbatim: "The site says: \u{201C}\(model.realm)\u{201D}").foregroundStyle(.secondary)
                        }
                        if model.isInsecure {
                            Label("Your password is sent unencrypted", nookIcon: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                    .font(NookDesign.Font.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                TextField("User name", text: $model.username)
                SecureField("Password", text: $model.password)
                if model.canRemember { Toggle("Remember", isOn: $model.rememberCredential).toggleStyle(.vegaCheckbox) }
            } buttons: {
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Sign In") { onSubmit(model.username, model.password, model.rememberCredential) }
                    .buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction)
                    .disabled(model.username.isEmpty || model.password.isEmpty)
            }
        }
    }
}
