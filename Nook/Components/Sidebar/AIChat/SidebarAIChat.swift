// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarAIChat.swift
//  Nook
//
//  AI chat panel for sidebar — view-only layer delegating to AIService
//

import SwiftUI
import AppKit
import NookDesign
import NookWeb
import NookUI
import NookSettings

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let role: Role
    let content: String
    let timestamp: Date
    var citations: [URLCitation] = []
    var usedWebSearch: Bool = false

    enum Role {
        case user
        case assistant
    }
}

struct URLCitation: Identifiable, Equatable, Codable {
    var id = UUID()
    let url: String
    let title: String?
    let content: String?
    let startIndex: Int
    let endIndex: Int

    var displayTitle: String {
        title ?? url
    }

    var domain: String {
        if let urlObj = URL(string: url),
           let host = urlObj.host {
            return host.replacingOccurrences(of: "www.", with: "")
        }
        return url
    }
}

struct SidebarAIChat: View {
    @Environment(BrowserWindowState.self) private var windowState
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(\.nookSettings) var nookSettings
    @Environment(AIService.self) var aiService
    @Environment(AIConfigService.self) var configService

    @State private var messageText: String = ""
    @State private var showAddModelPopover: Bool = false
    @State private var showModelMenu: Bool = false
    @State private var modelFilter: String = ""
    @State private var checkingModel = false
    @State private var modelError: String?
    @State private var newModelId: String = ""
    @FocusState private var isTextFieldFocused: Bool

    private let streamingBubbleID = "streaming"

    var body: some View {
        VStack(spacing: 0) {
            // Messages area
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: NookDesign.Spacing.lg) {
                        if !aiService.hasApiKey {
                            apiKeyRequiredView
                        } else if aiService.messages.isEmpty {
                            emptyStateView
                        } else {
                            ForEach(aiService.messages) { message in
                                MessageBubble(message: message)
                                    .id(message.id)
                            }
                        }

                        if aiService.isLoading {
                            if aiService.streamingText.isEmpty {
                                loadingView
                            } else {
                                MessageBubble(message: ChatMessage(role: .assistant, content: aiService.streamingText, timestamp: .now))
                                    .id(streamingBubbleID)
                            }
                        }
                    }
                    .padding(.horizontal, NookDesign.Spacing.xl)
                    .padding(.vertical, NookDesign.Spacing.md)
                }
                .onChange(of: aiService.streamingText) {
                    proxy.scrollTo(streamingBubbleID, anchor: .bottom)
                }
                .onChange(of: aiService.messages.count) { _, _ in
                    if let last = aiService.messages.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: .black.opacity(0.2), location: 0.4), .init(color: .black, location: 1.0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 60)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(0.2)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 90)
                }.ignoresSafeArea()
            }
        }
        .safeAreaInset(edge: .top, content: {
            headerView
        })
        .safeAreaInset(edge: .bottom) {
            inputAreaView
        }
        .safeAreaPadding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: windowState.agentDraft, initial: true) { takeAgentDraft() }
        .onAppear {
            isTextFieldFocused = true

            if configService.activeProviderType == .ollama {
                Task { await configService.fetchOllamaModels() }
            }
        }
        .onChange(of: configService.config.activeProviderId) { _, _ in
            if configService.activeProviderType == .ollama {
                Task { await configService.fetchOllamaModels() }
            }
        }
    }

    // MARK: - Header

    private var headerView: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                NookSymbol("sparkle", size: 14)
                    .frame(width: 28, height: 28)
                    .background(NookDesign.Surface.lift, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    Text("Ask Vega")
                        .font(NookDesign.Font.title)
                        .foregroundStyle(.primary)
                    // One quiet line: the page this chat is about, then where its text goes.
                    if let host = pageHost {
                        HStack(spacing: NookDesign.Spacing.sm) {
                            Text(host)
                                .font(NookDesign.Font.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if let status = sharingStatus {
                                HStack(spacing: NookDesign.Spacing.xxs) {
                                    Image(systemName: status.symbol).font(.system(size: 9, weight: .semibold))
                                    Text(status.label).font(NookDesign.Font.caption).lineLimit(1)
                                }
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, NookDesign.Spacing.sm)
                                .padding(.vertical, NookDesign.Spacing.xxs)
                                .background(Color.primary.opacity(0.08), in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                                .fixedSize()
                                .vegaHelp(status.detail)
                            }
                        }
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: NookDesign.Spacing.xxs) {
                    Button {
                        showClearMessagesDialog()
                    } label: {
                        AnimatedIcon("trash", fallback: "trash")
                    }
                    .disabled(aiService.messages.isEmpty)
                    .accessibilityLabel("Clear Chat")
                    .vegaHelp("Clear this chat")
                    // FORK: float the chat over the page, or dock it back as the right sidebar.
                    Button {
                        withAnimation(NookDesign.Motion.standard) { nookSettings.aiChatFloating.toggle() }
                    } label: {
                        NookSymbol(nookSettings.aiChatFloating ? "sidebar.right" : "macwindow.on.rectangle", size: 16)
                    }
                    .accessibilityLabel(nookSettings.aiChatFloating ? "Dock Chat" : "Float Chat")
                    .vegaHelp(nookSettings.aiChatFloating ? "Dock as a sidebar" : "Float over the page")
                    Button {
                        showSettings()
                    } label: {
                        AnimatedIcon("settings", fallback: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                    .vegaHelp("AI settings")
                    Button {
                        withAnimation(NookDesign.Motion.standard) {
                            windowState.isSidebarAIChatVisible = false
                        }
                    } label: {
                        AnimatedIcon("error", fallback: "xmark")
                    }
                    .accessibilityLabel("Close")
                    .vegaHelp("Close")
                }
                .nookIconButtons()
            }
            .padding(.horizontal, NookDesign.Spacing.xl)
            .padding(.vertical, NookDesign.Spacing.lg)

            // The floating card has no line under its header; the docked sidebar keeps it.
            if !nookSettings.aiChatFloating { Divider().opacity(0.5) }
        }
        // Vega's surface behind the header, extended up to the window's top edge, so replies scrolling under it stay legible.
        .background(.vegaPanel, ignoresSafeAreaEdges: .top)
    }

    /// Where the page text goes, short enough for one line; the tooltip says it in full. Only the on-device model
    /// and Ollama keep it on this Mac: a gateway such as OmniRoute runs here but forwards the page on.
    private var sharingStatus: (symbol: String, label: String, detail: String)? {
        guard !windowState.isIncognito, let provider = configService.activeProvider else { return nil }
        guard provider.sendsPageContent else { return ("eye.slash", "Not shared", "This provider is set not to receive the page.") }
        if provider.providerType == .appleIntelligence || provider.providerType == .ollama {
            return ("lock.fill", "On this Mac", "The page stays on this Mac.")
        }
        return ("arrow.up.right", provider.displayName, "The page text is sent to \(provider.displayName) to answer you.")
    }

    private var pageHost: String? {
        guard let url = browserManager.tabs.selectedSession(in: windowState)?.url,
              let host = url.host(), ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: - Input Area

    private var inputAreaView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if aiService.pendingTask == .browse {
                HStack(spacing: NookDesign.Spacing.sm) {
                    NookSymbol("globe", size: 16)
                    Text("Browsing for you").font(NookDesign.Font.caption)
                    Spacer(minLength: 0)
                    Button { aiService.pendingTask = .chat } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                        .buttonStyle(.plain).vegaHelp("Back to a normal chat")
                }
                .foregroundStyle(.secondary)
            }
            TextField("", text: $messageText, prompt: Text(aiService.pendingTask == .browse ? "What should I look up?" : "Ask about this page...").foregroundColor(.secondary), axis: .vertical)
                .textFieldStyle(.plain)
                .font(NookDesign.Font.body)
                .foregroundStyle(.primary)
                .lineLimit(2...6)
                .focused($isTextFieldFocused)
                .onSubmit { sendMessage() }

            HStack(spacing: NookDesign.Spacing.md) {
                // Dynamic model selector
                modelSelectorMenu

                // Web search toggle
                if let providerType = configService.activeProviderType,
                   providerType == .gemini || providerType == .openRouter {
                    webSearchToggle
                }

                Spacer()

                Button(action: { aiService.isLoading ? aiService.stop() : sendMessage() }) {
                    Group {
                        if aiService.isLoading {
                            Image(systemName: "stop.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        } else {
                            AnimatedIcon("send", fallback: "paperplane", size: 18, ink: canSend ? .white : .secondary)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .background(aiService.isLoading || canSend ? NookDesign.Surface.accent : Color.primary.opacity(0.16), in: NookDesign.Radius.shape(NookDesign.Radius.md))
                }
                .buttonStyle(.plain)
                .disabled(!aiService.isLoading && !canSend)
                .vegaHelp(aiService.isLoading ? "Stop" : "Send")
            }
        }
        .padding(14)
        // Solid under the composer, so replies scrolling behind it do not show through the text.
        .background(.vegaPanel, in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
        .chatSurface(radius: NookDesign.Tab.folderRadius)
        .overlay(alignment: .topLeading) {
            if showModelMenu {
                // A zero-size frame pinned at the composer's top-left corner; the card hangs from its bottom-left,
                // so it opens upward with its left edge on the pill's left edge.
                modelMenuCard
                    .padding(.leading, 14)
                    .frame(width: 0, height: 0, alignment: .bottomLeading)
                    .offset(y: -8)
                    .transition(.opacity)
            }
        }
        .zIndex(1)
        .onChange(of: isTextFieldFocused) { _, focused in if focused { showModelMenu = false } }
        .onExitCommand { showModelMenu = false }
        .padding(.horizontal, NookDesign.Spacing.lg)
    }

    private var canSend: Bool {
        !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !aiService.isLoading && aiService.hasApiKey
    }

    // MARK: - Model Selector

    private var modelSelectorMenu: some View {
        Button {
            withAnimation(NookDesign.Motion.quick) { showModelMenu.toggle() }
        } label: {
            // A pill with its own edge, so its left side lines up with the text above it.
            HStack(spacing: NookDesign.Spacing.xs) {
                Text(configService.activeModel?.displayName ?? "Add Model")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color.primary.opacity(0.09), in: NookDesign.Radius.shape(NookDesign.Tab.radius))
            .overlay(NookDesign.Radius.shape(NookDesign.Tab.radius).strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75))
            .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
        }
        .buttonStyle(.plain)
        .vegaPopover(isPresented: $showAddModelPopover, arrowEdge: .top) {
            VStack(spacing: NookDesign.Spacing.md) {
                Text("Add Model by ID")
                    .font(NookDesign.Font.secondary)
                TextField("Model ID (e.g. gpt-4o)", text: $newModelId)
                    .textFieldStyle(.vega)
                    .font(NookDesign.Font.secondary)
                    .frame(width: 240)
                // What the provider says it has, narrowed by what is typed; click one to fill the box.
                if let pid = configService.config.activeProviderId,
                   let listed = configService.fetchedModels[pid], !newModelId.isEmpty {
                    let hits = listed.filter { $0.id.lowercased().contains(newModelId.lowercased()) && $0.id != newModelId }.prefix(6)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(hits)) { m in
                            Button { newModelId = m.id } label: {
                                Text(m.id).font(NookDesign.Font.caption).lineLimit(1).truncationMode(.middle)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(width: 240)
                }
                if let modelError {
                    Text(modelError).font(NookDesign.Font.caption).foregroundStyle(NookDesign.Surface.danger).frame(width: 240, alignment: .leading)
                }
                HStack {
                    Button("Cancel") {
                        newModelId = ""
                        modelError = nil
                        showAddModelPopover = false
                    }
                    .controlSize(.small)
                    Button(checkingModel ? "Checking…" : "Add") {
                        guard !newModelId.isEmpty,
                              let providerId = configService.config.activeProviderId,
                              let provider = configService.providers.first(where: { $0.id == providerId }) else { return }
                        let id = newModelId
                        checkingModel = true
                        modelError = nil
                        Task {
                            // Only a model that answers a one-token test is added.
                            let problem = await configService.verifyModel(id, for: provider)
                            checkingModel = false
                            if let problem { modelError = "Not added: \(problem)"; return }
                            configService.addModelById(id, displayName: nil, providerId: providerId)
                            configService.setActiveModel(id)
                            newModelId = ""
                            showAddModelPopover = false
                        }
                    }
                    .controlSize(.small)
                    .disabled(newModelId.isEmpty || checkingModel || configService.config.activeProviderId == nil)
                }
            }
            .padding(NookDesign.Spacing.lg)
        }
    }


    /// The model list, opened above the composer with its left edge on the model pill (a system menu centres itself
    /// on the pill, which left the two out of line).
    private var modelMenuCard: some View {
        let close = { withAnimation(NookDesign.Motion.quick) { showModelMenu = false } }
        let active = configService.config.activeModelId
        return VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
            // FORK: every usable provider, each with its models; picking one switches the chat to that provider.
            ForEach(Array(configService.usableProviders.enumerated()), id: \.element.id) { index, provider in
                if index > 0 { Divider().padding(.vertical, NookDesign.Spacing.xs) }
                if configService.usableProviders.count > 1 {
                    Text(provider.displayName)
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, NookDesign.Spacing.md)
                        .padding(.top, index == 0 ? 2 : 0)
                }
                let saved = configService.modelsForProvider(provider.id)
                // Only models the person added, plus the local ones Ollama has installed.
                let more = (provider.providerType == .ollama ? configService.ollamaModels : [])
                    .filter { m in !saved.contains { $0.id == m.id } }
                let all = saved + more
                // A provider can list hundreds of models, so a long list gets a filter and scrolls.
                let needle = modelFilter.trimmingCharacters(in: .whitespaces).lowercased()
                let models = needle.isEmpty || all.count <= 12 ? all : all.filter { $0.displayName.lowercased().contains(needle) }
                if all.count > 12 {
                    TextField("Search \(all.count) models", text: $modelFilter)
                        .textFieldStyle(.vega)
                        .font(NookDesign.Font.secondary)
                        .padding(.horizontal, NookDesign.Spacing.sm)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                        ForEach(models.prefix(80)) { model in
                            ModelMenuRow(title: model.displayName, checked: active == model.id && configService.config.activeProviderId == provider.id) {
                                configService.addModel(model); configService.selectModel(model); close()
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)
                if all.isEmpty {
                    Text("No models yet")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, NookDesign.Spacing.md)
                        .padding(.bottom, NookDesign.Spacing.xxs)
                }
            }
            Divider().padding(.vertical, NookDesign.Spacing.xs)
            if configService.activeProviderType != .appleIntelligence {
                ModelMenuRow(title: "Add Model…", icon: "plus.circle") { close(); showAddModelPopover = true }
            }
            ModelMenuRow(title: "Manage Models…", icon: "gearshape") { close(); showSettings() }
        }
        .onAppear {
            // A custom provider's list is asked for when the menu opens, once.
            for provider in configService.usableProviders where provider.providerType == .openAICompatible && configService.fetchedModels[provider.id] == nil {
                Task { _ = await configService.fetchModels(for: provider) }
            }
        }
        .padding(NookDesign.Spacing.md)
        .frame(width: 250, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(.vegaPanel, in: NookDesign.Radius.shape(NookDesign.Tab.panelRadius))
        .overlay(NookDesign.Radius.shape(NookDesign.Tab.panelRadius).strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75))
        .nookElevation(.floating)
    }

    // MARK: - Web Search Toggle

    private var webSearchToggle: some View {
        Button(action: {
            withAnimation(NookDesign.Motion.standard) {
                var config = configService.generationConfig
                config.webSearchEnabled.toggle()
                configService.generationConfig = config
            }
        }) {
            AnimatedIcon("globe", fallback: "globe", size: 18,
                         ink: configService.generationConfig.webSearchEnabled ? NookDesign.Surface.accent : .secondary)
        }
        .buttonStyle(NookIconButtonStyle())
        .vegaHelp(configService.generationConfig.webSearchEnabled ? "Web Search On" : "Web Search Off")
    }

    // MARK: - Empty/Loading States

    private var apiKeyRequiredView: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            AnimatedIcon("key", fallback: "key", size: 40, ink: .secondary)

            Text("API Key Required")
                .font(NookDesign.Font.label)
                .foregroundStyle(.primary)

            Text("Add your API key to start chatting")
                .font(NookDesign.Font.secondary)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Add API Key") { showSettings() }
                .font(NookDesign.Font.secondary)
                .buttonStyle(RectNavButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 60)
    }

    private var emptyStateView: some View {
        VStack(spacing: NookDesign.Spacing.xxl) {
            let webSearchEnabled = configService.generationConfig.webSearchEnabled
            let supportsWebSearch = configService.activeProviderType == .openRouter || configService.activeProviderType == .gemini

            VStack(spacing: 10) {
                NookSymbol("sparkle", size: 20)
                    .frame(width: 48, height: 48)
                    .background(NookDesign.Surface.lift, in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
                Text("What can I help with?")
                    .font(NookDesign.Font.title)
                    .foregroundStyle(.primary)
                Text("Ask about this page, or anything else.")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if webSearchEnabled && supportsWebSearch {
                    Text("Web search is on")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(NookDesign.Surface.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, NookDesign.Spacing.xs)
                        .background(NookDesign.Surface.accent.opacity(0.12), in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                }
            }

            VStack(spacing: NookDesign.Spacing.xs) {
                suggestion("Summarize this page", symbol: "doc.text")
                suggestion("Key points", symbol: "list.bullet")
                suggestion("Summarize my tabs", symbol: "square.grid.2x2", task: .summarizeTabs)
                // Fills the box and waits: the next message is a request to browse, answered with a page.
                suggestion("Browse for me…", symbol: "globe") {
                    aiService.pendingTask = .browse
                    isTextFieldFocused = true
                }
            }
            .padding(NookDesign.Spacing.xs)
            .background(NookDesign.Surface.lift, in: NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
        .padding(.horizontal, NookDesign.Spacing.xs)
    }

    /// What a short starter sends, so the model gets a clear request.
    private let prompts = ["Key points": "List the key points of this page as a short bulleted list."]

    /// A starter prompt: one click sends it.
    private func suggestion(_ text: String, symbol: String, task: AIService.ChatTask = .chat, action: (() -> Void)? = nil) -> some View {
        Button {
            if let action { action(); return }
            messageText = prompts[text] ?? text
            sendMessage(task: task)
        } label: {
            HStack(spacing: 10) {
                NookSymbol(symbol, size: 16).foregroundStyle(.secondary).frame(width: 16)
                Text(text)
                    .font(NookDesign.Font.body)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                AnimatedIcon("arrow-up-right", fallback: "arrow.up.right", size: 16, ink: .secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .frame(maxWidth: .infinity)
            .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
        }
        .buttonStyle(.plain)
        .disabled(!aiService.hasApiKey || aiService.isLoading)
    }

    private var loadingView: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            ProgressView()
                .scaleEffect(0.7)
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                if let toolName = aiService.currentToolName {
                    Text("Using \(toolName)...")
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.purple.opacity(0.8))
                } else {
                    Text("Thinking...")
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.secondary)
                }
                if configService.generationConfig.webSearchEnabled && !aiService.isExecutingTools {
                    Text("Searching the web...")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NookDesign.Spacing.lg)
    }

    // MARK: - Actions

    private func sendMessage(task: AIService.ChatTask? = nil) {
        guard !messageText.isEmpty, aiService.hasApiKey else { return }
        let text = messageText
        let kind = task ?? aiService.pendingTask
        messageText = ""
        aiService.pendingTask = .chat
        aiService.startMessage(text, windowState: windowState, task: kind)
    }

    private func takeAgentDraft() {
        guard let draft = windowState.agentDraft else { return }
        windowState.agentDraft = nil
        messageText = messageText.isEmpty ? draft : messageText + "\n\n" + draft
        isTextFieldFocused = true
    }

    private func showSettings() {
        browserManager.openSettings(tab: .ai)
    }

    private func showClearMessagesDialog() {
        browserManager.dialogManager.showDialog {
            StandardDialog(
                header: {
                    DialogHeader(
                        icon: "trash.fill",
                        title: "Clear Chat History?",
                        subtitle: "This will delete all messages in this conversation"
                    )
                },
                content: {
                    EmptyView()
                },
                footer: {
                    DialogFooter(
                        rightButtons: [
                            DialogButton(
                                text: "Cancel",
                                variant: .secondary,
                                action: {
                                    browserManager.dialogManager.closeDialog()
                                }
                            ),
                            DialogButton(
                                text: "Clear",
                                iconName: "trash",
                                variant: .primary,
                                action: {
                                    withAnimation(NookDesign.Motion.standard) {
                                        aiService.clearMessages()
                                    }
                                    browserManager.dialogManager.closeDialog()
                                }
                            )
                        ]
                    )
                }
            )
        }
    }
}

// MARK: - Message Bubble

struct MessageBubble: View {
    let message: ChatMessage
    @EnvironmentObject var gradientColorManager: GradientColorManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.openURL) var openURL
    @State private var isHovered: Bool = false
    @State private var showCopied: Bool = false

    /// The person's own messages carry the space's accent; private windows keep the neutral one.
    private var accent: Color {
        windowState.isIncognito ? SpaceGradient.incognito.primaryColor : gradientColorManager.accentColor
    }

    var body: some View {
        HStack(alignment: .top, spacing: NookDesign.Spacing.md) {
            if message.role == .user {
                Spacer(minLength: 40)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: NookDesign.Spacing.xs) {
                if message.role == .assistant {
                    VStack(alignment: .leading, spacing: 0) {
                        if message.usedWebSearch {
                            HStack(spacing: NookDesign.Spacing.xs) {
                                AnimatedIcon("globe", fallback: "globe", size: 16, ink: .secondary)
                                Text("Web Search")
                                    .font(NookDesign.Font.caption)
                                if !message.citations.isEmpty {
                                    Text("• \(message.citations.count) \(message.citations.count == 1 ? "source" : "sources")")
                                        .font(NookDesign.Font.caption)
                                }
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, NookDesign.Spacing.md)
                            .padding(.vertical, NookDesign.Spacing.xs)
                            .background(.green.opacity(0.15))
                            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                            .padding(.horizontal, NookDesign.Spacing.lg)
                            .padding(.top, 10)
                            .padding(.bottom, NookDesign.Spacing.sm)
                        }

                        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
                            ForEach(Array(parseMarkdown(message.content).enumerated()), id: \.offset) { _, block in
                                block
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.horizontal, NookDesign.Spacing.lg)
                        .padding(.top, message.usedWebSearch ? 6 : 10)
                        .padding(.bottom, message.citations.isEmpty ? 10 : 6)

                        if !message.citations.isEmpty {
                            VStack(alignment: .leading, spacing: NookDesign.Spacing.sm) {
                                Divider()
                                    .padding(.horizontal, NookDesign.Spacing.lg)

                                Text("Sources")
                                    .font(NookDesign.Font.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, NookDesign.Spacing.lg)

                                VStack(spacing: NookDesign.Spacing.xs) {
                                    ForEach(message.citations) { citation in
                                        CitationView(citation: citation)
                                    }
                                }
                                .padding(.horizontal, NookDesign.Spacing.lg)
                            }
                            .padding(.bottom, 10)
                        }
                    }
                    .chatSurface(radius: NookDesign.Tab.radius)
                    // The copy button sits under the bubble, in space kept for it, so it never covers the text.
                    copyButton
                } else {
                    Text(message.content)
                        .font(NookDesign.Font.bodyRegular)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .padding(.horizontal, NookDesign.Spacing.lg)
                        .padding(.vertical, NookDesign.Spacing.md)
                        .background(NookDesign.Surface.selection, in: UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14, bottomTrailingRadius: 4, topTrailingRadius: 14, style: .continuous))
                }
            }

            if message.role == .assistant {
                Spacer(minLength: 40)
            }
        }
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovered = hovering
            }
        }
    }

    private var copyButton: some View {
        HStack {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(message.content, forType: .string)
                showCopied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { showCopied = false }
            } label: {
                HStack(spacing: NookDesign.Spacing.xs) {
                    if showCopied { Image(systemName: "checkmark").frame(width: 16, height: 16) }
                    else { AnimatedIcon("copy", fallback: "doc.on.doc", size: 16, ink: .secondary) }
                    Text(showCopied ? "Copied" : "Copy")
                }
                .font(NookDesign.Font.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, NookDesign.Spacing.md)
                .frame(height: 22)
            }
            .buttonStyle(.plain)
            .opacity(isHovered || showCopied ? 1 : 0)
            Spacer(minLength: 0)
        }
        .frame(height: 22)
    }

    private func parseMarkdown(_ content: String) -> [AnyView] {
        var views: [AnyView] = []
        let lines = content.components(separatedBy: .newlines)
        var i = 0
        var inCodeBlock = false
        var codeBlockContent: [String] = []
        var codeBlockLanguage: String = ""

        while i < lines.count {
            let line = lines[i]

            if line.hasPrefix("```") {
                if inCodeBlock {
                    let code = codeBlockContent.joined(separator: "\n")
                    views.append(AnyView(codeBlockView(code, language: codeBlockLanguage)))
                    codeBlockContent = []
                    codeBlockLanguage = ""
                    inCodeBlock = false
                } else {
                    inCodeBlock = true
                    codeBlockLanguage = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                i += 1
                continue
            }

            if inCodeBlock {
                codeBlockContent.append(line)
                i += 1
                continue
            }

            if line.hasPrefix("### ") {
                views.append(AnyView(headerView(String(line.dropFirst(4)), level: 3)))
            } else if line.hasPrefix("## ") {
                views.append(AnyView(headerView(String(line.dropFirst(3)), level: 2)))
            } else if line.hasPrefix("# ") {
                views.append(AnyView(headerView(String(line.dropFirst(2)), level: 1)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                views.append(AnyView(bulletView(String(line.dropFirst(2)))))
            } else if line.range(of: #"^\d+\.\s"#, options: .regularExpression) != nil {
                let text = line.replacingOccurrences(of: #"^\d+\.\s"#, with: "", options: .regularExpression)
                views.append(AnyView(numberedView(text)))
            } else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                views.append(AnyView(paragraphView(line)))
            }

            i += 1
        }

        return views
    }

    private func headerView(_ text: String, level: Int) -> some View {
        let fontSize: CGFloat = level == 1 ? 17 : level == 2 ? 15 : 14
        let weight: Font.Weight = level == 1 ? .bold : level == 2 ? .semibold : .medium

        return Text(parseInlineMarkdown(text))
            .font(NookDesign.Font.ui(fontSize, weight))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, NookDesign.Spacing.xxs)
    }

    private func paragraphView(_ text: String) -> some View {
        Text(parseInlineMarkdown(text))
            .font(NookDesign.Font.bodyRegular)
            .lineSpacing(4)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bulletView(_ text: String) -> some View {
        HStack(alignment: .top, spacing: NookDesign.Spacing.sm) {
            Text("•")
                .font(NookDesign.Font.body)
                .foregroundStyle(.secondary)
                .padding(.top, 1)
            Text(parseInlineMarkdown(text))
                .font(NookDesign.Font.bodyRegular)
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func numberedView(_ text: String) -> some View {
        HStack(alignment: .top, spacing: NookDesign.Spacing.sm) {
            Text("•")
                .font(NookDesign.Font.body)
                .foregroundStyle(.secondary)
                .padding(.top, 1)
            Text(parseInlineMarkdown(text))
                .font(NookDesign.Font.bodyRegular)
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func codeBlockView(_ code: String, language: String) -> some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
            if !language.isEmpty {
                Text(language)
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, NookDesign.Spacing.md)
                    .padding(.vertical, NookDesign.Spacing.xxs)
                    .background(NookDesign.Surface.fill)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
            }
            Text(code)
                .font(NookDesign.Font.secondary.monospaced())
                .foregroundStyle(.primary)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NookDesign.Surface.fillPressed)
                .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
        }
    }

    private func parseInlineMarkdown(_ text: String) -> AttributedString {
        do {
            return try AttributedString(markdown: text, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        } catch {
            return AttributedString(text)
        }
    }
}

// MARK: - Citation View

struct CitationView: View {
    let citation: URLCitation
    @Environment(\.openURL) var openURL
    @State private var isHovered = false

    var body: some View {
        Button(action: {
            if let url = URL(string: citation.url) {
                openURL(url)
            }
        }) {
            HStack(spacing: NookDesign.Spacing.sm) {
                AnimatedIcon("link", fallback: "link", size: 16, ink: .secondary)
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.tertiary)

                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    Text(citation.domain)
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(isHovered ? .primary : .secondary)
                        .lineLimit(1)

                    if let title = citation.title, !title.isEmpty {
                        Text(title)
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                AnimatedIcon("arrow-up-right", fallback: "arrow.up.forward", size: 16, ink: .secondary)
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(isHovered ? .secondary : .tertiary)
            }
            .padding(.horizontal, NookDesign.Spacing.md)
            .padding(.vertical, NookDesign.Spacing.sm)
            .background(
                NookDesign.Radius.shape(NookDesign.Radius.sm)
                    .fill(isHovered ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill)
            )
            .overlay(
                NookDesign.Radius.shape(NookDesign.Radius.sm)
                    .stroke(isHovered ? NookDesign.Surface.hairline : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovered = hovering
            }
        }
    }
}

private extension View {
    /// The chat's cards: a visible fill and a hairline edge, so the composer, starters and replies stand off the
    /// panel's tinted background instead of merging into it (the glass control surface was nearly invisible on dark).
    func chatSurface(radius: CGFloat) -> some View {
        let shape = NookDesign.Radius.shape(radius)
        return self
            .background(Color.primary.opacity(0.09), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75))
    }
}


private struct ModelMenuRow: View {
    let title: String
    var checked = false
    var icon: String? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.md) {
                Group {
                    if checked { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)) }
                    else if let icon { NookSymbol(icon, size: 16) }
                    else { Color.clear }
                }
                .frame(width: 16, height: 16)
                Text(title).font(NookDesign.Font.body).foregroundStyle(.primary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
            }
            .padding(.horizontal, NookDesign.Spacing.md)
            .frame(height: 28)
            .background(hovering ? NookDesign.Surface.hover : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
