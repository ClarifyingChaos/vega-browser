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

    private var spaces: [SpaceRecord] { tabs.orderedSpaces.filter { !$0.isAgent } }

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
                            // A soft highlight under the pointer, edge to edge of the card (its rounded corners trim
                            // the first and last row). It fades in at once and out a little slower, so passing over rows
                            // does not flicker.
                            .listRowBackground(
                                Color.primary.opacity(hoveredSpace == space.id ? 0.06 : 0)
                                    .animation(reduceMotion ? nil : .easeOut(duration: hoveredSpace == space.id ? 0.1 : 0.22), value: hoveredSpace)
                            )
                    }
                    .onMove(perform: reorder)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .frame(height: CGFloat(spaces.count) * spaceRowHeight)
                .animation(rowSpring, value: spaces.map(\.id))
                // Drawn over the list, not by it: a list insets its rows, and these run the box's full width.
                .overlay(alignment: .top) {
                    ZStack(alignment: .top) {
                        ForEach(1..<max(spaces.count, 1), id: \.self) { Divider().offset(y: CGFloat($0) * spaceRowHeight) }
                    }
                    .allowsHitTesting(false)
                }
                // The list runs to the box's edges, so a row's highlight does too; each row pads its own content.
                .padding(.horizontal, -20)
                .padding(.vertical, -12)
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
                    if tabs.profiles.count > 1 { ExtensionSetPicker(profile: profile.id) }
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
                            Text("\(backup.spaceNames.count) \(backup.spaceNames.count == 1 ? "space" : "spaces") · \(backup.tabCount) tabs · \(backup.spaceNames.prefix(4).joined(separator: ", "))\(backup.spaceNames.count > 4 ? "…" : "")")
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
                    others: tabs.profiles.filter { $0.id != profile.id },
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
                    text: $newProfileName, placeholder: "Name", isPresented: $addingProfile) {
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
                    placeholder: "Name", isPresented: Binding(get: { renamingSpace != nil }, set: { if !$0 { renamingSpace = nil } })) {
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
                Text("\(count) \(count == 1 ? "space" : "spaces")")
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
        }
    }

    private func profilePicker(_ space: SpaceRecord) -> some View {
        let current = tabs.profiles.first { $0.spaceIDs.contains(space.id) }
        // A nil selection is "New Profile"; every space is always in some profile.
        return VegaPicker("Profile", selection: Binding<UUID?>(
            get: { current?.id },
            set: { move(space.id, to: $0, from: current) }
        )) {
            ForEach(tabs.profiles) { profile in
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

    private let spaceRowHeight: CGFloat = 56

    /// Rows slide with a critically damped spring (no overshoot), and stay interruptible; Reduce Motion cuts it short.
    private var rowSpring: Animation? { reduceMotion ? nil : .spring(duration: 0.34, bounce: 0) }

    @ViewBuilder
    private func row(_ space: SpaceRecord) -> some View {
        let tabCount = tabs.tabCount(inSpace: space.id)
        let hovered = hoveredSpace == space.id
        HStack(spacing: NookDesign.Spacing.md) {
            // One badge: the space's colour behind its icon (or its first letter). Click to change the icon.
            Button { showIconPickerFor = space.id } label: {
                ZStack {
                    NookDesign.Radius.shape(NookDesign.Tab.radius).fill(space.accentColor)
                    if space.icon.isEmpty {
                        Text(String(space.name.prefix(1)).uppercased())
                            .font(NookDesign.Font.ui(14, .semibold))
                            .foregroundStyle(.white)
                    } else {
                        SpaceIcon(space.icon)
                            .frame(width: 20, height: 20)
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 34, height: 34)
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
        .padding(.horizontal, 20)
        .frame(height: spaceRowHeight)
        .animation(reduceMotion ? nil : .easeOut(duration: hovered ? 0.1 : 0.22), value: hovered)
        .onHover { inside in
            if inside { hoveredSpace = space.id } else if hoveredSpace == space.id { hoveredSpace = nil }
        }
    }

    // MARK: - Data

    private func refreshStats() async {
        for summary in tabs.profiles {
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

    var body: some View {
        VStack(spacing: 0) {
            // Header: the avatar over the name and a quiet summary, centred as every dialog is.
            VStack(spacing: NookDesign.Spacing.sm) {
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
                VStack(spacing: NookDesign.Spacing.xxs) {
                    Text(name.isEmpty ? profile.name : name)
                        .font(NookDesign.Font.ui(15, .semibold))
                    Text("Profile")
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, NookDesign.Spacing.xxl)

            Form {
                Section {
                    TextField("Name", text: $name)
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
                    .padding(.vertical, NookDesign.Spacing.xxs)
                }
            }
            .formStyle(.vegaDialog)
            .padding(.horizontal, NookDesign.Spacing.xxl)

            HStack {
                if !others.isEmpty {
                    Button("Delete Profile\u{2026}", role: .destructive) { moveTo = others.first?.id; confirmingDelete = true }
                }
                Button("Done") { commit(); done() }
                    .keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: .infinity)
            .padding(NookDesign.Spacing.xl)
        }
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
            VStack(spacing: NookDesign.Spacing.lg) {
                Text("Delete \u{201C}\(profile.name)\u{201D}?").font(NookDesign.Font.label)
                Text("Its \(spaceNames.count == 1 ? "space moves" : "\(spaceNames.count) spaces move") to the profile you pick, with their tabs. Its sign-ins, cookies and history are deleted. You can't undo this.")
                    .font(NookDesign.Font.secondary).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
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
                .frame(maxWidth: .infinity)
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


/// A press shrinks the control a little at once and lets go with a spring: feedback on touch-down, not on release.
private struct PressScaleStyle: ButtonStyle {
    let spring: Animation?
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(spring, value: configuration.isPressed)
    }
}
