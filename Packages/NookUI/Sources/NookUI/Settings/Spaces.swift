// Licensed under GPL-3.0. See LICENSE.
//
//  Spaces.swift
//  Nook
//
//  Spaces and profiles. A profile is the spaces sharing one login context (cookies, site data,
//  history), so its data is inspected and cleared here too.
//

import NookTabsCore
import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookWeb

private extension ProfileSummary {
    var rowKey: String { "profile-\(id.uuidString)" }
}

public struct SpacesSettingsView: View {
    @Environment(TabsController.self) private var tabs
    @Environment(\.tabActions) private var actions

    /// Data size per profile, filled in as each store answers.
    @State private var stats: [UUID: String] = [:]
    @State private var addingProfile = false
    @State private var addProfileError: String?
    @State private var newProfileName = ""
    /// The profile whose details sheet is open.
    @State private var detailsFor: UUID?
    /// The space being renamed and the name typed so far.
    @State private var renamingSpace: (id: UUID, name: String)?
    @State private var showAccentPickerFor: UUID?
    @State private var showIconPickerFor: UUID?
    /// The space row under the pointer.
    @State private var hoveredSpace: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A move that would leave its profile empty, waiting on confirmation.
    @State private var pendingMove: (space: UUID, to: UUID?, profile: String)?
    /// FORK: the daily backups, and the one waiting on "Restore?".
    @State private var backups: [TabStore.BackupSummary] = []
    @State private var restoring: TabStore.BackupSummary?
    @State private var restoreError: String?

    public init() {}

    private var spaces: [SpaceRecord] { tabs.openSpaces.filter { !$0.isAgent } }

    public var body: some View {
        Form {
            Section {
                // The Agent space keeps its look and borrows another space's data, so it has no row.
                // A grouped Form's rows can't be dragged, so the spaces sit in a List of their own inside the card: its
                // drag lifts the row under the pointer and slides the others apart, as in Dia and System Settings.
                List {
                    ForEach(spaces) { space in
                        row(space)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            // A soft highlight under the pointer, in a row's own shape. It fades in at once and out a little slower, so passing over rows
                            // does not flicker.
                            .listRowBackground(
                                NookDesign.Radius.shape(NookDesign.Tab.radius).fill(Color.primary.opacity(hoveredSpace == space.id ? 0.08 : 0))
                                    .animation(reduceMotion ? nil : (hoveredSpace == space.id ? NookDesign.Motion.fastEffects : NookDesign.Motion.defaultEffects), value: hoveredSpace)
                            )
                    }
                    .onMove(perform: reorder)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .frame(height: CGFloat(spaces.count) * spaceRowHeight)
                .animation(rowSpring, value: spaces.map(\.id))
                // A highlight is 4 from the box on every side it meets: the row's own 10 and 4 go, and 6 more of the box's top.
                .padding(.horizontal, -10)
                .padding(.top, -10)
                .padding(.bottom, -NookDesign.Spacing.xs)
                Button("New Space…", nookIcon: "plus", action: showCreateDialog)
            } header: {
                Text("Spaces")
            }

            Section {
                // A profile's id is its first space's id; keyed alike, the two rows collided and this
                // section lost its card. Profile rows get their own keys.
                ForEach(tabs.profiles, id: \.rowKey) { profile in
                    profileRow(profile)
                    // A row of its own: beside the name it squeezed the field into a column.
                    if tabs.profiles.count > 1 { ExtensionSetPicker(profile: profile.id).disabled(ProfileLock.shared.isLocked(profile.id)) }
                }
                Button("Add Profile\u{2026}", nookIcon: "plus") { newProfileName = ""; addingProfile = true }
            } header: {
                Text("Profiles")
            }

            Section {
                if backups.isEmpty {
                    Text("No backups yet. Vega saves one each day you use it.").foregroundStyle(.secondary)
                }
                ForEach(backups) { backup in
                    HStack {
                        VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                            Text(Self.title(for: backup))
                            Text(ProfileLock.shared.anyLocked ? "\(backup.tabCount) tabs" : "\(backup.spaceNames.count) \(backup.spaceNames.count == 1 ? "space" : "spaces") · \(backup.tabCount) tabs · \(backup.spaceNames.prefix(4).joined(separator: ", "))\(backup.spaceNames.count > 4 ? "…" : "")")
                                .font(NookDesign.Font.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("Restore…") { restoring = backup }
                    }
                }
            } header: {
                Text("Backups")
            } footer: {
                if let restoreError { Text(restoreError) }
            }
        }
        .formStyle(.vega)
        .task { backups = tabs.backupSummaries() }
        .nookConfirm(restoring.map { "Restore your spaces and tabs from \(Self.title(for: $0))?" } ?? "",
                     message: "Vega quits and opens again with those spaces and tabs. With Sync on, your other Macs get them too. What you have now is saved as a backup, so you can go back.",
                     confirm: "Restore and Restart Vega", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), destructive: false) {
            guard let backup = restoring else { return }
            do {
                try tabs.scheduleRestore(backup.id)
                Self.relaunch()
            } catch {
                restoreError = "Couldn't restore that backup: \(error.localizedDescription)"
            }
        }
        .task(id: tabs.profiles.map(\.id)) { await refreshStats() }
        // System Settings' pattern: the ⓘ button opens a sheet with the profile's details and actions.
        .vegaSheet(isPresented: Binding(get: { detailsFor != nil }, set: { if !$0 { detailsFor = nil } })) {
            if let id = detailsFor, let profile = tabs.profiles.first(where: { $0.id == id }) {
                ProfileDetailsSheet(
                    profile: profile,
                    spaceNames: profile.spaceIDs.compactMap { tabs.space($0)?.name },
                    dataSize: stats[profile.id],
                    rename: { tabs.renameProfile(profile.id, to: $0) },
                    clearData: { Task { await clearData(profile) } },
                    others: tabs.openProfiles.filter { $0.id != profile.id },
                    delete: { target in
                        // Its spaces join `target`; moving the last one out deletes this profile's data.
                        for space in profile.spaceIDs { tabs.setProfile(space, to: target) }
                        detailsFor = nil
                    },
                    done: { detailsFor = nil }
                )
            }
        }
        .vegaDialog("Add Profile", message: "A new profile starts with one space, signed out of every website. Or bring one from a Google account.",
                    text: $newProfileName, placeholder: "Name", symbol: "person", isPresented: $addingProfile) {
            [VegaDialogButton("Add") {
                let name = newProfileName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                // A profile is the spaces sharing one set of sign-ins, so a new one starts with its own first space,
                // and opens in its own window, as a new Chrome profile does.
                if let space = tabs.createSpace(name: name, icon: "", accentHex: tabs.orderedSpaces.last?.accentHex ?? "#0A84FF",
                                                after: tabs.orderedSpaces.last?.id, profileName: name),
                   let storeID = tabs.profiles.first(where: { $0.spaceIDs.contains(space) })?.id {
                    actions?.openWindow(forProfile: storeID)
                }
            },
             // A profile that lives in a Google account: this Mac makes the account's own, or a new one for it.
             VegaDialogButton("Sign in with Google\u{2026}") {
                let name = newProfileName.trimmingCharacters(in: .whitespaces)
                Task {
                    do {
                        let outcome = try await ProfileAdoption.addFromGoogle(tabs: tabs, name: name.isEmpty ? "New Profile" : name)
                        switch outcome {
                        case .brought(let id, _), .created(let id), .alreadyHere(let id): actions?.openWindow(forProfile: id)
                        }
                    } catch { addProfileError = error.localizedDescription }
                }
            },
             VegaDialogButton("Cancel")]
        }
        .vegaDialog("Couldn\u{2019}t Add the Profile", message: addProfileError ?? "",
                    isPresented: Binding(get: { addProfileError != nil }, set: { if !$0 { addProfileError = nil } })) {
            [VegaDialogButton("OK")]
        }
        .vegaDialog("Rename Space", text: Binding(get: { renamingSpace?.name ?? "" }, set: { renamingSpace?.name = $0 }),
                    placeholder: "Name", symbol: "pencil", isPresented: Binding(get: { renamingSpace != nil }, set: { if !$0 { renamingSpace = nil } })) {
            [VegaDialogButton("Rename") {
                if let renamingSpace, !renamingSpace.name.trimmingCharacters(in: .whitespaces).isEmpty {
                    tabs.updateSpace(renamingSpace.id, name: renamingSpace.name, icon: nil, accentHex: nil)
                }
            }, VegaDialogButton("Cancel")]
        }
        .nookConfirm("Delete the \u{201C}\(pendingMove?.profile ?? "")\u{201D} profile?",
                     message: "No other space uses it. Its logins, cookies and history will be deleted.",
                     confirm: "Move and Delete Profile",
                     isPresented: Binding(get: { pendingMove != nil }, set: { if !$0 { pendingMove = nil } })) {
            if let move = pendingMove { tabs.setProfile(move.space, to: move.to) }
        }
    }

    /// A profile as System Settings draws an account: avatar, name, a quiet summary, and ⓘ.
    private func profileRow(_ profile: ProfileSummary) -> some View {
        let count = profile.spaceIDs.count
        return HStack(spacing: NookDesign.Spacing.lg) {
            ProfileAvatarView(id: profile.id, size: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                Text(profile.name)
                    .font(NookDesign.Font.body)
                Text(ProfileLock.shared.isLocked(profile.id) ? "Locked" : "\(count) \(count == 1 ? "space" : "spaces")")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                detailsFor = profile.id
            } label: {
                NookSymbol("info.circle", size: 19)
                    .font(.system(size: 15))
            }
            .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: NookDesign.Radius.sm))
            .foregroundStyle(.secondary)
            .vegaHelp("Profile Details")
            .accessibilityLabel("Details for \(profile.name)")
            // Locked: its window asks for the password first.
            .disabled(ProfileLock.shared.isLocked(profile.id))
        }
    }

    private func profilePicker(_ space: SpaceRecord) -> some View {
        let current = tabs.profiles.first { $0.spaceIDs.contains(space.id) }
        // A nil selection is "New Profile"; every space is always in some profile.
        return VegaPicker("Profile", selection: Binding<UUID?>(
            get: { current?.id },
            set: { move(space.id, to: $0, from: current) }
        )) {
            ForEach(tabs.openProfiles) { profile in
                Text(profile.name).tag(UUID?.some(profile.id))
            }
            Divider()
            Text("New Profile").tag(UUID?.none)
        }
        .labelsHidden()
        .accessibilityLabel("Profile")
        .fixedSize()
    }

    private func move(_ spaceID: UUID, to storeID: UUID?, from current: ProfileSummary?) {
        guard storeID != current?.id else { return }
        if let current, current.spaceIDs == [spaceID] {
            pendingMove = (spaceID, storeID, current.name)
        } else {
            tabs.setProfile(spaceID, to: storeID)
        }
    }

    /// Puts the dragged space after the one now above it, so the sidebar and the space switcher follow.
    static func title(for backup: TabStore.BackupSummary) -> String {
        if backup.id.hasSuffix("-before-restore") { return "Before the restore on \(backup.id.prefix(10))" }
        if let date = backup.savedAt { return date.formatted(date: .abbreviated, time: .shortened) }
        return backup.id
    }

    /// Quits and opens this copy of Vega again once it has fully quit.
    static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.3; done; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }

    private func reorder(from source: IndexSet, to destination: Int) {
        var ids = spaces.map(\.id)
        let moved = source.map { ids[$0] }
        ids.move(fromOffsets: source, toOffset: destination)
        withAnimation(rowSpring) {
            for id in moved {
                guard let index = ids.firstIndex(of: id) else { continue }
                tabs.moveSpace(id, after: index > 0 ? ids[index - 1] : nil)
            }
        }
    }

    /// A badge of 28 with 10 all round it.
    private let spaceRowHeight: CGFloat = 48

    /// Rows slide with a critically damped spring (no overshoot), and stay interruptible; Reduce Motion cuts it short.
    private var rowSpring: Animation? { reduceMotion ? nil : NookDesign.Motion.defaultSpatial }

    @ViewBuilder
    private func row(_ space: SpaceRecord) -> some View {
        let tabCount = tabs.tabCount(inSpace: space.id)
        let hovered = hoveredSpace == space.id
        HStack(spacing: NookDesign.Spacing.md) {
            // One badge: the space's colour behind its icon (or its first letter). Click to change the icon.
            Button { showIconPickerFor = space.id } label: {
                ZStack {
                    NookDesign.Radius.shape(NookDesign.Radius.sm).fill(space.accentColor)
                    if space.icon.isEmpty {
                        Text(String(space.name.prefix(1)).uppercased())
                            .font(NookDesign.Font.ui(13, .semibold))
                            .foregroundStyle(.white)
                    } else {
                        SpaceIcon(space.icon)
                            .frame(width: 16, height: 16)
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(spring: rowSpring))
            .vegaHelp("Change Icon or Emoji…")
            .accessibilityLabel("Space icon for \(space.name)")
            .vegaPopover(isPresented: Binding(
                get: { showIconPickerFor == space.id },
                set: { if !$0 { showIconPickerFor = nil } }
            )) {
                SpaceIconPicker(icon: Binding(
                    get: { tabs.space(space.id)?.icon ?? space.icon },
                    set: { tabs.updateSpace(space.id, name: nil, icon: $0, accentHex: nil) }
                ), onSelect: { showIconPickerFor = nil })
            }

            // FORK: the name as text, renamed from the menu. A live field took focus when the page
            // opened, with its text selected, and the next keys typed anywhere replaced the name.
            Text(space.name)
                .font(NookDesign.Font.body)
                .lineLimit(1)
                .vegaPopover(isPresented: Binding(
                    get: { showAccentPickerFor == space.id },
                    set: { if !$0 { showAccentPickerFor = nil } }
                )) {
                    SpaceAccentPicker(selectedHex: Binding(
                        get: { space.accentHex },
                        set: { tabs.updateSpace(space.id, name: nil, icon: nil, accentHex: $0) }
                    ))
                    .padding(NookDesign.Spacing.lg)
                }
            Spacer(minLength: NookDesign.Spacing.md)
            // With one profile every row would say the same thing; the picker only matters once there are two.
            if tabs.profiles.count > 1 {
                profilePicker(space)
            }
            Text("\(tabCount) \(tabCount == 1 ? "tab" : "tabs")")
                .font(NookDesign.Font.secondary)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            VegaMenu {
                Button("Rename…", nookIcon: "pencil") {
                    renamingSpace = (space.id, space.name)
                }
                Button("Change Icon…", systemImage: "face.smiling") { showIconPickerFor = space.id }
                Button("Change Color…", systemImage: "paintpalette") { showAccentPickerFor = space.id }
                if let index = spaces.firstIndex(where: { $0.id == space.id }) {
                    VegaMenuDivider()
                    Button("Move Up", systemImage: "arrow.up") { reorder(from: [index], to: index - 1) }
                        .disabled(index == 0)
                    Button("Move Down", systemImage: "arrow.down") { reorder(from: [index], to: index + 2) }
                        .disabled(index == spaces.count - 1)
                }
                if spaces.count > 1 {
                    VegaMenuDivider()
                    Button("Delete Space…", nookIcon: "trash", role: .destructive) {
                        showDeleteDialog(space)
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hovered ? .primary : .secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
            }
            // A quiet "…": no circle until the pointer is on the row, and no disclosure arrow.
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("More for \(space.name)")
        }
        // 10 in all, as every other row: a List insets its rows by 8 of its own on macOS.
        .padding(.horizontal, NookDesign.Spacing.xxs)
        .frame(height: spaceRowHeight)
        .animation(reduceMotion ? nil : (hovered ? NookDesign.Motion.fastEffects : NookDesign.Motion.defaultEffects), value: hovered)
        .onHover { inside in
            if inside { hoveredSpace = space.id } else if hoveredSpace == space.id { hoveredSpace = nil }
        }
    }

    // MARK: - Data

    private func refreshStats() async {
        for summary in tabs.openProfiles {
            guard let space = summary.spaceIDs.first, let profile = tabs.profile(forSpace: space) else { continue }
            await profile.refreshDataStoreStats()
            stats[summary.id] = profile.estimatedDataSize
        }
    }

    private func clearData(_ summary: ProfileSummary) async {
        guard let space = summary.spaceIDs.first, let profile = tabs.profile(forSpace: space) else { return }
        await profile.clearAllData()
        stats[summary.id] = profile.estimatedDataSize
    }

    // MARK: - Dialogs

    private func showCreateDialog() {
        actions?.presentSpaceCreation { name, accentHex in
            tabs.createSpace(
                name: name.isEmpty ? "New Space" : name,
                icon: "",
                accentHex: accentHex,
                after: tabs.orderedSpaces.last?.id,
                sharingLoginsWith: tabs.windowRegistry.activeWindow?.spaceID ?? tabs.regularWindows.first?.spaceID
            )
        }
    }

    private func showDeleteDialog(_ space: SpaceRecord) {
        actions?.confirmSpaceDeletion(
            spaceName: space.name,
            tabCount: tabs.tabCount(inSpace: space.id),
            isLastSpace: spaces.count <= 1,
            onDelete: { tabs.deleteSpace(space.id) }
        )
    }
}

/// The ⓘ sheet for a profile, laid out like an account sheet in System Settings: an editable name,
/// what uses it, how much it stores, and the destructive action last, behind a confirmation.
private struct ProfileDetailsSheet: View {
    let profile: ProfileSummary
    let spaceNames: [String]
    let dataSize: String?
    let rename: (String) -> Void
    let clearData: () -> Void
    /// The profiles its spaces can move to when it is deleted.
    let others: [ProfileSummary]
    let delete: (UUID) -> Void
    let done: () -> Void

    @State private var name = ""
    @State private var confirmingClear = false
    @State private var confirmingDelete = false
    @State private var choosingPicture = false
    @State private var moveTo: UUID?

    @State private var settingPassword = false
    @State private var turningOff = false
    private var lock: ProfileLock { .shared }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: NookDesign.Spacing.lg) {
                // The picture is the button that changes it, as in Chrome and System Settings.
                Button { choosingPicture = true } label: {
                    ProfileAvatarView(id: profile.id, size: 48)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "pencil.circle.fill")
                                .font(.system(size: 16))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, NookDesign.Surface.accent)
                                .offset(x: 2, y: 2)
                        }
                }
                .buttonStyle(.plain)
                .vegaHelp("Change Picture")
                .accessibilityLabel("Change picture for \(profile.name)")
                #if os(macOS)
                .vegaPopover(isPresented: $choosingPicture, arrowEdge: .bottom) { ProfileAvatarPicker(id: profile.id) }
                #endif
                TextField("Name", text: $name)
                    .font(NookDesign.Font.ui(15, .semibold))
                    .textFieldStyle(.vega)
            }
            .padding([.top, .horizontal], NookDesign.Spacing.xl)

            Form {
                Section {
                    LabeledContent("Used by") {
                        Text("\(spaceNames.count) \(spaceNames.count == 1 ? "space" : "spaces")")
                            .vegaHelp(spaceNames.joined(separator: ", "))
                    }
                    // The amount under its label, and the button alone at the trailing edge.
                    HStack(spacing: NookDesign.Spacing.lg) {
                        VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                            Text("Website data")
                            Text(dataSize ?? "Checking…")
                                .font(NookDesign.Font.secondary)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: NookDesign.Spacing.lg)
                        Button("Clear…") { confirmingClear = true }
                    }
                }
                Section("Password") {
                    Toggle("Ask for a password", isOn: Binding(get: { lock.hasPassword(profile.id) }, set: {
                        if $0 { settingPassword = true } else { turningOff = true }
                    }))
                    if lock.hasPassword(profile.id) {
                        VegaPicker("Lock again", selection: Binding(get: { lock.relock(profile.id) }, set: { lock.setRelock($0, for: profile.id) })) {
                            ForEach(ProfileLock.Relock.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .vegaRow("Lock again")
                        LabeledContent("Password") { Button("Change…") { settingPassword = true } }
                    }
                }
            }
            .formStyle(.vegaDialog)
            .padding(.horizontal, NookDesign.Spacing.xl)

            HStack {
                if !others.isEmpty {
                    Button("Delete Profile\u{2026}", role: .destructive) { moveTo = others.first?.id; confirmingDelete = true }
                }
                Spacer(minLength: NookDesign.Spacing.md)
                Button("Done") { commit(); done() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(NookDesign.Spacing.xl)
        }
        .vegaSheet(isPresented: $settingPassword) { ProfilePasswordSheet(profile: profile, turningOff: false) { settingPassword = false } }
        .vegaSheet(isPresented: $turningOff) { ProfilePasswordSheet(profile: profile, turningOff: true) { turningOff = false } }
        .frame(width: 460)
        .onAppear {
            name = profile.name
            #if os(macOS)
            // A sheet focuses its first field with the text selected; leave it unfocused until clicked.
            // After the sheet has finished presenting; at once is too early and AppKit refocuses it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                for window in NSApp.windows where window.isSheet { window.makeFirstResponder(nil) }
            }
            #endif
        }
        .vegaSheet(isPresented: $confirmingDelete) {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
                Text("Delete \u{201C}\(profile.name)\u{201D}?").font(NookDesign.Font.title)
                Text("Its \(spaceNames.count == 1 ? "space moves" : "\(spaceNames.count) spaces move") to the profile you pick, with their tabs. Its sign-ins, cookies and history are deleted. You can't undo this.")
                    .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VegaPicker("Move spaces to", selection: $moveTo) {
                    ForEach(others) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                HStack {
                    Button("Cancel", role: .cancel) { confirmingDelete = false }
                        .keyboardShortcut(.defaultAction)
                    Button("Delete Profile", role: .destructive) {
                        if let moveTo { confirmingDelete = false; delete(moveTo) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(NookDesign.Spacing.xl)
            .frame(width: 400)
        }
        .nookConfirm("Clear website data for \u{201C}\(profile.name)\u{201D}?", message: "Every space in this profile is signed out of all websites. You can't undo this.",
                     confirm: "Clear Website Data", isPresented: $confirmingClear, action: clearData)
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, trimmed != profile.name { rename(trimmed) }
    }
}


/// Sets, changes or turns off a profile's password; the current one is asked for first.
private struct ProfilePasswordSheet: View {
    let profile: ProfileSummary
    let turningOff: Bool
    let done: () -> Void
    @State private var current = ""
    @State private var new = ""
    @State private var again = ""
    @State private var message = ""
    @State private var working = false

    private var hasOne: Bool { ProfileLock.shared.hasPassword(profile.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(turningOff ? "Turn Off Password" : hasOne ? "Change Password" : "Set a Password").font(NookDesign.Font.title)
            Text(turningOff ? "Anyone using this Mac account can then open \u{201C}\(profile.name)\u{201D}."
                 : "If you forget it, your Mac password can remove it. It does not encrypt files on this Mac.")
                .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, NookDesign.Spacing.xs)
            Form {
                Section {
                    if hasOne { field("Current", $current) }
                    if !turningOff {
                        field("New", $new)
                        field("New again", $again)
                    }
                }
            }
            .formStyle(.vegaDialog)
            Text(message).font(NookDesign.Font.secondary).foregroundStyle(.red).frame(height: 16).padding(.top, NookDesign.Spacing.md)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: done).keyboardShortcut(.cancelAction)
                Button(turningOff ? "Turn Off" : "Save", action: save).keyboardShortcut(.defaultAction).disabled(working)
            }
            .padding(.top, NookDesign.Spacing.md)
        }
        .padding(NookDesign.Spacing.xl)
        .frame(width: 420)
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        LabeledContent(title) { SecureField(title, text: text).labelsHidden().frame(width: 220) }
    }

    private func save() {
        guard !working else { return }
        if !turningOff {
            guard new.count >= ProfileLock.minimumLength else { message = "Use at least \(ProfileLock.minimumLength) characters"; return }
            guard new == again else { message = "The two do not match"; return }
        }
        working = true
        Task {
            defer { working = false }
            let lock = ProfileLock.shared
            if hasOne {
                switch await lock.check(current, for: profile.id) {
                case .ok: break
                case .wrong: message = "Wrong current password"; return
                case .wait(let seconds): message = "Too many tries. Wait \(seconds) seconds."; return
                }
            }
            if turningOff { lock.remove(profile.id); done(); return }
            if await lock.setPassword(new, for: profile.id) { done() } else { message = "The Keychain did not save it. Try again." }
        }
    }
}

/// A press shrinks the control a little at once and lets go with a spring: feedback on touch-down, not on release.
private struct PressScaleStyle: ButtonStyle {
    let spring: Animation?
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(spring, value: configuration.isPressed)
    }
}
