// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession.swift
//  Nook
//
//  One live page for one item. Holds the web view, committed URL, title, favicon, loading,
//  navigation and media state. The item itself (parent, order, home URL) lives in TabTree;
//  the session reports committed URLs and titles to its TabsController.
//

import Combine
import NookBlocker
import NookTabsCore
import NookSettings
import OSLog
import SwiftUI
import Translation
import WebKit

@MainActor
@Observable
public final class PageSession: NSObject, Identifiable {
    // MARK: - Identity

    public let itemID: UUID
    public nonisolated var id: UUID { itemID }
    @ObservationIgnored static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "PageSession")
    /// A session in a private window: ephemeral profile, never saved, no extensions.
    public let isPrivate: Bool

    @ObservationIgnored public weak var controller: TabsController?

    /// The profile whose data store this page uses.
    public var profile: Profile? {
        detachedProfile ?? controller?.profile(for: self)
    }

    // MARK: - Detached Pages

    /// Set while the page is shown outside the tab tree, in Peek or a mini window: the data store
    /// it uses and the window it belongs to. Cleared when the page becomes a tab.
    @ObservationIgnored public internal(set) var detachedProfile: Profile?
    @ObservationIgnored public weak var detachedWindow: BrowserWindowState?
    /// The tab whose page opened this popup, so a guarded one passes its guard on when the popup becomes a tab.
    @ObservationIgnored var popupOpenerID: UUID?
    /// Runs when the page calls `window.close()`, so Peek or the mini window can close.
    @ObservationIgnored public var onClose: (() -> Void)?
    /// Asked about each main-frame address before it loads. True ends the navigation there:
    /// an extension's sign-in flow stops at its redirect address, which is never loaded.
    @ObservationIgnored public var navigationInterceptor: ((URL) -> Bool)?
    public var isDetached: Bool { detachedProfile != nil }
    /// Set in the window of an installed web app: what it opens goes to the browser's tabs, not over its page.
    @ObservationIgnored public internal(set) var isWebApp = false
    /// Set while Chromium shows this page instead of WebKit.
    public internal(set) var chromium: ChromiumPage?
    /// The empty Chromium window of the site that opened this extension store page; closing either closes both.
    @ObservationIgnored public internal(set) var storeWindow: ChromiumPage?
    /// How much of Chromium's page has loaded, 0 to 1.
    public var chromiumProgress = 0.0
    public var chromiumHistory = ChromiumHistory()
    /// A background reader page for Look It Up: quiet in every way an agent page is, and it
    /// opens no popup and starts no download.
    @ObservationIgnored public internal(set) var isQuiet = false
    /// Asked before a quiet page loads an http(s) address in any frame; false stops the load.
    @ObservationIgnored var navigationGate: (@Sendable (URL) async -> Bool)?
    /// The address the gate just passed, so its second trip through the policy check goes on.
    @ObservationIgnored var gatePassedURL: URL?
    /// Rules a reader page's view gets before it loads anything: nothing on this network.
    @ObservationIgnored var readerRules: WKContentRuleList?
    /// Watches for capture after WebKit's camera or microphone prompt, to save an Allow.
    @ObservationIgnored var captureAnswerWatch: [NSKeyValueObservation] = []

    // MARK: - Page State

    /// Last committed URL (or the URL being loaded when nothing has committed yet).
    public var url: URL
    public var title: String
    public var favicon: SwiftUI.Image
    /// A page the ad blocker stopped from loading. The blocked-page card shows while it is set.
    public internal(set) var blockedURL: URL?
    /// FORK: the last address this app was asked to load (typed, or a link opened from the app), and when. A blocked
    /// page is shown as a card only for that one; an ad the page itself tried to open or redirect to is dropped quietly.
    @ObservationIgnored var lastAppLoad: (url: URL, at: Date)?
    /// A main-frame load that failed before committing. The error page shows while it is set,
    /// and the page under it neither plays nor starts playing until it goes.
    public internal(set) var loadError: PageLoadError? {
        didSet {
            guard (loadError == nil) != (oldValue == nil) else { return }
            primaryWebView?.setAllMediaPlaybackSuspended(loadError != nil, completionHandler: nil)
        }
    }
    /// Set while the error page shows when Nook starts a navigation (address bar, Back, Reload, Try
    /// Again); the next provisional start takes it. Only such a start dismisses the error page, not
    /// a load the page under it begins.
    @ObservationIgnored var nookBeganNavigation = false

    /// Called after Nook starts a navigation in one of this page's views.
    public func nookStartedNavigation() { nookBeganNavigation = loadError != nil }
    /// The site enhanced fingerprinting protection is off for until the tab leaves it.
    var enhancedFingerprintingProtectionOffHost: String?

    public enum LoadingState: Equatable {
        case idle
        case didStartProvisionalNavigation
        case didCommit
        case didFinish
        case didFail(Error)
        case didFailProvisionalNavigation(Error)

        public static func == (lhs: LoadingState, rhs: LoadingState) -> Bool {
            switch (lhs, rhs) {
            case (.idle, .idle),
                (.didStartProvisionalNavigation, .didStartProvisionalNavigation),
                (.didCommit, .didCommit),
                (.didFinish, .didFinish):
                return true
            case (.didFail, .didFail),
                (.didFailProvisionalNavigation, .didFailProvisionalNavigation):
                return lhs.description == rhs.description
            default:
                return false
            }
        }

        public var isLoading: Bool {
            switch self {
            case .idle, .didFinish, .didFail, .didFailProvisionalNavigation:
                return false
            case .didStartProvisionalNavigation, .didCommit:
                return true
            }
        }

        var description: String {
            switch self {
            case .idle:
                return "Idle"
            case .didStartProvisionalNavigation:
                return "Loading started"
            case .didCommit:
                return "Content loading"
            case .didFinish:
                return "Loading finished"
            case .didFail(let error):
                return "Loading failed: \(error.localizedDescription)"
            case .didFailProvisionalNavigation(let error):
                return "Connection failed: \(error.localizedDescription)"
            }
        }
    }

    public var loadingState: LoadingState = .idle
    public var isLoading: Bool { loadingState.isLoading }
    public var canGoBack: Bool = false
    public var canGoForward: Bool = false
    /// WebKit's own PDF viewer is showing the page, so Nook draws its controls over it.
    public var isDisplayingPDF: Bool = false
    /// A small picture of the page taken as the window left it, for the Control-Tab switcher.
    public var switcherSnapshot: PlatformImage?
    /// The link under the pointer while Shift is held, for Link Previews; nil otherwise.
    public var linkPreview: LinkPreviewTarget?
    /// Bumped whenever the PDF controls should show: a PDF loads, or the pointer moves over one.
    public private(set) var pdfControlsReveal = 0
    @ObservationIgnored private var lastPDFControlsReveal: ContinuousClock.Instant?

    /// Called on every mouse move over the page. Cheap on an ordinary page, and on a PDF it
    /// publishes at most four times a second, since each publish redraws the controls.
    public func pointerMovedOverPage() {
        guard isDisplayingPDF else { return }
        let now = ContinuousClock.now
        if let last = lastPDFControlsReveal, now - last < .milliseconds(250) { return }
        lastPDFControlsReveal = now
        pdfControlsReveal &+= 1
    }

    /// After a load: a reload keeps the controls' view, so without this they stayed hidden.
    func pdfLoadStateChanged(_ webView: WKWebView) {
        isDisplayingPDF = webView.nookIsDisplayingPDF
        if isDisplayingPDF { pdfControlsReveal &+= 1 }
    }

    // MARK: - Translation

    /// The page's text is shown translated, or a translation is under way.
    public internal(set) var isTranslated = false
    /// The reader view is showing over the page.
    public internal(set) var isReaderActive = false
    /// The detected language while the window offers to translate the page.
    public internal(set) var translationOffer: Locale.Language?
    /// Requests a view-hosted session for language downloads, or any translation on Sequoia.
    public internal(set) var translationRequest: TranslationSession.Configuration?
    @ObservationIgnored var translationSource: Locale.Language?
    @ObservationIgnored var translationGeneration = 0
    @ObservationIgnored var translationFeed: AsyncStream<[[String: Any]]>.Continuation?
    @ObservationIgnored var installedTranslation: Task<Void, Never>?

    // MARK: - Web Process Crash Tracking

    public var webProcessCrashCount: Int = 0
    public var lastWebProcessCrashDate: Date = .distantPast

    /// The last page whose text went to history search, so a re-commit does not read it again.
    @ObservationIgnored var lastTextCapture: (url: URL, at: Date)?

    // MARK: - Media State

    public var hasPlayingVideo: Bool = false
    public var hasVideoContent: Bool = false
    public var hasPiPActive: Bool = false
    public var hasPlayingAudio: Bool = false
    public var isAudioMuted: Bool = false
    /// A file was chosen or dropped into this page, which may still be sending it. Until the page is left,
    /// it is not unloaded or archived on its own.
    public var holdsChosenFiles = false
    /// FORK: the frames of this page holding writing not yet sent (Resources/unsent-text.js).
    @ObservationIgnored var framesWithUnsentText: Set<String> = []
    /// FORK: the frame whose video last played (Resources/frame-video.js), and whether it still does.
    @ObservationIgnored public private(set) var videoFrame: (id: String, info: WKFrameInfo)?
    public private(set) var isPlayingFrameVideo = false
    /// A video someone is watching: playing with sound, in the page or in one of its frames.
    public var isPlayingVideoWithSound: Bool { hasPlayingVideo && hasPlayingAudio || isPlayingFrameVideo }

    func frameVideoChanged(_ id: String, in info: WKFrameInfo, playing: Bool, pip: Bool?) {
        if playing { videoFrame = (id, info) }
        // Another frame falling silent says nothing about the one playing.
        guard videoFrame?.id == id else { return }
        isPlayingFrameVideo = playing
        if let pip { hasPiPActive = pip }
    }

    func forgetFrameVideo() {
        videoFrame = nil
        isPlayingFrameVideo = false
    }

    /// Chosen files or typed writing that unloading the page would lose.
    public var holdsUnsentWork: Bool { holdsChosenFiles || !framesWithUnsentText.isEmpty }
    public var hasAudioContent: Bool = false {
        didSet {
            if oldValue != hasAudioContent {
                if hasAudioContent {
                    startNativeAudioMonitoring()
                } else {
                    stopNativeAudioMonitoring()
                }
            }
        }
    }

    // MARK: - Chrome

    public var pageBackgroundColor: PlatformColor? = nil
    public var topBarBackgroundColor: PlatformColor? = nil
    /// What the page really paints just inside its bottom-right corner, for the scroll-bar gutter and corner. `pageBackgroundColor`
    /// is the site's theme-color, which can differ from the page (Crunchyroll's is orange on a black page).
    public var gutterColor: PlatformColor? = nil
    /// Option key state for Peek on link click.
    @ObservationIgnored public var isOptionKeyDown: Bool = false
    @ObservationIgnored public var pendingContextMenuPayload: WebContextMenuPayload?

    // MARK: - OAuth Flow State

    /// Whether this page hosts an OAuth/sign-in flow popup.
    public var isOAuthFlow: Bool = false
    /// The item whose page started this OAuth flow.
    @ObservationIgnored var oauthParentItemID: UUID?
    /// The OAuth provider host (e.g., "accounts.google.com") for tracking protection exemption.
    @ObservationIgnored var oauthProviderHost: String?

    // MARK: - Internal State

    /// Back and forward history kept across an unload, so the next view comes back with it.
    @ObservationIgnored var savedHistory: Any?
    /// The address the pop-up guard refused after a click on this page; cleared when another page loads.
    public internal(set) var blockedPopup: URL?
    /// The notice for it is open. Set as a click's window is blocked.
    public var showsPopupNotice = false
    /// How many notices this page has had: past a few, only the indicator says so, so a page cannot keep one up.
    @ObservationIgnored var popupNotices = 0
    /// The site asking to send notifications, while its question is up under the address bar.
    public internal(set) var notificationAsk: String?
    /// The page's waiting `requestPermission` calls, answered together.
    @ObservationIgnored var notificationAskReplies: [(Any?, String?) -> Void] = []
    /// Counts back and forward swipes, so a late snapshot cleanup never touches a newer swipe.
    @ObservationIgnored var navigationGestureCount = 0
    /// One-shot initial-navigation suppression for a WebKit-created popup.
    @ObservationIgnored var isPopupHost: Bool = false
    /// A tab a page opened as a new window. Unlike `isPopupHost` this lasts: it says the tab is the page's, not one
    /// the person made, so it may close when all it held was a download.
    @ObservationIgnored var openedByPage = false
    /// Set while this tab is a window a page opened blank, and names that page: where it goes is judged
    /// (see `BlankPopupRule`) until it reaches a sign-in or payment page, or you click or send a form in it.
    @ObservationIgnored var blankPopupOpener: PageSession.ID?
    /// The first address such a window was sent to.
    @ObservationIgnored var blankPopupRequested: URL?
    /// The extension whose pages this view was built to show (`scheme://host`), nil for a web view.
    @ObservationIgnored public internal(set) var viewExtensionOrigin: String?
    @ObservationIgnored private var isReplacingView = false
    /// JavaScript dialogs since the last commit, and whether the user silenced the page.
    @ObservationIgnored var jsDialogCount = 0
    @ObservationIgnored var jsDialogsSuppressed = false
    /// An open-in-another-app sheet is up, so a redirect loop cannot stack more.
    @ObservationIgnored var externalAppConfirmPending = false
    /// URL rewrites since the last commit; capped so a server redirecting back cannot loop us.
    @ObservationIgnored var navigationRewrites = 0
    /// Downloads since the last commit, the person's answer about more of them, and the answers
    /// waiting on that question. Requests made inside a click are remembered until their response.
    @ObservationIgnored var downloadsThisPage = 0
    @ObservationIgnored var moreDownloadsAllowed: Bool?
    @ObservationIgnored var downloadDecisionsWaiting: [(Bool) -> Void] = []
    @ObservationIgnored var clickedRequestURLs: [URL] = []
    /// The page's main response said `Cache-Control: no-store`, so its text stays out of history.
    @ObservationIgnored var pageAskedNotToStore = false
    /// Chromium's page is a new one, not yet in history.
    @ObservationIgnored var visitIsNew = false
    @ObservationIgnored var hasFavicon: Bool = false
    @ObservationIgnored var faviconFetchInFlight: Bool = false
    @ObservationIgnored var faviconFetchAttempts: Int = 0
    /// FORK: the site the icon on show belongs to, so a tab that moved to another site never keeps the last one's.
    @ObservationIgnored var faviconSite: String?
    /// FORK: the bitmap behind `favicon`, for rows that draw it pixel-exact. It can differ from the cached icon: a page
    /// that swaps its icon while open (an unread count) shows the new one here and nowhere on disk.
    public private(set) var liveFaviconImage: PlatformImage?
    static let maxFaviconRetries = 3

    @ObservationIgnored var lastSampledDomain: String? = nil
    @ObservationIgnored var lastTopBarDomain: String? = nil
    @ObservationIgnored var pendingThemeColorUpdate: DispatchWorkItem? = nil

    @ObservationIgnored var audioDeviceListenerProc: AudioDeviceListenerProc?
    @ObservationIgnored var audioListenerHelper: AudioListenerHelper?
    @ObservationIgnored var isMonitoringNativeAudio = false
    @ObservationIgnored var hasAddedCoreAudioListener = false
    /// AudioDeviceID the "is running somewhere" listener is currently attached to.
    /// UInt32 rather than AudioDeviceID so this file stays free of a macOS-only type.
    @ObservationIgnored var audioRunningListenerDevice: UInt32?
    @ObservationIgnored var profileAwaitCancellable: AnyCancellable?
    @ObservationIgnored var webStoreHandler: AnyObject?
    @ObservationIgnored var didNotifyOpenToExtensions: Bool = false

    @ObservationIgnored let themeColorObservedWebViews = NSHashTable<AnyObject>.weakObjects()
    @ObservationIgnored let navigationStateObservedWebViews = NSHashTable<AnyObject>.weakObjects()

    // MARK: - Web View Ownership

    var primaryWebView: WKWebView?
    /// The window that owns the primary web view; nil until a window displays the page.
    @ObservationIgnored var primaryWindowId: UUID?

    public var isUnloaded: Bool { primaryWebView == nil }

    /// Console and network log while Developer Mode is on; nil otherwise.
    public internal(set) var devCapture: DevCapture?

    /// The existing web view. Never creates one.
    public var webView: WKWebView? { primaryWebView }

    /// Ends the suspended pages WebKit keeps for instant Back and Forward, each a whole
    /// WebContent process. History stays; Back loads the page again.
    public func clearPageCache() { primaryWebView?.nookClearBackForwardCache() }

    /// The web view, created on first access.
    public var activeWebView: WKWebView {
        if primaryWebView == nil {
            setupWebView()
        }
        return primaryWebView!
    }

    /// The web view only once a window displays it, so callers never create orphan views.
    public var assignedWebView: WKWebView? {
        primaryWindowId != nil ? primaryWebView : nil
    }

    // MARK: - Init

    public init(
        itemID: UUID,
        url: URL,
        title: String,
        isPrivate: Bool,
        controller: TabsController?
    ) {
        self.itemID = itemID
        self.url = url
        self.title = title
        self.isPrivate = isPrivate
        self.controller = controller
        self.favicon = SwiftUI.Image(systemName: "globe")
        super.init()
        restoreFaviconFromCache()
    }

    deinit {
        profileAwaitCancellable?.cancel()
        themeColorObservedWebViews.removeAllObjects()
    }

    // MARK: - Web View Lifecycle

    public func loadWebViewIfNeeded() {
        if primaryWebView == nil {
            setupWebView()
        }
        ensureFaviconLoaded()
    }

    /// Makes `webView` the primary view, owned by the window that displays it first.
    public func assignWebView(_ webView: WKWebView, toWindow windowId: UUID) {
        primaryWebView = webView
        primaryWindowId = windowId
    }

    private func setupWebView() {
        let interval = BrowserPerformance.signposter.beginInterval("WebViewCreation")
        defer { BrowserPerformance.signposter.endInterval("WebViewCreation", interval) }
        let resolvedProfile = profile
        let configuration: WKWebViewConfiguration
        if let ownersConfiguration = extensionConfiguration(for: url) {
            // Handlers are keyed by name, so the view gets a controller of its own. Nook's page
            // scripts and rule lists are for web pages and stay off an extension's.
            ownersConfiguration.userContentController = WKUserContentController()
            configuration = ownersConfiguration
            viewExtensionOrigin = Self.extensionOrigin(of: url)
        } else if let resolvedProfile {
            configuration = BrowserConfiguration.shared.webViewConfiguration(
                for: resolvedProfile, base: controller?.tabEvents?.baseConfiguration(for: self))
        } else {
            // Edge case: no profile yet. Delay creating WKWebView until one resolves.
            if profileAwaitCancellable == nil {
                profileAwaitCancellable = controller?.sessionDelegate?
                    .currentProfilePublisher
                    .receive(on: RunLoop.main)
                    .sink { [weak self] value in
                        guard let self else { return }
                        if value != nil && self.primaryWebView == nil {
                            self.profileAwaitCancellable?.cancel()
                            self.profileAwaitCancellable = nil
                            self.setupWebView()
                            if self.primaryWebView != nil {
                                for (_, windowState) in self.controller?.windowRegistry.windows ?? [:] {
                                    windowState.refreshCompositor()
                                }
                            }
                        }
                    }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    self?.profileAwaitCancellable?.cancel()
                    self?.profileAwaitCancellable = nil
                }
            }
            return
        }

        // Agent pages never get the extension controller: extensions could open windows and
        // activate the app from an Agent page.
        if isAgentPage {
            configuration.webExtensionController = nil
        } else if configuration.webExtensionController == nil,
                  let extensionController = controller?.tabEvents?.nativeController(for: self) {
            configuration.webExtensionController = extensionController
        }

        // An agent page cannot take the person's screen for element full screen. Its own copy of
        // the preferences, so other pages keep full screen.
        if isAgentPage, let preferences = configuration.preferences.copy() as? WKPreferences {
            preferences.isElementFullscreenEnabled = false
            configuration.preferences = preferences
        }
        let created = controller?.webViews?.makeWebView(configuration: configuration)
        (created as? SessionWebView)?.contextMenuBridge = WebContextMenuBridge(session: self, configuration: configuration)
        primaryWebView = created

        guard let webView = primaryWebView else {
            Self.log.error("No web view created for item \(self.itemID.uuidString, privacy: .public)")
            return
        }
        (webView as? SessionWebView)?.owningSession = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        // A misnamed optional delegate method is never called and WebKit falls back silently: site camera and mic rules would not apply.
        assert(responds(to: #selector(WKUIDelegate.webView(_:requestMediaCapturePermissionFor:initiatedByFrame:type:decisionHandler:))))
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        setupThemeColorObserver(for: webView)
        setupNavigationStateObservers(for: webView)
        configure(webView)
        if isQuiet {
            // Nobody sees or hears a reader page: no sound, no playback, no request to this network.
            webView.isMuted = true
            webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
            if let readerRules { webView.configuration.userContentController.add(readerRules) }
        }

        // Inform extensions before loading so content scripts and messaging can resolve this
        // page during early document phases.
        if !didNotifyOpenToExtensions {
            controller?.tabEvents?.tabOpened(self)
            if controller?.activeWindowSession === self {
                controller?.tabEvents?.tabActivated(new: self, previous: nil)
            }
            didNotifyOpenToExtensions = true
        }
        // Consume popup suppression only after setup succeeds. WebKit drives the original
        // navigation; any replacement view must load the saved URL.
        let shouldLoadInitialURL = !isPopupHost
        isPopupHost = false
        let history = savedHistory
        savedHistory = nil
        if shouldLoadInitialURL, let history = history as? ChromiumHistory {
            load(url)
            savedHistory = history  // For `routeToChromium`, once WebKit asks about this load.
        } else if shouldLoadInitialURL, let history {
            webView.interactionState = history
            // Restoring shows the cached copy, as Back does; reload revalidates it like a fresh load.
            if webView.reload() == nil { load(url) }
        } else if shouldLoadInitialURL {
            load(url)
        }
    }

    /// `scheme://host` of an extension page's URL, nil for any other URL.
    public static func extensionOrigin(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "webkit-extension" || scheme == "safari-web-extension",
              let host = url.host?.lowercased(), !host.isEmpty
        else { return nil }
        return scheme + "://" + host
    }

    /// The configuration of the loaded extension that owns `url`. WebKit serves an extension's
    /// page only to a view built from it. Private, Agent, Peek and mini window pages get none.
    private func extensionConfiguration(for url: URL) -> WKWebViewConfiguration? {
        guard Self.extensionOrigin(of: url) != nil, !isPrivate, !isAgentPage, !isDetached else { return nil }
        return controller?.tabEvents?.nativeController(for: self)?.extensionContext(for: url)?.webViewConfiguration
    }

    /// Drops the view and loads `newURL` in a new one. Back and forward history does not carry over.
    private func replaceView(toLoad newURL: URL) {
        isReplacingView = true
        defer { isReplacingView = false }
        unload()
        savedHistory = nil
        url = newURL
        loadWebViewIfNeeded()
        controller?.refreshWindows(showing: itemID)
    }

    /// Handlers, user agent and preferences shared by primary, clone and popup views.
    /// The view's controller must belong to this view alone: handlers are keyed by name.
    public func configure(_ webView: WKWebView) {
        let controller = webView.configuration.userContentController
        for name in messageHandlerNames {
            controller.removeScriptMessageHandler(forName: name)
            controller.add(self, name: name)
        }
        controller.removeScriptMessageHandler(forName: "pipStateChange", contentWorld: Self.pipStateWorld)
        controller.add(self, contentWorld: Self.pipStateWorld, name: "pipStateChange")
        controller.removeScriptMessageHandler(forName: PopupPolicyReply.name, contentWorld: .page)
        controller.addScriptMessageHandler(PopupPolicyReply(self), contentWorld: .page, name: PopupPolicyReply.name)
        controller.removeScriptMessageHandler(forName: WebNotificationBridge.name, contentWorld: .page)
        controller.addScriptMessageHandler(WebNotificationBridge(self), contentWorld: .page, name: WebNotificationBridge.name)
        for name in Self.iconHandlerNames {
            controller.removeScriptMessageHandler(forName: name, contentWorld: Self.iconWorld)
            controller.add(self, contentWorld: Self.iconWorld, name: name)
        }
        controller.removeScriptMessageHandler(forName: Self.translateHandlerName, contentWorld: Self.translateWorld)
        controller.add(self, contentWorld: Self.translateWorld, name: Self.translateHandlerName)
        controller.removeScriptMessageHandler(forName: Self.readerHandlerName, contentWorld: Self.readerWorld)
        controller.add(self, contentWorld: Self.readerWorld, name: Self.readerHandlerName)
        controller.removeScriptMessageHandler(forName: Self.unsentTextHandlerName, contentWorld: Self.unsentTextWorld)
        controller.add(self, contentWorld: Self.unsentTextWorld, name: Self.unsentTextHandlerName)
        controller.removeScriptMessageHandler(forName: Self.frameVideoHandlerName, contentWorld: Self.frameVideoWorld)
        controller.add(self, contentWorld: Self.frameVideoWorld, name: Self.frameVideoHandlerName)
        webView.customUserAgent = PlatformUserAgent.custom
        // Let the web content control its own background so extension styles (like Dark
        // Reader) can paint dark backgrounds. The themed background shows only while loading.
        webView.setDrawsPageBackground(true)
        if developerModeOn { attachDevCaptureHandler(to: webView) }
        webView.isInspectable = true
        webView.allowsLinkPreview = true
        webView.configuration.preferences.isFraudulentWebsiteWarningEnabled = true
    }

    /// Installs a WebKit-created popup view as this session's primary view. WebKit drives the
    /// popup's first navigation.
    func installPopupWebView(_ webView: WKWebView) {
        (webView as? SessionWebView)?.owningSession = self
        (webView as? SessionWebView)?.contextMenuBridge = WebContextMenuBridge(session: self, configuration: webView.configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        primaryWebView = webView
        configure(webView)
        setupThemeColorObserver(for: webView)
        setupNavigationStateObservers(for: webView)
        if !didNotifyOpenToExtensions {
            controller?.tabEvents?.tabOpened(self)
            didNotifyOpenToExtensions = true
        }
    }

    /// Releases every web view for this page (primary and window clones) and resets
    /// live state. The item and its URL stay; selecting it again loads a fresh view.
    public func unload() {
        let interval = BrowserPerformance.signposter.beginInterval("TabEviction")
        defer { BrowserPerformance.signposter.endInterval("TabEviction", interval) }
        let primary = primaryWebView
        // Beside Chromium's page WebKit's is blank: Chromium's address is what loads again.
        if chromium != nil {
            chromiumHistory.close()
            savedHistory = chromiumHistory
        } else if let primary, primary.backForwardList.currentItem != nil {
            savedHistory = primary.interactionState
        }
        let coordinator = controller?.webViews
        let primaryIsPooled = primary.map { view in
            coordinator?.allWebViews(for: itemID).contains(where: { $0 === view }) == true
        } ?? false
        coordinator?.releaseWebViews(for: self)
        if let primary, !primaryIsPooled { cleanupClone(primary) }
        primaryWebView = nil
        chromium?.close()
        chromium = nil
        storeWindow = nil
        // WebKit only supplies the original popup navigation. A replacement view must load the
        // saved URL through the normal setup path.
        isPopupHost = false
        viewExtensionOrigin = nil
        primaryWindowId = nil
        // The next view announces itself again (activation included).
        didNotifyOpenToExtensions = false
        stopNativeAudioMonitoring()
        profileAwaitCancellable?.cancel()
        profileAwaitCancellable = nil
        webStoreHandler = nil
        devCapture = nil
        resetTranslation()
        isReaderActive = false
        loadingState = .idle
        hasPiPActive = false
        hasPlayingVideo = false
        hasPlayingAudio = false
        hasAudioContent = false
        hasVideoContent = false
        holdsChosenFiles = false
        framesWithUnsentText = []
        forgetFrameVideo()
        // Also covers `tearDown`, which unloads first.
        switcherSnapshot = nil
    }

    /// Final cleanup when the page ends (item closed, pinned page closed, window closed).
    func tearDown() {
        hasPiPActive = false
        unload()
        savedHistory = nil
        isAudioMuted = false
        if webStoreHandler != nil {
            if let controller = primaryWebView?.configuration.userContentController {
                self.controller?.sessionDelegate?.removeWebStoreHandler(from: controller)
            }
            webStoreHandler = nil
        }
    }

    /// Detaches a view from this session: handlers, observers, delegates, superview.
    public func cleanupClone(_ webView: WKWebView) {
        webView.stopLoading()
        // Stop playback through WebKit; releasing the view tears down its document.
        webView.pauseAllMediaPlayback(completionHandler: nil)

        let controller = webView.configuration.userContentController
        for handlerName in messageHandlerNames {
            controller.removeScriptMessageHandler(forName: handlerName)
        }
        controller.removeScriptMessageHandler(forName: "pipStateChange", contentWorld: Self.pipStateWorld)
        controller.removeScriptMessageHandler(forName: PopupPolicyReply.name, contentWorld: .page)
        for name in Self.iconHandlerNames {
            controller.removeScriptMessageHandler(forName: name, contentWorld: Self.iconWorld)
        }
        controller.removeScriptMessageHandler(forName: Self.translateHandlerName, contentWorld: Self.translateWorld)
        controller.removeScriptMessageHandler(forName: Self.readerHandlerName, contentWorld: Self.readerWorld)
        controller.removeScriptMessageHandler(forName: Self.unsentTextHandlerName, contentWorld: Self.unsentTextWorld)
        controller.removeScriptMessageHandler(forName: Self.frameVideoHandlerName, contentWorld: Self.frameVideoWorld)
        self.controller?.sessionDelegate?.removeWebStoreHandler(from: controller)
        detachDevCaptureHandler(from: webView)
        controller.removeScriptMessageHandler(
            forName: AdvancedRulesEngine.messageHandlerName, contentWorld: .page)

        // Break the retain cycle WKWebView -> contextMenuBridge -> userContentController -> WKWebView.
        if let focusable = webView as? SessionWebView {
            focusable.contextMenuBridge?.detach()
            focusable.contextMenuBridge = nil
        }

        removeThemeColorObserver(from: webView)
        removeNavigationStateObservers(from: webView)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
        self.controller?.webViews?.removeFromContainers(webView)
    }

    // MARK: - Navigation

    /// Loads a URL into a specific view. File URLs get read access to their directory so local
    /// subresources load. Uses the protocol cache policy: restoring an evicted page with
    /// returnCacheDataElseLoad served the stale cached document without revalidation.
    public static func loadPage(_ url: URL, in webView: WKWebView) {
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            var request = URLRequest(url: url)
            request.timeoutInterval = 30.0
            // Global Privacy Control. WebKit lets an app set headers only on the loads it starts itself.
            request.setValue("1", forHTTPHeaderField: "Sec-GPC")
            webView.load(request)
        }
    }

    public func load(_ newURL: URL) {
        if let chromium {
            url = newURL
            loadingState = .didStartProvisionalNavigation
            chromium.load(newURL)
            return
        }
        // A view shows web pages or one extension's pages. Crossing over takes a new view.
        // A popup's view is WebKit's and stays as it is.
        if primaryWebView != nil, !isPopupHost, !isReplacingView {
            let wanted = extensionConfiguration(for: newURL) != nil ? Self.extensionOrigin(of: newURL) : nil
            if wanted != viewExtensionOrigin {
                replaceView(toLoad: newURL)
                return
            }
        }
        lastAppLoad = (newURL, Date())
        url = newURL
        // A new page on an unloaded session starts fresh instead of restoring, then leaving, the old one.
        savedHistory = nil
        loadingState = .didStartProvisionalNavigation

        // Grant extension access before loading so content scripts inject at document_start.
        controller?.tabEvents?.grantAccess(to: newURL, for: self)

        // Reset audio tracking for the new page; the mute preference is preserved.
        hasAudioContent = false
        hasPlayingAudio = false

        hasFavicon = false
        faviconFetchAttempts = 0

        PageSession.loadPage(newURL, in: activeWebView)

        // Keep other windows displaying this page on the same URL.
        controller?.sessionDelegate?.navigateAcrossWindows(itemID, to: newURL)

        Task { @MainActor in
            await fetchAndSetFavicon(for: newURL)
        }
    }

    /// Navigates to typed input with search engine normalization.
    public func navigate(to input: String) {
        let template = controller?.settings.resolvedSearchEngineTemplate ?? SearchProvider.google.queryTemplate
        guard let validURL = URL(string: normalizeURL(input, queryTemplate: template)) else { return }
        load(validURL)
    }

    /// Back in `view`, one window's view of this page (the primary by default). With no page left
    /// to go back to, the tab closes and the tab that opened it shows.
    public func goBack(in view: WKWebView? = nil) {
        // The failed page never entered WebKit's history: Back means the page under the error.
        if loadError != nil, hasCommittedPage, chromium == nil {
            loadError = nil
            return
        }
        if let chromium, canGoBack {
            if let page = chromiumHistory.back.first, page.isEarlier { go(to: page) } else { chromium.goBack() }
        } else if chromium == nil, let view = view ?? primaryWebView, view.canGoBack {
            view.goBack()
        } else if !canGoBack, let controller, let window = controller.window(for: self) {
            controller.returnToOpener(itemID, in: window)
        }
    }

    /// Whether Back does anything: history to go back through, or a tab to return to.
    public var canGoBackOrReturn: Bool { canGoBack || controller?.opener(of: itemID) != nil }

    public func goForward(in view: WKWebView? = nil) {
        if let chromium {
            if let page = chromiumHistory.forward.first, page.isEarlier { return go(to: page) }
            return chromium.goForward()
        }
        (view ?? primaryWebView)?.goForward()
    }

    public func refresh() {
        if let chromium { return chromium.reload() }
        if let loadError {
            load(loadError.url)
            return
        }
        // An unloaded page has nothing to reload: recreate it, which loads the saved URL.
        guard primaryWebView != nil else {
            loadWebViewIfNeeded()
            controller?.refreshWindows(showing: itemID)
            return
        }
        loadingState = .didStartProvisionalNavigation
        // The primary view can also belong to the coordinator. Reload each view once.
        var views = controller?.webViews?.allWebViews(for: itemID) ?? []
        if let primary = primaryWebView { views.append(primary) }
        var reloaded = Set<ObjectIdentifier>()
        for view in views where reloaded.insert(ObjectIdentifier(view)).inserted {
            // reload() does nothing when no page ever committed (first load failed).
            if view.backForwardList.currentItem == nil || view.reload() == nil {
                PageSession.loadPage(url, in: view)
            }
        }
    }

    public func stop() {
        chromium?.stop()
        primaryWebView?.stopLoading()
        loadingState = .idle
    }

    /// Loads the page the ad blocker stopped, unblocked until this page moves to another host.
    public func continueToBlockedPage() {
        guard let blockedURL else { return }
        controller?.blocker.continueToBlockedPage(blockedURL, in: self)
        load(blockedURL)
    }

    /// Back to the page still showing under the card, or closes a page that has none.
    public func leaveBlockedPage() {
        if hasCommittedPage { blockedURL = nil } else { closeUncommittedPage() }
    }

    public func retryFailedLoad() {
        guard let loadError else { return }
        load(loadError.url)
    }

    /// Back to the page under the error page, or closes a page that has none.
    public func leaveFailedLoad() {
        // Chromium keeps its failed page in history, under Vega's error page.
        if chromium != nil, canGoBack { loadError = nil; return goBack() }
        if hasCommittedPage { loadError = nil } else { closeUncommittedPage() }
    }

    func closeUncommittedPage() {
        if isDetached {
            onClose?()
        } else {
            controller?.close(itemID, archive: false)
        }
    }

    /// The page has the camera or microphone, in either engine: nothing may unload or pause it.
    public var isCapturing: Bool {
        chromium?.isCapturing ?? ownWebViews.contains { $0.cameraCaptureState != .none || $0.microphoneCaptureState != .none }
    }

    /// False until a page commits: a blocked first load leaves nothing to go back to.
    public var hasCommittedPage: Bool { chromium != nil ? canGoBack : primaryWebView?.backForwardList.currentItem != nil }

    /// Selects this page in the active window (a click inside the web view).
    public func activate() {
        guard let window = controller?.window(for: self) else { return }
        controller?.select(itemID, in: window)
    }

    public func updateNavigationState() {
        guard chromium == nil, let webView = primaryWebView else { return }  // Chromium says its own.
        let newCanGoBack = webView.canGoBack
        let newCanGoForward = webView.canGoForward
        if newCanGoBack != canGoBack || newCanGoForward != canGoForward {
            canGoBack = newCanGoBack
            canGoForward = newCanGoForward
        }
    }

    /// KVO on canGoBack/canGoForward gives real-time updates. A single delayed check catches
    /// WebKit's back-forward list settling asynchronously after a commit.
    func updateNavigationStateEnhanced(source: String = "unknown") {
        updateNavigationState()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.updateNavigationState()
        }
    }

    public func updateTitle(_ newTitle: String) {
        let resolved = newTitle.isEmpty ? url.host ?? "New Tab" : newTitle
        guard resolved != title else { return }
        title = resolved
        controller?.pageTitleChanged(itemID: itemID, title: resolved)
        controller?.tabEvents?.tabPropertiesChanged(self, properties: [.title])
    }

    // MARK: - Observation

    public func setupNavigationStateObservers(for webView: WKWebView) {
        if !navigationStateObservedWebViews.contains(webView) {
            webView.addObserver(self, forKeyPath: "canGoBack", options: [.new, .initial], context: nil)
            webView.addObserver(self, forKeyPath: "canGoForward", options: [.new, .initial], context: nil)
            webView.addObserver(self, forKeyPath: "title", options: [.new], context: nil)
            webView.addObserver(self, forKeyPath: "fullscreenState", options: [.new], context: nil)
            // No URL observer: it fired during setup and overwrote restored URLs.
            // didCommit/didFinish own URL updates.
            navigationStateObservedWebViews.add(webView)
        }
    }

    func removeNavigationStateObservers(from webView: WKWebView) {
        if navigationStateObservedWebViews.contains(webView) {
            webView.removeObserver(self, forKeyPath: "canGoBack")
            webView.removeObserver(self, forKeyPath: "canGoForward")
            webView.removeObserver(self, forKeyPath: "title")
            webView.removeObserver(self, forKeyPath: "fullscreenState")
            navigationStateObservedWebViews.remove(webView)
        }
    }

    public override func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        if chromium != nil, object is WKWebView { return }  // A blank page: see routeToChromium.
        if keyPath == "themeColor", let webView = object as? WKWebView {
            // Debounce: themeColor KVO fires several times during a page load.
            pendingThemeColorUpdate?.cancel()
            let item = DispatchWorkItem { [weak self, weak webView] in
                guard let self, let webView else { return }
                self.updateBackgroundColor(from: webView)
            }
            pendingThemeColorUpdate = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
        } else if keyPath == "canGoBack" || keyPath == "canGoForward", object is WKWebView {
            updateNavigationState()
        } else if keyPath == "title", let webView = object as? WKWebView {
            // Real-time title updates from KVO (especially for SPAs)
            if let newTitle = webView.title, !newTitle.isEmpty, newTitle != title {
                updateTitle(newTitle)
            }
        } else if keyPath == "fullscreenState", let webView = object as? WKWebView {
            // The compositor skips its passes while fullscreen; catch up once the page is back.
            if webView.fullscreenState == .notInFullscreen { controller?.refreshWindows(showing: itemID) }
        } else {
            super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
        }
    }

    // MARK: - Favicon

    /// FORK: false while `favicon` is still the placeholder globe.
    public var hasLoadedFavicon: Bool { hasFavicon }

    /// Starts a favicon fetch when none has loaded yet, up to `maxFaviconRetries` failures.
    public func ensureFaviconLoaded() {
        guard !hasFavicon, !faviconFetchInFlight else { return }
        guard faviconFetchAttempts < Self.maxFaviconRetries else { return }
        faviconFetchInFlight = true
        Task { @MainActor in
            await fetchAndSetFavicon(for: url)
            faviconFetchInFlight = false
        }
    }

    /// Memory then disk cache, synchronously. Gives restored rows their favicon at once.
    func restoreFaviconFromCache() {
        guard url.scheme == "http" || url.scheme == "https",
              let cached = FaviconCache.shared.imageFromDiskSync(forPage: url) else { return }
        show(cached, for: url)
    }

    /// FORK: the address a redirect started from, when the page showing was reached by one (gmail.com for mail.google.com).
    public var redirectedFrom: URL? {
        guard let item = primaryWebView?.backForwardList.currentItem, item.initialURL != item.url else { return nil }
        return item.initialURL
    }

    /// True while this tab still shows the page `url` names, so an icon fetched for it may be shown.
    func stillShows(_ url: URL) -> Bool {
        FaviconCache.pageKey(for: self.url) == FaviconCache.pageKey(for: url)
    }

    func show(_ image: PlatformImage, for url: URL) {
        guard stillShows(url) else { return }
        liveFaviconImage = image
        favicon = SwiftUI.Image(platformImage: image)
        faviconSite = FaviconCache.key(for: url)
        hasFavicon = true
    }

    /// FORK: as Arc and Dia do, a page's icon is the one the loaded page itself declares; the cache only shows it sooner.
    /// While the page is still loading only the cache is used, and the page's own links are read once it has loaded.
    /// Fetching the address separately (no cookies, a sign-in or region redirect) is the fallback for a page whose links
    /// give nothing, and for a page with no live view.
    func fetchAndSetFavicon(for url: URL) async {
        // A reader page shows no icon, and this fetch would follow redirects past its gate.
        if isQuiet { return }
        let defaultFavicon = SwiftUI.Image(systemName: "globe")
        guard url.scheme == "http" || url.scheme == "https", url.host != nil else {
            if stillShows(url) { favicon = defaultFavicon; liveFaviconImage = nil }
            return
        }

        // Show the cached icon at once. Trust it when it is this page's own (or the site's, seen to be the same) and
        // under a day old; a site's new icon then replaces the old one within a day.
        let cached = await FaviconCache.shared.cachedEntry(forPage: url)
        if let cached {
            show(cached.image, for: url)
            if FaviconCache.shared.isSettled(cached.key, for: url), !(await FaviconCache.shared.isStale(cached.key)) { return }
        } else if stillShows(url), faviconSite != FaviconCache.key(for: url) {
            // Another site's icon is on show and this one has none yet: the globe until the page gives its own.
            favicon = defaultFavicon
            liveFaviconImage = nil
            faviconSite = nil
            hasFavicon = false
        }
        if chromium == nil, let webView = primaryWebView, webView.isLoading { return }

        faviconFetchAttempts += 1

        // The loaded page's own icon links.
        if (chromium != nil ? self.url : primaryWebView?.url).map(stillShows) == true, await fetchFaviconFromDOM(for: url) { return }

        // The site's front page, never this one again: a one-time link can carry its code in the path. A private page asks
        // for no page at all, only the root icon below.
        if !isPrivate, let front = URL(string: "/", relativeTo: url)?.absoluteURL, let nsImage = await FaviconCache.bestIcon(for: front) {
            let key = FaviconCache.shared.store(nsImage, forPage: url)
            show(key.flatMap { FaviconCache.shared.image(for: $0) } ?? nsImage, for: url)
            return
        }

        // Last resort: the root /favicon.ico (for sites whose <link> targets return 403).
        if let rootFaviconURL = URL(string: "/favicon.ico", relativeTo: url)?.absoluteURL,
           let nsImage = await Self.downloadImage(from: rootFaviconURL) {
            // A private page's host must not reach the favicon folder.
            let key = FaviconCache.shared.store(nsImage, forPage: url, toDisk: !isPrivate)
            show(key.flatMap { FaviconCache.shared.image(for: $0) } ?? nsImage, for: url)
            return
        }

        // A failed refresh keeps the cached icon; otherwise hasFavicon stays false so
        // ensureFaviconLoaded() can retry.
        if cached == nil, stillShows(url) { favicon = defaultFavicon; liveFaviconImage = nil }
    }

    static func downloadImage(from url: URL) async -> PlatformImage? {
        do {
            // Safari's user agent, as the page itself: sites like Cosmos refuse the app's own name with 403.
            var request = URLRequest(url: url)
            if let agent = PlatformUserAgent.custom { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
            let (data, response) = try await URLSession.cookieless.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else { return nil }
            return PlatformImage(data: data)
        } catch {
            return nil
        }
    }

    // MARK: - Context Menu

    func deliverContextMenuPayload(_ payload: WebContextMenuPayload?) {
        pendingContextMenuPayload = payload
        if let webView = primaryWebView as? SessionWebView {
            webView.contextMenuPayloadDidUpdate(payload)
        }
    }

    // MARK: - Opening links

    /// Opens `url` in a new tab, in the background unless `foreground`, in this page's window and space, as a child of this tab
    /// (a trail). Used by "Open Link in New Tab" in the context menu, a middle click and a
    /// Command-click on a link.
    /// A private window's own tree keeps the link inside that window.
    ///
    /// The URL comes from the page's own markup, so the scheme is checked here rather
    /// than at each caller: a page must not be able to talk Nook into opening a tab on
    /// `javascript:`, `data:` or `file:`.
    /// ponytail: http(s) only. Widen if someone reports a legitimate scheme.
    public func openInNewTab(_ url: URL, title: String? = nil, foreground: Bool = false) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        guard let tabs = controller, let window = tabs.window(for: self) else { return }
        tabs.open(url: url, in: window, placement: foreground ? .newTab : .background, from: itemID, title: title)
    }

    // MARK: - Equality

    public override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? PageSession else { return false }
        return itemID == other.itemID
    }

    public override var hash: Int { itemID.hashValue }
}

private extension WKWebView {
    /// `_isDisplayingPDF`, private since macOS 15 and iOS 18. Only a getter name exists, so KVC
    /// on `_displayingPDF` throws. Shared by both platforms since navigation code is; only macOS
    /// draws controls from it.
    var nookIsDisplayingPDF: Bool {
        let selector = NSSelectorFromString("_isDisplayingPDF")
        guard responds(to: selector) else { return false }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method(for: selector), to: Getter.self)(self, selector)
    }

    /// `_clearBackForwardCache`, private on both platforms.
    func nookClearBackForwardCache() {
        let selector = NSSelectorFromString("_clearBackForwardCache")
        guard responds(to: selector) else { return }
        typealias Call = @convention(c) (AnyObject, Selector) -> Void
        unsafeBitCast(method(for: selector), to: Call.self)(self, selector)
    }
}
