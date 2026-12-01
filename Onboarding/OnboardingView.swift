// Licensed under GPL-3.0. See LICENSE.
//
//  OnboardingView.swift
//  Nook
//
//  Created by Maciek Bagiński on 19/02/2026.
//

import NookDesign
import SwiftUI
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

struct OnboardingView: View {
    /// Set when setup is run again from Settings: it closes when done, and nothing about the first launch changes.
    var onDone: (() -> Void)?
    @Environment(\.nookSettings) var nookSettings
    @State private var choices = SetupChoices()
    @EnvironmentObject var browserManager: BrowserManager
    @ObservedObject private var extensionManager = ExtensionManager.shared

    @State private var currentStage: Int = 0
    @State private var selectedBrowser = ImportSource.firstAvailable
    @State private var isLoading: Bool = false
    @State private var showSafariImportFlow: Bool = false
    @State private var showChromeImport = false
    /// What Chrome brought over, while its finished card shows.
    @State private var chromeSummary: String?
    @State private var extensionChoices: [ExtensionChoice] = []
    @State private var isFindingExtensions = false

    var body: some View {
        ZStack {
            // A fixed dark backdrop: the stages draw white text. The old blur showed glass while
            // the window was key and plain white once it was not.
            NookDesign.Surface.onboardingBackdrop
                .overlay {
                    Image("noise_texture")
                        .resizable(resizingMode: .tile)
                        .opacity(NookDesign.Surface.grainOpacity)
                        .blendMode(.overlay)
                }
                .ignoresSafeArea()

            VStack {
                StageIndicator(stages: Self.stages, activeStage: currentStage)
                // Centred, and scrolling when the window is too short for the step, so no title or button is cut off.
                GeometryReader { room in
                    ScrollView {
                        stageView
                            .transition(.slideAndBlur)
                            .frame(maxWidth: .infinity, minHeight: room.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                if !showsOwnButtons {
                    StageFooter(
                        currentStage: currentStage,
                        totalStages: Self.stages,
                        isLoading: isLoading,
                        canGoBack: !isInstallingExtensions,
                        lastTitle: onDone == nil ? "Start browsing" : "Done",
                        onContinue: advance,
                        onBack: goBack,
                        onSkip: skipImport,
                        onSkipStep: Self.choiceStages.contains(currentStage) ? { move(to: currentStage + 1) } : nil
                    )
                }
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
        // Setup keeps its own blue, whatever space it is opened from.
        .tint(NookDesign.Surface.onboardingAccent)
        .environment(\.vegaSpaceAccent, NookDesign.Surface.onboardingAccent)
        .environment(\.vegaGround, nil)
        .onAppear(perform: readChoices)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.return) {
            if !isLoading && !showsOwnButtons {
                advance()
                return .handled
            }
            return .ignored
        }
    }

    private var showsOwnButtons: Bool {
        showSafariImportFlow || showChromeImport || currentStage == 3
    }

    private var isInstallingExtensions: Bool {
        extensionManager.listInstallProgress.map { !$0.isDone } ?? false
    }

    @ViewBuilder
    private var stageView: some View {
        if showChromeImport {
            DialogCard {
                ImportScroll {
                    if let chromeSummary {
                        ImportFinishedPanel(source: .chrome, summary: chromeSummary, hasExtensions: !extensionChoices.isEmpty,
                                            onDone: { closeChromeImport(review: false) }, onReview: { closeChromeImport(review: true) })
                    } else {
                        ChromeImportPanel(onBack: { withAnimation(.easeInOut(duration: 0.25)) { showChromeImport = false } }) { summary, choices in
                            extensionChoices = choices
                            chromeSummary = summary
                        }
                    }
                }
            }
            .environmentObject(browserManager.gradientColorManager)
        } else if showSafariImportFlow {
            SafariImportFlow(
                isLoading: $isLoading,
                onBack: {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        showSafariImportFlow = false
                    }
                },
                onComplete: {
                    showExtensions(includingArc: false)
                }
            )
        } else {
            switch currentStage {
            case 0: HelloStage()
            case 1: AccountStage()
            case 2: ImportStage(selectedBrowser: $selectedBrowser)
            case 3: ExtensionsStage(
                choices: extensionChoices,
                preview: { await extensionManager.consentPreview(of: $0) },
                onDone: finishExtensions
            )
            case 4: SpaceStage(choices: $choices)
            case 5: PrivacyStage(choices: $choices,
                                 linksOnlyIncognito: onDone != nil && nookSettings.removeTrackingFromLinks == .privateWindows)
            case 6: FavoritesStage(choices: $choices)
            case 7: DefaultBrowserStage()
            case 8: FinalStage(extensionManager: extensionManager)
            default: EmptyView()
            }
        }
    }

    /// Welcome, sign-in, import, extensions, space, privacy, favorites, default browser, done.
    private static let stages = 9
    private static let choiceStages = 4...7

    private func move(to stage: Int) {
        withAnimation(.easeInOut(duration: 0.25)) { currentStage = stage }
    }

    /// The steps start from what is set now. A first launch offers the protections on.
    private func readChoices() {
        let tabs = browserManager.tabs
        let active = browserManager.windowRegistry?.activeWindow
        let space = (active?.isIncognito == false ? active?.spaceID : nil).flatMap { tabs.space($0) } ?? tabs.orderedSpaces.first
        choices.spaceID = space?.id
        choices.name = space?.name ?? ""
        choices.icon = space.map { SpaceIcon.isDot($0.icon) ? "" : $0.icon } ?? ""
        choices.accentHex = space?.accentHex ?? ""
        choices.appearance = nookSettings.appearanceMode
        choices.iconsOnly = nookSettings.sidebarIconsOnly
        choices.glass = nookSettings.chromeGlass
        choices.engine = nookSettings.searchEngineId
        if onDone != nil {
            choices.blockAds = nookSettings.adBlockerEnabled
            choices.blockPopups = nookSettings.blockScriptedPopups
            choices.cleanLinks = nookSettings.removeTrackingFromLinks != .off
        }
    }

    /// Continue on a choice step: what it shows takes effect.
    private func apply(_ stage: Int) {
        let tabs = browserManager.tabs
        switch stage {
        case 4:
            if let id = choices.spaceID, let space = tabs.space(id) {
                let name = choices.name.trimmingCharacters(in: .whitespacesAndNewlines)
                // The dot keeps the value the space already has for it.
                let icon = choices.icon.isEmpty && SpaceIcon.isDot(space.icon) ? space.icon : choices.icon
                tabs.updateSpace(id, name: name.isEmpty ? nil : name, icon: icon, accentHex: choices.accentHex)
            }
            nookSettings.appearanceMode = choices.appearance
            nookSettings.sidebarIconsOnly = choices.iconsOnly
            nookSettings.chromeGlass = choices.glass
        case 5:
            if nookSettings.adBlockerEnabled != choices.blockAds { nookSettings.adBlockerEnabled = choices.blockAds }
            nookSettings.blockScriptedPopups = choices.blockPopups
            // A first launch's switch means every window. Run again, "incognito windows only" stands while it stays on.
            if !choices.cleanLinks {
                nookSettings.removeTrackingFromLinks = .off
            } else if onDone == nil || nookSettings.removeTrackingFromLinks == .off {
                nookSettings.removeTrackingFromLinks = .allWindows
            }
            nookSettings.searchEngineId = choices.engine
        case 6:
            guard let id = choices.spaceID else { return }
            let present = Set(tabs.favorites(of: id).compactMap { $0.url?.host() })
            let added: [NewItem] = SetupFavorite.all.compactMap { favorite in
                guard choices.favorites.contains(favorite.id), let url = URL(string: favorite.address),
                      !present.contains(url.host() ?? "") else { return nil }
                return .tab(url: url, title: favorite.id, customTitle: nil)
            }
            if !added.isEmpty { _ = tabs.importItems(added, in: .favorites(spaceID: id)) }
        case 7:
            browserManager.setAsDefaultBrowser()
        default:
            break
        }
    }

    private func advance() {
        guard currentStage < Self.stages, !isFindingExtensions else { return }
        if currentStage == Self.stages - 1 {
            if let onDone { return onDone() }
            nookSettings.didFinishOnboarding = true
            // FORK: then a short tour of what Vega can do.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [browserManager] in browserManager.showFeatureTour() }
            return
        }
        if Self.choiceStages.contains(currentStage) { apply(currentStage) }

        if currentStage == 2 && selectedBrowser == .chrome {
            withAnimation(.easeInOut(duration: 0.25)) {
                chromeSummary = nil
                showChromeImport = true
            }
        } else if currentStage == 2 && selectedBrowser == .safari {
            withAnimation(.easeInOut(duration: 0.25)) {
                showSafariImportFlow = true
            }
        } else if currentStage == 2 {
            withAnimation(.easeInOut(duration: 0.25)) {
                isLoading = true
            }
            performImport {
                showExtensions(includingArc: selectedBrowser == .arc)
            }
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                currentStage += 1
            }
        }
    }

    private func performImport(completion: @escaping () -> Void) {
        let browser = selectedBrowser
        Task {
            let summary: String? = switch browser {
            case .arc: await browserManager.importArcData()
            case .dia: await browserManager.importDiaData()
            default: ""
            }
            await MainActor.run {
                // The menu's import says this; the first launch moved on as if it had worked.
                if summary == nil {
                    SystemAlert.present(SystemAlert.make("Couldn't import", "Vega didn't find anything to import from \(browser.name).",
                                                         style: .warning, buttons: ["OK"])) { _ in }
                }
                completion()
            }
        }
    }

    private func closeChromeImport(review: Bool) {
        withAnimation(.easeInOut(duration: 0.25)) {
            showChromeImport = false
            currentStage = review ? 3 : 4
        }
    }

    /// Skip moves past the sign-in step, or from the import step on to the extensions.
    private func skipImport() {
        guard !isFindingExtensions else { return }
        if currentStage == 2 {
            showExtensions(includingArc: false)
        } else {
            withAnimation(.easeInOut(duration: 0.25)) { currentStage += 1 }
        }
    }

    private func showExtensions(includingArc: Bool) {
        isFindingExtensions = true
        Task {
            let choices = await browserManager.extensionChoices(includingArc: includingArc)
            isFindingExtensions = false
            withAnimation(.easeInOut(duration: 0.25)) {
                showSafariImportFlow = false
                isLoading = false
                extensionChoices = choices
                currentStage = choices.isEmpty ? 4 : 3
            }
        }
    }

    private func finishExtensions(_ chosen: [ExtensionOffer]) {
        guard currentStage == 3 else { return }
        extensionManager.install(chosen)
        withAnimation(.easeInOut(duration: 0.25)) {
            currentStage = 4
        }
    }

    private func goBack() {
        guard currentStage > 0 else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            currentStage = currentStage == 4 ? 2 : currentStage - 1
        }
    }

}
