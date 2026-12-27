// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserImportDialog.swift
//  Nook
//
//  Created by Maciek Bagiński on 14/10/2025.
//
//

import AppKit
import NookDesign
import NookUI
import SwiftUI

struct BrowserImportDialog: View {
    @EnvironmentObject private var browserManager: BrowserManager
    let onCancel: () -> Void

    private enum Step {
        case pick, chrome, safari, working
        case finished(ImportSource, String, [ExtensionChoice])
    }

    @State private var step = Step.pick
    @State private var source = ImportSource.firstAvailable
    @State private var safariBusy = false

    var body: some View {
        DialogCard {
            ImportScroll {
                switch step {
                case .pick: picker
                case .chrome:
                    ChromeImportPanel(onBack: { step = .pick }) { step = .finished(.chrome, $0, $1) }
                case .safari:
                    // Its text is drawn for the dark first-launch backdrop.
                    VStack(spacing: NookDesign.Spacing.xl) {
                        SafariImportFlow(isLoading: $safariBusy, onBack: { step = .pick }, onComplete: offerSafariExtensions)
                    }
                    .frame(maxWidth: .infinity)
                    .environment(\.colorScheme, .dark)
                case .working:
                    ProgressView("Importing\u{2026}").frame(maxWidth: .infinity).padding(NookDesign.Spacing.xxl)
                case .finished(let source, let summary, let choices):
                    ImportFinishedPanel(source: source, summary: summary, hasExtensions: !choices.isEmpty,
                                        onDone: onCancel) { review(choices) }
                }
            }
            .padding(20)
            .frame(width: NookDesign.Size.dialogWideWidth)
        }
        .padding(.vertical, NookDesign.Spacing.lg)
        .environment(\.colorScheme, isSafari ? .dark : colorScheme)
        .environmentObject(browserManager.gradientColorManager)
    }

    @Environment(\.colorScheme) private var colorScheme
    private var isSafari: Bool { if case .safari = step { true } else { false } }

    private func offerSafariExtensions() {
        Task {
            let choices = await browserManager.extensionChoices(includingArc: false)
            if choices.isEmpty { onCancel() } else { review(choices) }
        }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xl) {
            VegaDialogHead("Import a browser", "Nothing leaves this Mac") { DialogTile(symbol: "square.and.arrow.down") }
            BrowserPicker(selection: $source)
            HStack(spacing: NookDesign.Spacing.md) {
                Button("Later", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Continue", action: start)
                    .buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction)
                    .disabled(!source.isAvailable)
            }
            .buttonStyle(.vegaDialog)
        }
    }

    private func start() {
        switch source {
        case .chrome:
            step = .chrome
        case .safari:
            // The first launch's screens: the export steps, then a choice of bookmarks and history.
            step = .safari
        case .arc:
            if browserManager.nookSettings?.didImportFromArc == true {
                let again = VegaAlert()
                again.messageText = "Import Arc again?"
                again.informativeText = "You\u{2019}ll have each space twice"
                again.addButton(withTitle: "Import")
                again.symbol = "square.and.arrow.down"
                again.addButton(withTitle: "Cancel")
                guard again.runModal() == .alertFirstButtonReturn else { return }
            }
            run(.arc) { await browserManager.importArcData() }
        case .dia:
            run(.dia) { await browserManager.importDiaData() }
        }
    }

    /// `work` returns what came in as a sentence, or nil when nothing did.
    private func run(_ source: ImportSource, _ work: @escaping @MainActor () async -> String?) {
        step = .working
        Task {
            guard let summary = await work() else {
                step = .pick
                return fail("\(source.name) has nothing to import")
            }
            let choices = source == .dia ? [] : await browserManager.extensionChoices(includingArc: source == .arc)
            step = .finished(source, summary, choices)
        }
    }

    private func fail(_ message: String) {
        let alert = VegaAlert()
        alert.messageText = "Couldn't import"
        alert.informativeText = message
        alert.runModal()
    }

    private func review(_ choices: [ExtensionChoice]) {
        let manager = browserManager
        onCancel()
        // The dialog showing now has to finish closing before the next one replaces it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            manager.dialogManager.showDialog(
                ExtensionImportDialog(
                    choices: choices,
                    preview: { await manager.extensionManager?.consentPreview(of: $0) }
                ) { chosen in
                    manager.closeDialog()
                    manager.extensionManager?.install(chosen)
                },
                closesOnBackdropClick: false
            )
        }
    }
}

struct ExtensionImportDialog: View {
    let choices: [ExtensionChoice]
    let preview: @MainActor (ExtensionOffer) async -> ExtensionConsentPreview?
    let onDone: ([ExtensionOffer]) -> Void

    @State private var selection: ExtensionSelection

    init(
        choices: [ExtensionChoice],
        preview: @escaping @MainActor (ExtensionOffer) async -> ExtensionConsentPreview?,
        onDone: @escaping ([ExtensionOffer]) -> Void
    ) {
        self.choices = choices
        self.preview = preview
        self.onDone = onDone
        _selection = State(initialValue: ExtensionSelection(choices))
    }

    var body: some View {
        DialogCard {
            VegaDialogLayout("Bring your extensions", ExtensionChoiceList.subtitle(for: choices), symbol: "puzzlepiece.extension",
                             width: NookDesign.Size.dialogWideWidth) {
                ExtensionChoiceList(choices: choices, selection: $selection, preview: preview)
            } buttons: {
                Button("Skip") { onDone([]) }.keyboardShortcut(.cancelAction)
                Button(selection.installTitle) { onDone(selection.chosen(from: choices)) }.buttonStyle(.vegaDialogMain)
            }
        }
    }
}
