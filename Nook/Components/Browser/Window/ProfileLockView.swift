// Licensed under GPL-3.0. See LICENSE.
//
//  ProfileLockView.swift
//  Nook
//
//  FORK: what a locked profile's window shows in place of its pages and sidebar.
//

import NookDesign
import NookSettings
import NookUI
import NookWeb
import SwiftUI

struct ProfileLockView: View {
    let profileID: UUID
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var settings
    @State private var password = ""
    @State private var message = ""
    @State private var checking = false
    @State private var wait = 0
    @FocusState private var focused: Bool

    private var name: String { tabs.profiles.first { $0.id == profileID }?.name ?? "" }

    var body: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            ProfileAvatarView(id: profileID, size: 64)
            Text(name).font(NookDesign.Font.ui(15, .semibold))
            SecureField("Password", text: $password)
                .textFieldStyle(.vega)
                .frame(width: 260)
                .focused($focused)
                .disabled(wait > 0)
                .onSubmit(unlock)
            Text(wait > 0 ? "Too many tries. Wait \(wait) seconds." : message)
                .font(NookDesign.Font.secondary)
                .foregroundStyle(.secondary)
                .frame(height: 16)
            Button("Unlock", action: unlock)
                .buttonStyle(.vegaProminent)
                .disabled(password.isEmpty || checking || wait > 0)
            Button("Forgot password?", action: forgot)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { NookDesign.Surface.page.backgroundDraggable() }
        .windowButtons(settings.windowButtonStyle, stacked: false, onRight: false)
        .ignoresSafeArea()
        .onAppear {
            wait = ProfileLock.shared.waiting(profileID)
            // After the window's own first focus.
            DispatchQueue.main.async { focused = true }
        }
        .task(id: wait > 0) {
            while wait > 0, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                wait = ProfileLock.shared.waiting(profileID)
            }
        }
    }

    private func unlock() {
        guard !password.isEmpty, !checking, wait == 0 else { return }
        checking = true
        let typed = password
        password = ""
        Task {
            switch await ProfileLock.shared.unlock(profileID, password: typed) {
            case .ok: break
            case .wrong: message = "Wrong password"
            case .wait(let seconds): message = ""; wait = seconds
            }
            checking = false
            focused = true
        }
    }

    private func forgot() {
        Task {
            if !(await ProfileLock.shared.removeForgotten(profileID, name: name)) { message = "The password was not removed" }
        }
    }
}
