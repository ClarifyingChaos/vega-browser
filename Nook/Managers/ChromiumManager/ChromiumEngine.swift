// Licensed under GPL-3.0. See LICENSE.
//
// Vega's second engine (docs/CHROMIUM-PLAN.md): a helper app runs Chromium, one hidden window per page; Vega shows
// each page's compositor layer and sends input back. Messages are JSON, one per line, over an owner-only socket.

import AppKit
import AVFoundation
import NookSettings
import NookUI
import PDFKit
import NookBlocker
import NookWeb
import OSLog
import SQLite3
import WebKit

@MainActor
final class ChromiumEngine {
    static let shared = ChromiumEngine()
    private let log = Logger(subsystem: "com.vega.browser", category: "Chromium")

    /// The downloaded helper; a test copy is told of its own build.
    var helper: URL? {
        #if DEBUG
        if let path = UserDefaults.standard.string(forKey: "fork.chromium.helper") { return URL(fileURLWithPath: path) }
        #endif
        return ChromiumDownload.shared.app
    }
    var isAvailable: Bool { helper != nil }

    private var process: Process?
    private var socket: FileHandle?
    private var pending = Data()
    private var queued: [[String: Any]] = []
    private var ready = false
    private var pages: [String: WeakPage] = [:]
    private struct WeakPage { weak var page: ChromiumTabPage? }
    /// Chromium's downloads in Vega's list, by the helper's id.
    private var downloads: [UInt32: UUID] = [:]
    /// Each profile's cookies, as WebKit and Chromium last shared them.
    fileprivate var shared: [UUID: ChromiumCookies] = [:]
    private var savedShared: [UUID: Set<[String]>] = [:]
    /// Profiles whose doubled cookies (ChromiumCookies.doubles) are still to clear, each with the site they are of ("": every).
    private var doubled: [UUID: String] = [:]
    private var repaired: [UUID: Date] = [:]
    private var sharingWhileOpen: Task<Void, Never>?
    private var forgetting: [Int: CheckedContinuation<Void, Never>] = [:]
    private var nextForget = 0

    /// Where the helper keeps its profiles, one folder each.
    var dataRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.vega.browser").appendingPathComponent("Chromium")
    }

    /// Sends Chromium every main-frame load of a site set to it, in normal windows (PageSession checks the rest).
    /// A Chromium page's new window opens as a Vega window, regular or incognito (BrowserManager's); never one of Chrome's.
    var openInNewWindow: ((URL, PageSession, _ incognito: Bool) -> Void)?
    /// "Back to tab" in a page's picture-in-picture window (BrowserManager's).
    var showTab: ((PageSession) -> Void)?
    /// Brings the tab's window forward as it is, for a question from its call window.
    var frontWindow: ((PageSession) -> NSWindow?)?
    /// Settings › General › Web engine is Chromium (set by the app); a site's own choice still wins.
    var forAllSites: () -> Bool = { false }
    /// Chromium's version, once the helper has said.
    private(set) var version: String?
    /// Whether Vega's blocker applies to a page on a host (set by the app: its setting and the site's exemptions).
    var blocks: ((PageSession, String?) -> Bool)?
    /// The zoom saved for a site, which a Chromium page takes as it loads one.
    var savedZoom: ((String?, _ isPrivate: Bool) -> Double)?

    func install(tabs: TabsController) {
        ChromiumDownload.shared.useWaiting()
        ChromiumDownload.shared.update()
        // The next turn: the spaces are there then.
        Task { [weak self, weak tabs] in
            guard let self, let tabs, holdsDoubles else { return }
            for profile in tabs.allSpaceProfiles { await webKitCookies(profile.dataStore.httpCookieStore, profile.id) }
        }
        PageSession.googleRefusedCookies = { [weak self, weak tabs] session, asked in
            if let profile = tabs?.profile(for: session) { self?.repairGoogle(session, profile, asked) }
        }
        TabsController.forgetInChromium = { [weak self] in await self?.forget(sites: $0) }
        TabsController.dropInChromium = { [weak self] in await self?.forget(sites: nil, profile: $0) }
        TabsController.dropPrivateInChromium = { [weak self] id in
            guard let self, self.process != nil else { return }
            self.send(["method": "forget", "profile": "incognito-" + id.uuidString])
        }
        PageSession.chromiumRoute = { [weak self, weak tabs] session, url in
            // A private window's pages get an in-memory Chromium profile of their own (incognito- in the helper).
            // The extension stores stay in WebKit, where Vega can add from them.
            guard let self, self.isAvailable, let host = url.host, WebStoreScriptHandler.store(for: url) == nil,
                  SitePreferences.shared.prefs(for: host).chromium ?? self.forAllSites(),
                  let profile = tabs?.profile(for: session) else { return nil }
            return ChromiumTabPage(session: session, profile: profile.id, cookies: profile.dataStore.httpCookieStore, engine: self)
        }
    }

    // MARK: Pages

    func add(_ page: ChromiumTabPage, url: URL, size: CGSize, cookies: [HTTPCookie]) {
        pages[page.id] = WeakPage(page: page)
        shareWhileOpen()
        if page.session?.isPrivate == false { ChromiumExtensions.shared.use(profile: page.profile) }
        // The profile's WebKit sign-ins go with the page, so it opens signed in where WebKit is (owner, 2026-12-16).
        send(changes(cookies, page.profile).merging(["method": "create", "tab": page.id, "url": url.absoluteString, "rules": page.session?.chromiumRules(for: url) ?? [:],
              "profile": (page.session?.isPrivate == true ? "incognito-" : "") + page.profile.uuidString,
              "width": max(Int(size.width), 100), "height": max(Int(size.height), 100),
              "passwords": PasswordScript.source, "notifications": WebNotificationScript.chromiumSource + Self.callScript + "\n" + SlimScrollbars.chromiumSource
                  + "\n" + (BrowserConfiguration.relayOnlyScript ?? ""),
              "blocking": page.session.map { blocks?($0, url.host) ?? false } ?? false, "blocker": BlockerEngine.savedFile.path,
              "scriptlets": ScriptletResources.file?.path ?? "",
              "warnBeforeHTTP": UserDefaults.standard.bool(forKey: "settings.warnBeforeHTTP")]) { $1 })
    }

    private func sharedFile(_ profile: UUID) -> URL {
        dataRoot.appendingPathComponent("profile-" + profile.uuidString).appendingPathComponent("vega-shared.json")
    }
    /// The same from before 1.9.22. A profile that has no newer one may hold Vega Chromium 1's doubles.
    private func oldSharedFile(_ profile: UUID) -> URL { sharedFile(profile).deletingLastPathComponent().appendingPathComponent("vega-cookies.json") }
    /// Whether a profile on disk is still to be cleared of Vega Chromium 1's doubles.
    private var holdsDoubles: Bool {
        let folders = (try? FileManager.default.contentsOfDirectory(at: dataRoot, includingPropertiesForKeys: nil)) ?? []
        return folders.contains { $0.lastPathComponent.hasPrefix("profile-") && !FileManager.default.fileExists(atPath: $0.appendingPathComponent("vega-shared.json").path) }
    }
    private func loadShared(_ profile: UUID) {
        guard shared[profile] == nil else { return }
        let file = sharedFile(profile), new = FileManager.default.fileExists(atPath: file.path)
        if !new, FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) { doubled[profile] = "" }
        let saved = (try? Data(contentsOf: new ? file : oldSharedFile(profile))).flatMap { try? JSONDecoder().decode([[String]].self, from: $0) }
        shared[profile] = saved.map(ChromiumCookies.init(saved:)) ?? ChromiumCookies()
    }
    /// The cookies Chromium keeps for a site apart from other sites' use of it, from its file (its interface does not tell), and
    /// those it has an ordinary one beside: YouTube gives WebKit ordinary ones, and before Vega Chromium 7 partitioned ones went
    /// to WebKit and came back so. Chromium writes the file within half a minute and keeps it locked, hence `immutable`.
    private func ownPartitioned(_ profile: UUID) -> (all: Set<ChromiumCookies.Key>, doubled: Set<ChromiumCookies.Key>) {
        var database: OpaquePointer?, rows: OpaquePointer?
        defer { sqlite3_finalize(rows); sqlite3_close(database) }
        let file = sharedFile(profile).deletingLastPathComponent().appendingPathComponent("Cookies")
        guard FileManager.default.fileExists(atPath: file.path), sqlite3_open_v2(file.absoluteString + "?immutable=1", &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
              sqlite3_prepare_v2(database, "SELECT name, host_key, path, top_frame_site_key FROM cookies", -1, &rows, nil) == SQLITE_OK
        else { return ([], []) }
        var own: Set<ChromiumCookies.Key> = [], ordinary = own
        while sqlite3_step(rows) == SQLITE_ROW {
            let row = (0..<4).map { sqlite3_column_text(rows, $0).map { String(cString: $0) } ?? "" }
            let key = ChromiumCookies.Key(name: row[0], domain: row[1].lowercased(), path: row[2])
            if row[3].isEmpty { ordinary.insert(key) } else if ChromiumCookies.own(row[1], partition: row[3]) { own.insert(key) }
        }
        return (own, own.intersection(ordinary))
    }
    /// Kept beside the profile's own cookies, and gone with them. A private window has no folder, so nothing is kept.
    fileprivate func saveShared(_ profile: UUID) {
        guard doubled[profile] == nil, let saved = shared[profile]?.saved, Set(saved) != savedShared[profile], FileManager.default.fileExists(atPath: sharedFile(profile).deletingLastPathComponent().path) else { return }
        try? JSONEncoder().encode(saved).write(to: sharedFile(profile), options: .atomic)
        try? FileManager.default.removeItem(at: oldSharedFile(profile))
        savedShared[profile] = Set(saved)
    }

    /// The same account can be open in both engines, each renewing its sign-in (Google every several minutes): once a
    /// minute they agree again. One page speaks for its site.
    private func shareWhileOpen() {
        guard sharingWhileOpen == nil else { return }
        sharingWhileOpen = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self, !Task.isCancelled else { return }
                await self.shareOpen()
            }
        }
    }
    private func shareOpen() async {
        var asked: Set<String> = []
        for page in pages.values.compactMap(\.page) {
            guard let host = page.session?.url.host?.lowercased(),
                  asked.insert("\(page.profile) \(PublicSuffixList.shared.registrable(host))").inserted else { continue }
            await page.shareCookies()
        }
    }
    /// A site or every site was set back to WebKit: its open pages go there too. Not a call or unsent writing, which would be lost.
    func leaveSites() {
        for session in pages.values.compactMap({ $0.page?.session }) where !session.isCapturing && !session.holdsUnsentWork {
            guard let host = session.url.host, !(SitePreferences.shared.prefs(for: host).chromium ?? forAllSites()) else { continue }
            session.leaveChromium()
        }
    }

    /// Every cookie in WebKit that Chromium may have too, once the doubled ones are gone from it.
    @discardableResult
    fileprivate func webKitCookies(_ store: WKHTTPCookieStore, _ profile: UUID) async -> [HTTPCookie] {
        loadShared(profile)
        var all: [HTTPCookie] = [], doubles: Set<ChromiumCookies.Key> = []
        for cookie in await store.allCookies() {
            guard let site = ChromiumCookies.partition(cookie) else { all.append(cookie); continue }
            if ChromiumCookies.own(cookie.domain, partition: site) { doubles.insert(.init(cookie)) }
        }
        if let site = doubled[profile] { doubles.formUnion(ChromiumCookies.doubles(of: all, in: site)) }
        for cookie in all where doubles.contains(.init(cookie)) { await store.deleteCookie(cookie) }
        return all.filter { !doubles.contains(.init($0)) }
    }

    /// Google's cookie error page took the place of `asked`: the doubles go from both engines, and the page is asked for
    /// again. Once in ten minutes, so an error with another cause stays on screen.
    private func repairGoogle(_ session: PageSession, _ profile: Profile, _ asked: URL) {
        guard repaired[profile.id].map({ $0.timeIntervalSinceNow < -600 }) ?? true else { return }
        repaired[profile.id] = Date()
        let store = profile.dataStore.httpCookieStore
        Task { [weak self, weak session] in
            // Chromium's newest first: its own cookie tells which one is the double.
            await (session?.chromium as? ChromiumTabPage)?.shareCookies()
            guard let self else { return }
            loadShared(profile.id)
            if doubled[profile.id] == nil { doubled[profile.id] = "google.com" }
            await webKitCookies(store, profile.id)
            await (session?.chromium as? ChromiumTabPage)?.shareCookies()
            log.notice("Google's cookie error: cookies repaired, page asked for again")
            // Opened by its own address, there is no page to go back to but the sign-in.
            session?.load(PageSession.isGoogleCookieError(asked) ? URL(string: "https://accounts.google.com/")! : asked)
        }
    }

    /// What Chromium's copy of a profile needs to match `webKit`, every cookie there.
    fileprivate func changes(_ webKit: [HTTPCookie], _ profile: UUID) -> [String: Any] {
        loadShared(profile)
        let doubles = doubled.removeValue(forKey: profile).map { ChromiumCookies.doubles(of: webKit, in: $0) } ?? []
        let own = ownPartitioned(profile)
        shared[profile, default: ChromiumCookies()].drop(doubles)
        shared[profile]?.keepApart(own.all)
        var (new, gone) = shared[profile, default: ChromiumCookies()].toChromium(webKit)
        for key in doubles.union(own.doubled) { gone[key] = "" }
        return ["cookies": new.map {
            ["name": $0.name, "value": $0.value, "domain": $0.domain, "path": $0.path, "secure": $0.isSecure,
             "httpOnly": $0.isHTTPOnly, "expires": $0.expiresDate?.timeIntervalSince1970 ?? 0,
             // WebKit says none for "None" and for nothing said, and sends both inside other sites. So does Chromium then: a
             // sign-in in a frame (Microsoft's, Google's) needs it, and Chromium takes nothing said for Lax.
             "sameSite": $0.sameSitePolicy == .sameSiteStrict ? "strict" : $0.sameSitePolicy == .sameSiteLax ? "lax" : $0.isSecure ? "none" : ""] as [String: Any]
        }, "gone": gone.map { ["name": $0.name, "domain": $0.domain, "path": $0.path, "value": $1] }]
    }

    /// Keeps the action a meeting site gives for its tab being left (Meet, Teams and Zoom then open a window of their own,
    /// with their own buttons). Chrome runs it as its tab strip changes; here each page has a window, so Vega runs it.
    private static let callScript = """
    (() => {  // Vega has no passkeys yet, in either engine; Chrome's own window for them would open where nobody sees it.
        if (!window.PublicKeyCredential) return;
        const no = () => Promise.resolve(false);
        PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable = no;
        PublicKeyCredential.isConditionalMediationAvailable = no;
        for (const name of ['get', 'create']) {
            const own = CredentialsContainer.prototype[name];
            CredentialsContainer.prototype[name] = function (options) {
                return options?.publicKey ? Promise.reject(new DOMException('Passkeys are not available in this browser.', 'NotAllowedError'))
                                          : own.apply(this, arguments);
            };
        }
    })();

    (() => {
        const proto = window.MediaSession?.prototype, set = proto?.setActionHandler;
        if (window.top !== window || !set) return;
        let action = null, leaving = false;
        // A call gets its call window, never the plain video one.
        const video = HTMLVideoElement.prototype, float = video.requestPictureInPicture;
        video.requestPictureInPicture = function() {
            return leaving ? Promise.reject(new DOMException('Not for a call', 'NotAllowedError')) : float.call(this);
        };
        proto.setActionHandler = function(name, handler) {
            if (name === 'enterpictureinpicture') action = typeof handler === 'function' ? handler : null;
            return set.call(this, name, handler);
        };
        const leave = () => {
            if (!action || window.documentPictureInPicture?.window || document.pictureInPictureElement) return;
            leaving = true;
            setTimeout(() => { leaving = false; }, 2000);
            action({ action: 'enterpictureinpicture', enterPictureInPictureReason: 'contentoccluded' });
        };
        // Vega asks, from a world of its own, whether there is a window to offer.
        document.addEventListener('vega-call-window', event => { if (action) event.preventDefault(); });
        // Once the page knows it is hidden, as in Chrome: Meet opens nothing before that.
        Object.defineProperty(window, '__vegaLeaveCall', { value: () => {
            if (document.hidden) leave(); else document.addEventListener('visibilitychange', leave, { once: true });
        } });
    })();
    """

    func remove(_ page: ChromiumTabPage) { closeIfOpen(page.id) }

    /// A page the helper already made (a pop-up): its events go to `page` from now on.
    func adopt(_ page: ChromiumTabPage) { pages[page.id] = WeakPage(page: page) }

    func closeIfOpen(_ id: String) {
        guard pages.removeValue(forKey: id) != nil else { return }
        send(["method": "close", "tab": id])
    }

    func send(_ message: [String: Any]) {
        guard ready, let socket else {
            queued.append(message)
            start()
            return
        }
        guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(0x0A)
        do { try socket.write(contentsOf: data) } catch { log.error("Chromium write failed: \(error.localizedDescription)"); stopped() }
    }

    /// Vega's own light or dark choice, which pages follow; empty follows the Mac.
    private var look: NSKeyValueObservation?
    private func sendLook(_ name: String?) {
        if ready { send(["method": "appearance", "name": name ?? ""]) }
    }

    func forget(_ id: String) { pages[id] = nil }

    var helperID: pid_t? { process?.processIdentifier }

    /// The tabs a page may be shown: its profile's others, none behind a lock.
    func shareable(to page: ChromiumTabPage) -> [ChromiumTabPage] {
        pages.values.compactMap(\.page).filter { other in
            guard other !== page, !(other is ChromiumExtensionPage), other.sharesProfile(page), let session = other.session, !session.isQuiet,
                  session.storeWindow !== other else { return false }
            return session.controller?.isLocked(item: session.itemID) != true
        }
        .sorted { ($0.session?.title ?? "").localizedStandardCompare($1.session?.title ?? "") == .orderedAscending }
    }

    // MARK: Helper process

    private func start() {
        guard process == nil else { return }
        ChromiumDownload.shared.useWaiting()
        ChromiumExtensions.shared.tidy()
        ChromiumDownload.shared.update()
        guard let helper else { return }
        // Owner-only folder in /tmp: a socket path must stay under 104 bytes.
        var template = Array("/tmp/vega-chromium-XXXXXX".utf8CString)
        guard let made = mkdtemp(&template) else { return }
        let folder = String(cString: made)
        let socketPath = folder + "/s"
        let root = dataRoot
        let process = Process()
        process.executableURL = helper.appendingPathComponent("Contents/MacOS/Vega Chromium")
        process.arguments = ["--socket=\(socketPath)", "--data-root=\(root.path)"]
        process.terminationHandler = { [weak self] ended in
            Task { @MainActor in
                self?.log.notice("Chromium helper ended: \(ended.terminationStatus)")
                try? FileManager.default.removeItem(atPath: folder)
                if self?.process === ended { self?.stopped() }  // Its closed socket may have said so, and a new one run by now.
            }
        }
        do { try process.run() } catch { log.error("Chromium helper did not start: \(error.localizedDescription)"); return }
        self.process = process
        Task.detached { [weak self] in
            // The helper makes the socket once it is ready to listen.
            for _ in 0..<200 {
                if let fd = Self.connect(socketPath) {
                    await self?.connected(FileHandle(fileDescriptor: fd, closeOnDealloc: true))
                    return
                }
                try? await Task.sleep(for: .milliseconds(25))
            }
            await MainActor.run { process.terminate() }
        }
    }

    nonisolated private static func connect(_ path: String) -> Int32? {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        _ = withUnsafeMutableBytes(of: &address.sun_path) { strlcpy($0.baseAddress!.assumingMemoryBound(to: CChar.self), path, $0.count) }
        let done = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        // The helper must be this user's: the socket's owner and the peer are checked.
        var uid = uid_t(), gid = gid_t()
        guard done == 0, getpeereid(fd, &uid, &gid) == 0, uid == getuid() else { close(fd); return nil }
        return fd
    }

    private func connected(_ handle: FileHandle) {
        socket = handle
        handle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { @MainActor in if self?.socket === handle { self?.received(data) } }
        }
    }

    private func received(_ data: Data) {
        guard !data.isEmpty else { return stopped() }
        // A picture comes in many pieces: only the new one can hold the line's end.
        guard data.contains(0x0A) else { return pending.append(data) }
        var lines = (pending + data).split(separator: 0x0A, omittingEmptySubsequences: false)
        pending = Data(lines.removeLast())
        for line in lines {
            guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let event = message["event"] as? String else { continue }
            if event == "ready" {
                ready = true
                version = (message["chromium"] as? String)?.components(separatedBy: "chromium-").last
                log.notice("Chromium ready: \(message["chromium"] as? String ?? "")")
                look = NSApp.observe(\.appearance, options: .initial) { [weak self] app, _ in
                    MainActor.assumeIsolated { self?.sendLook(app.appearance?.name.rawValue) }
                }
                let waiting = queued
                queued = []
                waiting.forEach(send)
            } else if event == "forgotten" {
                forgotten((message["id"] as? NSNumber)?.intValue ?? 0)
            } else if event == "download" || event == "downloadUpdated" {
                download(event, message)
            } else if event == "sharing", let tab = message["tab"] as? String {
                ChromiumShare.shared.changed(page: tab, source: (message["source"] as? String).flatMap { pages[$0]?.page }, page: pages[tab]?.page,
                                             canSwitch: message["canSwitch"] as? Bool == true)
            } else if event == "extensions" {
                ChromiumExtensions.shared.settled(message)
            } else if event == "openTab", !ChromiumExtensions.shared.isSettling, let url = (message["url"] as? String).flatMap(URL.init(string:)),
                      let page = pages.values.compactMap(\.page).first(where: { $0.profile.uuidString == message["profile"] as? String && $0.session?.isPrivate == false }) {
                ChromiumExtensionPopup.dismiss()
                // A tab an extension opens: Vega's, in a window of the same profile; its own pages, in one of their own.
                if url.scheme == "chrome-extension" { ChromiumExtensionPopup.openWindow(url, over: page) }
                else { page.session?.openInNewTab(url, foreground: true) }
            } else if event == "shareEnded" {
                ChromiumShare.shared.ended()
            } else if let tab = message["tab"] as? String {
                pages[tab]?.page?.received(event, message)
            }
        }
    }

    // MARK: Forgetting

    /// Vega forgot these sites (nil: every site) in WebKit, and Chromium's copies go too: cookies in every profile, and
    /// unless `cookiesOnly`, storage and cache. With `profile`, only that profile's, every site (a deleted space): its folder
    /// goes. Waits until the cookies are gone, a few seconds at most.
    func forget(sites: [String]?, cookiesOnly: Bool = false, profile: UUID? = nil) async {
        for id in shared.keys where profile == nil || profile == id { shared[id]?.forget(sites); saveShared(id) }
        let mine = profile.map { "profile-" + $0.uuidString }
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: dataRoot.path))?
            .filter { $0.hasPrefix("profile-") && (mine == nil || $0 == mine) } ?? []
        guard !folders.isEmpty, sites?.isEmpty != true else { return }
        if sites == nil, !cookiesOnly, process == nil {
            // No helper, so nothing has the profiles open: they go whole.
            for folder in folders { try? FileManager.default.removeItem(at: dataRoot.appendingPathComponent(folder)) }
            return
        }
        guard isAvailable else { return }
        nextForget += 1
        let id = nextForget
        var message: [String: Any] = ["method": "forget", "id": id, "cookiesOnly": cookiesOnly]
        if let sites { message["sites"] = sites } else { message["all"] = true }
        if let profile { message["profile"] = profile.uuidString }
        await withCheckedContinuation { done in
            forgetting[id] = done
            send(message)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                self?.forgotten(id)
            }
        }
    }

    private func forgotten(_ id: Int) { forgetting.removeValue(forKey: id)?.resume() }

    // MARK: Downloads

    private func download(_ event: String, _ m: [String: Any]) {
        guard let number = m["download"] as? NSNumber else { return }
        let key = number.uint32Value
        let control: (String, URL?) -> Void = { [weak self] action, file in
            self?.send(["method": "download", "download": key, "action": action, "path": file?.path ?? ""])
        }
        guard event == "download" else {
            guard let id = downloads[key], let state = m["state"] as? String else { return }
            DownloadManager.shared.chromiumUpdated(id, state: state, received: (m["received"] as? NSNumber)?.int64Value ?? 0,
                                                   total: (m["total"] as? NSNumber)?.int64Value ?? -1)
            if state == "complete" || state == "canceled" || state == "failed" { downloads[key] = nil }
            return
        }
        guard let url = (m["url"] as? String).flatMap(URL.init(string:)) else { return control("cancel", nil) }
        let page = (m["tab"] as? String).flatMap { pages[$0]?.page }
        downloads[key] = DownloadManager.shared.addChromiumDownload(
            url: url, suggestedFilename: m["name"] as? String ?? "", mimeType: m["mime"] as? String ?? "",
            expectedLength: (m["total"] as? NSNumber)?.int64Value ?? -1, origin: DownloadOrigin(session: page?.session),
            window: page?.view.window, control: control).id
    }

    /// The helper is gone: its pages show nothing until loaded again, and its downloads stopped.
    private func stopped() {
        for id in downloads.values { DownloadManager.shared.chromiumUpdated(id, state: "failed", received: 0, total: -1) }
        downloads = [:]
        shared = [:]
        sharingWhileOpen?.cancel()
        sharingWhileOpen = nil
        ChromiumShare.shared.ended()
        ChromiumExtensions.shared.reset()
        forgetting.keys.forEach(forgotten)
        socket?.readabilityHandler = nil
        socket = nil
        process = nil
        ready = false
        // What waited for a helper that never came up is for pages that are gone; what to forget still counts.
        queued.removeAll { $0["method"] as? String != "forget" }
        pending = Data()
        for page in pages.values { page.page?.helperEnded() }
        pages = [:]
    }
}

/// One tab's Chromium page: what PageSession asks of it, and what the helper says about it.
@MainActor
class ChromiumTabPage: ChromiumPage {
    let id: String
    let profile: UUID
    /// What was asked for when Google's cookie error page came instead.
    private var refused: URL?
    private let cookies: WKHTTPCookieStore
    private(set) weak var session: PageSession?
    private weak var engine: ChromiumEngine?
    private var created = false
    let view: ChromiumPageView
    /// The login the page's password script saw sent, until the page moves on or it failed.
    private var candidate: ([String: Any], Date)?
    /// The password script's world, where a text field's Passwords… row runs.
    private var passwordContext: Int?
    private var findText = ""
    private var found: PageSession.FindCompletion?
    private var matches = (count: 0, current: 0)
    /// A new search highlights but selects no match in Chromium; WebKit's selects the first.
    private var selectFirst = false
    private var printPath: String?
    private var scripts: [Int: CheckedContinuation<Any?, Never>] = [:]
    /// Camera and microphone the person allowed on this page, until it navigates.
    private var captureGrants: Set<String> = []
    /// The page has the camera or microphone now.
    private(set) var isCapturing = false
    private var nextScript = 0
    /// Sign-in prompts per site in this load, so a refused login asks again rather than resending a saved one.
    private var authTries: [String: Int] = [:]

    /// The address an adopted pop-up already shows: the tab's first load of it is not sent again.
    private var shown: URL?

    init(session: PageSession, profile: UUID, cookies: WKHTTPCookieStore, engine: ChromiumEngine, adopting child: String? = nil,
         showing url: URL? = nil) {
        id = child ?? UUID().uuidString
        created = child != nil
        shown = url
        self.session = session
        self.profile = profile
        self.cookies = cookies
        self.engine = engine
        view = ChromiumPageView()
        view.page = self
    }

    /// A page of an extension, over this one.
    func extensionPage() -> ChromiumExtensionPage? {
        guard let session, let engine else { return nil }
        return ChromiumExtensionPage(session: session, profile: profile, cookies: cookies, engine: engine)
    }
    /// Opens an extension's page here: its pop-up over the page `owner`, with the script that tells it so, or any other.
    func open(_ url: URL, owner: String?, script: String?) {
        created = true
        engine?.adopt(self)
        var message: [String: Any] = ["url": url.absoluteString, "profile": profile.uuidString, "width": 400, "height": 300, "cookies": []]
        message["owner"] = owner
        message["notifications"] = script
        send(owner == nil ? "create" : "extensionPopup", message)
    }

    func send(_ method: String, _ extra: [String: Any] = [:]) {
        guard created else { return }
        engine?.send(extra.merging(["method": method, "tab": id]) { $1 })
    }

    func load(_ url: URL) {
        if let shown { self.shown = nil; if shown == url { return } }
        guard created else {
            created = true
            Task { [weak self, cookies, profile, weak engine] in
                guard let all = await engine?.webKitCookies(cookies, profile), let self, self.created else { return }
                engine?.add(self, url: url, size: self.view.bounds.size, cookies: all)
            }
            return
        }
        sendBlocking(url.host)
        send("navigate", ["url": url.absoluteString, "rules": session?.chromiumRules(for: url) ?? [:]])
    }

    /// Vega's blocker on or off for the page about to show (a site's exemptions decide), before its requests start.
    private func sendBlocking(_ host: String?) {
        guard let session else { return }
        send("blocking", ["on": engine?.blocks?(session, host) ?? false, "blocker": BlockerEngine.savedFile.path])
    }
    func goBack() { send("back") }
    func goForward() { send("forward") }
    func go(to page: ChromiumHistory.Page) { send("historyPage", ["id": page.id]) }
    func startAfresh(at url: URL) {
        sendBlocking(url.host)
        send("navigate", ["url": url.absoluteString, "fresh": true, "rules": session?.chromiumRules(for: url) ?? [:]])
    }
    func reload() {
        // After the helper ended, reload opens the page again in a new helper.
        guard created else { return session.map { load($0.url) } ?? () }
        send("reload")
    }
    func stop() { send("stop") }
    func hardReload() { send("hardReload") }
    func download(_ url: URL) { send("save", ["url": url.absoluteString]) }
    func showDevTools(at point: CGPoint?) { send("devtools", point.map { ["x": Int($0.x), "y": Int($0.y)] } ?? [:]) }
    var zoom = 1.0 { didSet { send("zoom", ["factor": zoom]) } }

    /// Chromium prints to a PDF, which Vega's print panel then prints.
    func print() {
        savedPDF?(nil)
        savedPDF = nil
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf").path
        let paper = NSPrintInfo.shared.paperSize
        printPath = path
        send("print", ["path": path, "width": paper.width / 72, "height": paper.height / 72])
    }

    /// Set while a PDF is for a file, not the print panel.
    private var savedPDF: ((Data?) -> Void)?
    func savePDF(to file: URL) async -> Bool {
        guard created, printPath == nil else { return false }
        print()
        let data = await withCheckedContinuation { done in savedPDF = { done.resume(returning: $0) } }
        return (try? data?.write(to: file, options: .atomic)) != nil
    }

    func find(_ text: String?, backward: Bool, completion: @escaping PageSession.FindCompletion) {
        if let text { findText = text }
        guard !findText.isEmpty else { stopFinding(); return completion(.success((0, 0))) }
        found = completion
        if text != nil { matches = (0, 0); selectFirst = true }
        send("find", ["text": findText, "backward": backward, "next": text == nil])
    }

    func evaluate(_ expression: String, world: String) async -> Any? {
        await ask("script", ["world": world, "expression": expression])
    }

    /// Sends `method` and waits for its answer, nil on failure.
    private func ask(_ method: String, _ values: [String: Any]) async -> Any? {
        guard created else { return nil }
        nextScript += 1
        let id = nextScript
        return await withCheckedContinuation { done in
            scripts[id] = done
            send(method, values.merging(["id": id]) { $1 })
        }
    }

    /// The site's web app manifest and its address.
    func manifest() async -> (content: [String: Any], file: URL)? {
        guard let found = await ask("manifest", [:]) as? [String: Any], let file = (found["url"] as? String).flatMap(URL.init(string:)),
              let data = (found["data"] as? String)?.data(using: .utf8),
              let content = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (content, file)
    }

    var pageView: NSView { view }
    func setMuted(_ muted: Bool) { send("mute", ["on": muted]) }

    func picture(of area: CGRect, wholePage: Bool) async -> NSImage? {
        // Twice the points on any display; a very long page less, as WebKit's.
        let wanted = wholePage ? min(2, 20_000 / max(area.height, 1), 4_000 / max(area.width, 1)) : 2
        return await picture(of: area, ["scale": wanted / (view.window?.backingScaleFactor ?? 2), "whole": wholePage])
    }
    func pictureAsShown() async -> NSImage? { await picture(of: view.bounds, [:]) }

    private func picture(of area: CGRect, _ how: [String: Any]) async -> NSImage? {
        guard area.width >= 1, area.height >= 1 else { return nil }
        let data = await ask("picture", ["x": area.minX, "y": area.minY, "width": area.width, "height": area.height].merging(how) { $1 }) as? String
        // Unpacked here, not on first use: a full page's takes long enough to stall Vega.
        let picture = await Task.detached { () -> CGImage? in
            guard let data = data.flatMap({ Data(base64Encoded: $0) }), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }.value
        guard let picture else { return nil }
        let image = NSImage(size: area.size)
        image.addRepresentation(NSBitmapImageRep(cgImage: picture))
        return image
    }

    /// Scripts still waiting answer nil: the page or its helper went.
    private func finishScripts() {
        let waiting = scripts
        scripts = [:]
        for done in waiting.values { done.resume(returning: nil) }
        printPath = nil
        savedPDF?(nil)
        savedPDF = nil
    }

    func runInPage(_ expression: String) { send("pageScript", ["expression": expression]) }
    func pauseMedia() { send("pageScript", ["expression": "document.querySelectorAll('video, audio').forEach(m => m.pause())", "frames": true]) }

    func offersCallWindow() async -> Bool {
        await evaluate("!document.dispatchEvent(new Event('vega-call-window', { cancelable: true }))", world: "vega-call") as? Bool ?? false
    }

    /// The tab is left, or shown again: the site's own call window opens, or goes.
    func leaveCall() { send("pageScript", ["expression": "window.__vegaLeaveCall?.()", "gesture": true]) }
    /// The page's biggest playing video in Chromium's own picture-in-picture window, or back in the page.
    func setPiP(_ on: Bool) {
        send("pageScript", ["gesture": true, "expression": on ? """
            (() => {
                const area = v => v.clientWidth * v.clientHeight;
                const v = [...document.querySelectorAll('video')].filter(v => v.readyState > 1 && !v.disablePictureInPicture)
                    .sort((a, b) => (a.paused - b.paused) || (area(b) - area(a)))[0];
                if (v) v.requestPictureInPicture().catch(() => {});
            })()
            """ : "if (document.pictureInPictureElement) document.exitPictureInPicture()"])
    }
    func returnToCall() {
        CallWindowAsk.close(for: id)
        runInPage("window.documentPictureInPicture?.window?.close(); if (document.pictureInPictureElement) document.exitPictureInPicture()")
    }

    func stopFinding() {
        found = nil
        send("find", ["text": ""])
    }
    /// Both engines' cookies made the same now, not at the next load: a page left open (Gmail) renews its sign-in for
    /// hours. Before its first load there is nothing to add to what it was made with.
    func shareCookies() async {
        guard loaded else { return }
        guard let all = await engine?.webKitCookies(cookies, profile), loaded, let engine else { return }
        send("cookies", engine.changes(all, profile))
        let ask = UUID()
        await withCheckedContinuation { done in
            sharing[ask] = done
            // A helper that does not answer never holds up the switch.
            Task { [weak self] in try? await Task.sleep(for: .seconds(1)); self?.sharing.removeValue(forKey: ask)?.resume() }
        }
    }
    private func sharedCookies() { sharing.values.forEach { $0.resume() }; sharing = [:] }
    private var sharing: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var loaded = false

    func close() {
        if created { engine?.remove(self) }
        created = false
        loaded = false
        sharedCookies()
        finishScripts()
        fullScreen?.leave()
        view.holdsPointer = false
    }

    func received(_ event: String, _ message: [String: Any]) {
        guard let session, event == "closed" || session.storeWindow !== self else { return }
        switch event {
        case "layer":
            if let context = message["contextId"] as? UInt32 { view.show(context: context); view.place() }
        case "bars":
            view.bars = message["height"] as? CGFloat ?? 0
        case "drag":
            view.beginDrag(message)
        case "dragAnswer":
            view.dragAnswer = NSDragOperation(rawValue: message["operation"] as? UInt ?? 0)
        case "title":
            if let title = message["title"] as? String { session.chromiumTitled(title) }
        case "state":
            if let address = message["url"] as? String, let url = URL(string: address), url != session.url {
                // Asked for again once this page's own cookies are read ("cookies").
                if PageSession.isGoogleCookieError(url) { refused = session.url }
                session.url = url
                session.chromiumCommitted()
                view.swipeSettled()
            }
            let loading = message["loading"] as? Bool ?? false
            if loading { offerCandidate() } else { authTries = [:] }
            if !loading, session.loadingState == .didStartProvisionalNavigation { session.chromiumLoadFinished() }
            session.loadingState = loading ? .didStartProvisionalNavigation : .didFinish
        case "progress":
            session.chromiumProgress = message["value"] as? Double ?? 0
        case "history":
            guard let pages = message["pages"] as? [[String: Any]], let current = message["current"] as? Int else { return }
            session.chromiumMoved(pages.map { page in
                ChromiumHistory.Page(id: page["id"] as? Int ?? 0, url: (page["url"] as? String).flatMap(URL.init), title: page["title"] as? String ?? "")
            }, current: current)
        case "popup":
            // Every new tab or window a Chromium page opens is Vega's (owner, 2026-12-16), in WebKit or Chromium by its site.
            // shortcut: a scripted pop-up opens as a tab, without its opener; adopting Chromium's own is step (d).
            guard let address = message["url"] as? String, let url = URL(string: address),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
            if message["preview"] as? Bool == true { return session.previewFromChromium(url) }
            let incognito = message["incognito"] as? Bool == true
            if incognito || message["window"] as? Bool == true, let open = engine?.openInNewWindow { open(url, session, incognito || session.isPrivate) }
            else { session.openInNewTab(url, foreground: message["background"] as? Bool != true) }
        case "cookies":
            // The loaded page's site's cookies come back for WebKit, so sign-ins go both ways and the newest is the one shared.
            // "passed": of a site a sign-in went through on its way here (YouTube, on the way to Gmail).
            if message["first"] == nil, message["passed"] == nil { loaded = true }
            guard let host = message["host"] as? String ?? session.url.host?.lowercased(), let list = message["cookies"] as? [[String: Any]] else { return }
            let site = PublicSuffixList.shared.registrable(host)
            let ours = { (domain: String) in
                let bare = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
                return !bare.isEmpty && (host == bare || PublicSuffixList.shared.registrable(bare) == site)
            }
            let found: [HTTPCookie] = list.compactMap { c in
                guard let name = c["name"] as? String, let value = c["value"] as? String, let domain = c["domain"] as? String,
                      ours(domain) else { return nil }
                var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .domain: domain,
                                                               .path: c["path"] as? String ?? "/"]
                if c["secure"] as? Bool == true { properties[.secure] = "TRUE" }
                if c["httpOnly"] as? Bool == true { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
                if let expires = c["expires"] as? Double, expires > 0 { properties[.expires] = Date(timeIntervalSince1970: expires) }
                switch c["sameSite"] as? String {
                case "strict": properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteStrict.rawValue
                case "lax": properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteLax.rawValue
                default: break
                }
                return HTTPCookie(properties: properties)
            }
            guard let (new, gone) = engine?.shared[profile, default: ChromiumCookies()].toWebKit(found, ours: ours) else { return }
            Task { [self, cookies, profile, weak engine] in
                for cookie in new { await cookies.setCookie(cookie) }
                // An older helper leaves out the site's other hosts, which are then not gone.
                for cookie in message["whole"] as? Bool == true && !gone.isEmpty ? await cookies.allCookies() : []
                    where gone[.init(cookie)] == cookie.value && ChromiumCookies.partition(cookie) == nil { await cookies.deleteCookie(cookie) }
                if !new.isEmpty { engine?.shared[profile]?.confirm(await cookies.allCookies().filter { ChromiumCookies.partition($0) == nil }) }
                engine?.saveShared(profile)
                if message["first"] == nil, message["passed"] == nil, let session = self.session, PageSession.isGoogleCookieError(session.url) {
                    PageSession.googleRefusedCookies?(session, refused ?? session.url)
                }
                if message["asked"] as? Bool == true { self.sharedCookies() }
            }
        case "menu":
            // After this message is handled: without VoiceOver's menu, which waits in a run loop of its own.
            DispatchQueue.main.async { [weak self] in self?.showMenu(message) }
        case "dialog":
            session.chromiumDialog(message["kind"] as? String ?? "alert", message: message["message"] as? String ?? "",
                                   defaultText: message["default"] as? String ?? "", host: message["host"] as? String ?? "",
                                   over: view) { [weak self] ok, text in self?.send("dialog", ["ok": ok, "text": text ?? ""]) }
        case "auth":
            signIn(message)
        case "capture":
            capture(message)
        case "capturing":
            isCapturing = message["on"] as? Bool == true
        case "grant":
            grant(message)
        case "loading":
            // A page's request waits for Vega's rules for it.
            guard let request = message["requestId"] as? String else { return }
            let answer = (message["url"] as? String).flatMap(URL.init(string:)).map {
                session.chromiumLoad(of: $0, method: message["httpMethod"] as? String ?? "GET", clicked: message["clicked"] as? Bool == true)
            } ?? [:]
            send("answerLoad", answer.merging(["requestId": request]) { $1 })
        case "external":
            guard let address = message["url"] as? String, let url = URL(string: address) else { return }
            session.openInApp(url, host: message["host"] as? String ?? "", clicked: false, gesture: message["gesture"] as? Bool == true,
                              mainFrame: message["main"] as? Bool == true, over: view)
        case "fullscreen":
            message["on"] as? Bool == true ? enterFullScreen() : fullScreen?.leave()
        case "pointerLock":
            view.holdsPointer = message["on"] as? Bool == true
        case "front":
            engine?.showTab?(session)
        case "share":
            share(message)
        case "permissions":
            // A question of Chrome's own (an extension wants more, a site wants to change a file): its words, in Vega's dialog.
            guard let window = ChromiumExtensionPopup.asking ?? view.window else { return send("permissions", ["allow": false]) }
            let alert = VegaAlert()
            alert.messageText = message["title"] as? String ?? ""
            alert.informativeText = (message["lines"] as? [String] ?? []).joined(separator: "\n")
            let name = { (key: String, usual: String) in (message[key] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? usual }
            alert.symbol = "puzzlepiece.extension"
            alert.addButton(withTitle: name("yes", "Allow"))
            alert.addButton(withTitle: name("no", "Don\u{2019}t Allow"))
            alert.beginSheetModal(for: window) { [weak self] in self?.send("permissions", ["allow": $0 == .alertFirstButtonReturn]) }
        case "scriptResult":
            if let id = message["id"] as? Int, let done = scripts.removeValue(forKey: id) {
                done.resume(returning: message["value"] is NSNull ? nil : message["value"])
            }
        case "find":
            // Answered per update, while the search is the current one: the count and the match come separately.
            if let count = message["count"] as? Int, count >= 0 { matches.count = count }
            if let current = message["index"] as? Int, current > 0 { matches.current = current }
            if selectFirst, matches.count > 0, matches.current == 0, message["count"] as? Int ?? -1 >= 0 {
                selectFirst = false
                return send("find", ["text": findText, "backward": false, "next": true])
            }
            found?(.success((matches.count, matches.current)))
        case "commit":
            // Chromium's own error page loading is not a new page: Vega's stays over it.
            guard let address = message["url"] as? String, !address.hasPrefix("chrome-error:") else { break }
            session.chromiumLoadStarted(notToStore: message["noStore"] as? Bool ?? true)
            isCapturing = false
            sendBlocking(URL(string: address)?.host)
            captureGrants = []
            // Vega's level for the site: Chromium's own per-site zoom would differ.
            zoom = engine?.savedZoom?(URL(string: address)?.host(), session.isPrivate) ?? 1
            send("popups", ["allow": session.chromiumAllowsPopups])
            view.sendShown(again: true)
        case "error":
            if let address = message["url"] as? String, let url = URL(string: address), let code = message["code"] as? Int {
                session.chromiumLoadFailed(code: code, name: message["text"] as? String ?? "", url: url)
            }
        case "printed":
            printPDF(message["path"] as? String)
        case "file":
            chooseFiles(message)
        case "password":
            // The password script's request, from its own world in the page; Vega's handler checks the frame's origin.
            guard let request = message["request"] as? [String: Any], let ask = request["id"] as? Int,
                  let context = message["context"] as? Int else { break }
            passwordContext = context
            if let handler = request["to"] as? String, handler != "vegaPasswords" {
                let value = session.chromiumScriptMessage(to: handler, request["msg"] ?? NSNull(), host: request["host"] as? String ?? "")
                return send("passwordReply", ["id": ask, "context": context, "value": value ?? NSNull()])
            }
            let body = request["msg"] as? [String: Any]
            switch body?["op"] as? String {
            case "candidate":
                candidate = body?["p"] == nil ? nil : (request, Date())
                if session.loadingState == .didStartProvisionalNavigation { offerCandidate() }  // It came after the load began.
            case "submit": candidate = nil
            default: break
            }
            PasswordBridge.answer(request["msg"] ?? NSNull(), scheme: request["scheme"] as? String ?? "",
                                  host: request["host"] as? String ?? "", session: session) { [weak self] value in
                self?.send("passwordReply", ["id": ask, "context": context, "value": value ?? NSNull()])
            }
        case "notify":
            guard let request = message["request"] as? [String: Any], let id = request["id"] as? Int,
                  let body = request["msg"] as? [String: Any], let url = (message["url"] as? String).flatMap(URL.init(string:)) else { return }
            if body["op"] as? String == "print" {  // The page's own print(), one at a time and only where it shows.
                send("notifyReply", ["id": id, "value": NSNull()])
                if printPath == nil, let window = view.window, window.attachedSheet == nil { print() }
                return
            }
            if body["op"] as? String == "media" {
                send("notifyReply", ["id": id, "value": NSNull()])
                return session.chromiumMedia(playing: body["playing"] as? Bool == true, sound: body["sound"] as? Bool == true,
                                             video: body["video"] as? Bool == true, picture: body["picture"] as? Bool == true)
            }
            if body["op"] as? String == "reader" {
                send("notifyReply", ["id": id, "value": NSNull()])
                return session.chromiumReader(open: body["on"] as? Bool == true)
            }
            if body["op"] as? String == "unsent" {
                send("notifyReply", ["id": id, "value": NSNull()])
                return session.chromiumUnsent(in: body["frame"] as? String ?? "", body["dirty"] as? Bool == true)
            }
            if body["op"] as? String == "zoom" {
                send("notifyReply", ["id": id, "value": NSNull()])
                return zoomAnswered(used: body["used"] as? Bool == true)
            }
            if body["op"] as? String == "swipe" {
                send("notifyReply", ["id": id, "value": NSNull()])
                return view.swipeAnswered(contentMovesRight: body["right"] as? Bool != true, free: body["free"] as? Bool == true)
            }
            if let op = body["op"] as? String, op == "installed" || op == "install" {
                let answer = { [weak self] (yes: Bool) in self?.send("notifyReply", ["id": id, "value": yes]) ?? () }
                if op == "installed" { return answer(WebAppWindow.isInstalled(url, for: session)) }
                Task { answer(await WebAppWindow.install(from: self, at: url)) }
                return
            }
            session.chromiumNotification(body, url: url) { [weak self] value in
                self?.send("notifyReply", ["id": id, "value": value ?? NSNull()])
            }
        case "closed":
            let byPage = created  // Vega's own close clears it first.
            created = false
            finishScripts()
            engine?.forget(id)
            if byPage { session.chromiumPageClosed() }
        case "popupTab":
            adoptPopup(message)
        case "popupRefused":
            session.chromiumPopupRefused(message["url"] as? String ?? "")
        default: break
        }
    }

    /// A login just sent and the page moving on: offer to save it, as WebKit's script does when its page hides.
    private func offerCandidate() {
        guard let (request, at) = candidate, Date().timeIntervalSince(at) < 10 else { return }
        candidate = nil
        var submit = request["msg"] as? [String: Any] ?? [:]
        submit["op"] = "submit"
        PasswordBridge.answer(submit, scheme: request["scheme"] as? String ?? "", host: request["host"] as? String ?? "",
                              session: session) { _ in }
    }

    /// Vega's right-click menu: a WebKit page's rows for what was clicked. A text field keeps Chromium's editing rows.
    private func showMenu(_ m: [String: Any]) {
        guard let session, let webView = session.webView as? FocusableWKWebView, view.window != nil else {
            return send("menu", ["id": -1])
        }
        let menu: NSMenu
        if m["editable"] as? Bool == true {
            menu = ChromiumPageView.build(m["items"] as? [[String: Any]] ?? []) { [weak self] in self?.send("menu", ["id": $0]) }
            for (title, key) in [("Cut", "x"), ("Copy", "c"), ("Paste", "v")] {
                menu.items.first { $0.title == title }?.showKeys(key, .command)
            }
            if let context = passwordContext {
                menu.addItem(.separator())
                menu.addItem(HandlerMenuItem(title: "Passwords\u{2026}") { [weak self] _ in self?.send("showPasswords", ["context": context]) })
            }
        } else {
            var parts: [WebContextMenuPayload] = []
            if let link = (m["link"] as? String).flatMap(URL.init(string:)), link.scheme != nil { parts.append(.link(url: link)) }
            if let image = m["image"] as? String, !image.isEmpty { parts.append(.image(resource: image)) }
            if let text = m["selection"] as? String, !text.isEmpty { parts.append(.textSelection(text: text)) }
            let payload: WebContextMenuPayload = parts.isEmpty ? .page(url: session.url) : parts.count == 1 ? parts[0] : .multiple(parts)
            // WebKit's own rows, done here: Copy Image by Chromium, Share by the system's list.
            let copyImage = HandlerMenuItem(title: "Copy Image") { [weak self] _ in self?.send("menu", ["copyImage": true]) }
            copyImage.identifier = .webKitCopyImage
            let shared = payload.linkURL ?? payload.imageURL ?? session.url
            let share = HandlerMenuItem(title: "Share\u{2026}") { _ in VegaShareButton.share(shared) }
            share.identifier = .webKitSharing
            // The rows are taken from this menu and put back in it, as WebKit's menu does: an item is in one menu at a time.
            menu = NSMenu()
            let at = CGPoint(x: m["x"] as? Double ?? 0, y: m["y"] as? Double ?? 0)
            let inspect = HandlerMenuItem(title: "Inspect Element") { [weak self] _ in self?.showDevTools(at: at) }
            inspect.identifier = .webKitInspectElement
            menu.items = [copyImage, share, inspect]
            menu.items = WebContextMenuItem.buildMenuItems(for: payload, on: webView, baseMenu: menu)
        }
        view.show(menu, x: m["x"] as? Double ?? 0, y: m["y"] as? Double ?? 0)
    }

    /// A pop-up Chromium opened from this page: a new tab of Vega's showing it, so it keeps its opener.
    private func adoptPopup(_ m: [String: Any]) {
        guard let session, let engine, let child = m["child"] as? String else { return }
        let url = URL(string: m["url"] as? String ?? "") ?? URL(string: "about:blank")!
        var page: ChromiumTabPage?
        if session.isWebApp { _ = engine.frontWindow?(session) }  // Its tabs open in a browser window.
        // An extension store shows in WebKit, and the site keeps its window: Remote Desktop's Install fails without one.
        let opened = session.openChromiumPopup(url: url, sized: m["sized"] as? Bool == true, store: WebStoreScriptHandler.store(for: url) != nil,
                                               foreground: m["background"] as? Bool != true) { tab in
            let made = ChromiumTabPage(session: tab, profile: profile, cookies: cookies, engine: engine, adopting: child, showing: url)
            page = made
            return made
        }
        if opened, let page { engine.adopt(page) } else { engine.send(["method": "close", "tab": child]) }
    }

    /// Camera or microphone: the site's saved answer, else Vega asks once for this page. Chromium asks twice, its
    /// permission prompt and then the devices, so the second finds the first's yes.
    private func capture(_ m: [String: Any]) {
        let camera = m["camera"] as? Bool == true, microphone = m["microphone"] as? Bool == true
        let reply: (Bool) -> Void = { [weak self] allow in
            var answer: [String: Any] = ["allow": allow]
            answer["prompt"] = m["prompt"]
            self?.send("capture", answer)
        }
        guard let session, let host = URL(string: m["origin"] as? String ?? "")?.host() else { return reply(false) }
        // The site may; macOS decides for Vega. Chromium's own question to macOS is in the part Vega's answer replaces, so a
        // Mac never asked gave the site a dead camera and a silent microphone.
        let allow: () -> Void = { [weak self] in
            Task { @MainActor in
                let blocked = await Self.blockedByMac(camera: camera, microphone: microphone)
                reply(blocked == nil)
                if let blocked {
                    let camera = blocked == .video
                    self?.explainMacBlock(camera ? "camera" : "microphone", pane: camera ? "Camera" : "Microphone", name: camera ? "Camera" : "Microphone")
                }
            }
        }
        if let decided = session.chromiumCaptureDecision(camera: camera, microphone: microphone, host: host) { return decided ? allow() : reply(false) }
        let asked = "\(host) \(camera) \(microphone)"
        if captureGrants.contains(asked) { return allow() }
        guard let alerts = session.controller?.alerts else { return reply(false) }
        let what = camera && microphone ? "camera and microphone" : camera ? "camera" : "microphone"
        alerts.presentQuestion("Allow your \(what)?", detail: host,
                               allowTitle: "Allow", denyTitle: "Don\u{2019}t Allow", over: view) { [weak self] allowed in
            if allowed {
                self?.captureGrants.insert(asked)
                session.chromiumCaptureAllowed(camera: camera, microphone: microphone, host: host)
                allow()
            } else { reply(false) }
        }
    }

    // MARK: Full screen

    private var fullScreen: ChromiumFullScreen?
    var isFullScreen: Bool { fullScreen != nil }

    private func enterFullScreen() {
        // Only what the person is looking at.
        guard fullScreen == nil, let session, view.window?.isVisible == true, !session.isAgentPage else { return send("exitFullscreen") }
        fullScreen = ChromiumFullScreen(view) { [weak self] in
            guard let self else { return }
            fullScreen = nil
            send("exitFullscreen")
            session.controller?.refreshWindows(showing: session.itemID)
        }
    }

    // MARK: Zoom keys

    /// Zoom keys the page has not answered for yet, oldest first.
    private var zoomKeys: [NSEvent] = []

    /// Gives the page a zoom key. Left by it, it comes back to Vega's shortcuts, as WebKit sends it back. No answer
    /// (a page of Chrome's own) counts as left.
    func offerZoom(_ event: NSEvent) {
        zoomKeys.append(event)
        view.keyDown(with: event)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if self?.zoomKeys.contains(where: { $0 === event }) == true { self?.zoomAnswered(used: false) }
        }
    }
    private func zoomAnswered(used: Bool) {
        guard !zoomKeys.isEmpty else { return }
        let event = zoomKeys.removeFirst()
        if !used { NSApp.sendEvent(event) }
    }

    // MARK: What a site may do

    private var granted: Set<String> = []

    /// A site asks for something of Chrome's: Vega asks the person. A no is not kept, so it can be asked again.
    private func grant(_ m: [String: Any]) {
        guard let prompt = m["prompt"], let kinds = m["kinds"] as? [String] else { return }
        let reply: (Bool) -> Void = { [weak self] in self?.send("grant", ["prompt": prompt, "allow": $0, "once": kinds.contains("location")]) }
        guard let session, !session.isQuiet, !session.isAgentPage, let alerts = session.controller?.alerts,
              let host = URL(string: m["origin"] as? String ?? "")?.host() else { return reply(false) }
        let allow: () -> Void = { [weak self] in
            guard kinds.contains("location") else { return reply(true) }
            Task { @MainActor in
                switch await ChromiumLocation.shared.ask() {
                case .place(let place):
                    self?.send("location", ["latitude": place.coordinate.latitude, "longitude": place.coordinate.longitude, "accuracy": max(place.horizontalAccuracy, 1)])
                case .blocked:
                    reply(false)
                    self?.explainMacBlock("location", pane: "LocationServices", name: "Location Services")
                    return
                case .unknown: self?.send("location")
                }
                reply(true)
            }
        }
        let asked = host + kinds.joined()
        if granted.contains(asked) { return allow() }
        let whats = ["location": "see your location", "clipboard": "see what you copied", "downloads": "download several files",
                     "network": "reach your network", "storage": "use its cookies here", "fonts": "see this Mac\u{2019}s fonts",
                     "screens": "place windows on your screens", "idle": "know when you use this Mac", "midi": "use your music devices",
                     "pointer": "hold your pointer", "keyboard": "take every key you press", "files": "change the files you picked"]
        alerts.presentQuestion("Let it \(kinds.compactMap { whats[$0] }.joined(separator: " and "))?", detail: host,
                               allowTitle: "Allow", denyTitle: "Don\u{2019}t Allow", over: view) { [weak self] allowed in
            if allowed { self?.granted.insert(asked); allow() } else { reply(false) }
        }
    }

    /// Asks macOS for what it has not decided yet, and answers what it blocks. The helper is Vega's as macOS sees it.
    private static func blockedByMac(camera: Bool, microphone: Bool) async -> AVMediaType? {
        for type in (camera ? [AVMediaType.video] : []) + (microphone ? [.audio] : []) where await !AVCaptureDevice.requestAccess(for: type) { return type }
        return nil
    }

    private func explainMacBlock(_ what: String, pane: String, name: String) {
        session?.controller?.alerts?.presentQuestion(
            "macOS blocks the \(what)",
            detail: "Turn on Vega under \(name), then reload",
            allowTitle: "Open Settings", denyTitle: "Not Now", over: view) { open in
            guard open, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") else { return }
            NSWorkspace.shared.open(url)
        }
    }

    /// A page asks to share the screen: Vega asks for what, then macOS's own picker opens on that (as for WebKit).
    /// Asked each time, as a share is never remembered; a page nobody sees, or an agent's, gets none. In a call window the
    /// page is seen while another tab is open: the question comes over that one.
    private func share(_ m: [String: Any]) {
        let answer: ([String: Any]) -> Void = { [weak self] in self?.send("share", $0) }
        guard let engine, let session, !session.isQuiet, !session.isAgentPage,
              let window = view.window ?? (m["call"] as? Bool == true ? engine.frontWindow?(session) : nil),
              let host = URL(string: m["origin"] as? String ?? "")?.host() else { return answer([:]) }
        ChromiumShare.shared.ask(for: self, tabs: engine.shareable(to: self), host: host, audio: m["audio"] as? Bool == true,
                                 hiding: engine.helperID, over: window, answer: answer)
    }

    /// The same Vega profile, or the same private window.
    func sharesProfile(_ other: ChromiumTabPage) -> Bool {
        profile == other.profile && session?.isPrivate == other.session?.isPrivate
    }

    /// The page as it last showed, for the share picker.
    func takePicture(_ done: @escaping (NSImage?) -> Void) {
        Task { done(await pictureAsShown()) }
    }

    /// A site's sign-in (HTTP auth) through Vega's, as for WebKit: it checks the host, offers a saved login, then asks.
    private func signIn(_ m: [String: Any]) {
        guard let request = m["requestId"] as? String else { return }
        let cancel: () -> Void = { [weak self] in self?.send("auth", ["requestId": request]) }
        guard let session, !session.isAgentPage, let delegate = session.controller?.sessionDelegate,
              let origin = URL(string: m["origin"] as? String ?? ""), let host = origin.host(), let scheme = origin.scheme
        else { return cancel() }
        let port = origin.port ?? (scheme == "https" ? 443 : 80)
        let realm = m["realm"] as? String
        let method = (m["scheme"] as? String)?.lowercased() == "digest" ? NSURLAuthenticationMethodHTTPDigest : NSURLAuthenticationMethodHTTPBasic
        let space = m["proxy"] as? Bool == true
            ? URLProtectionSpace(proxyHost: host, port: port, type: scheme == "https" ? NSURLProtectionSpaceHTTPSProxy : NSURLProtectionSpaceHTTPProxy,
                                 realm: realm, authenticationMethod: method)
            : URLProtectionSpace(host: host, port: port, protocol: scheme, realm: realm, authenticationMethod: method)
        let key = "\(host):\(port):\(realm ?? "")"
        let tries = authTries[key, default: 0]
        authTries[key] = tries + 1
        let challenge = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: tries,
                                                   failureResponse: nil, error: nil, sender: NoSender.shared)
        let asked = delegate.handleAuthenticationChallenge(challenge, for: session) { [weak self] disposition, credential in
            guard disposition == .useCredential, let user = credential?.user else { return cancel() }
            self?.send("auth", ["requestId": request, "user": user, "password": credential?.password ?? ""])
        }
        if !asked { cancel() }
    }

    /// The PDF the helper printed, in Vega's print panel over the tab; the file goes once read.
    private func printPDF(_ path: String?) {
        if path?.isEmpty != false {  // It could not be made.
            printPath = nil
            savedPDF?(nil)
            savedPDF = nil
        }
        guard let path, path == printPath else { return }
        printPath = nil
        let url = URL(fileURLWithPath: path)
        let data = try? Data(contentsOf: url)
        try? FileManager.default.removeItem(at: url)
        if let save = savedPDF { savedPDF = nil; return save(data) }
        guard let window = view.window, window.attachedSheet == nil, let data, let document = PDFDocument(data: data),
              let operation = document.printOperation(for: NSPrintInfo.shared.copy() as? NSPrintInfo, scalingMode: .pageScaleNone,
                                                      autoRotate: true) else { return }
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    /// A page's file pick, in Vega's panel over the tab; nothing chosen cancels it.
    private func chooseFiles(_ message: [String: Any]) {
        let answer: ([URL]?) -> Void = { [weak self] urls in
            if urls?.isEmpty == false { self?.session?.holdsChosenFiles = true }
            self?.send("file", ["paths": (urls ?? []).map(\.path)])
        }
        guard let session, !session.isAgentPage, let alerts = session.controller?.alerts else { return answer(nil) }
        guard message["save"] as? Bool == true else {
            let folder = message["folder"] as? Bool == true
            return alerts.presentOpenPanel(allowsMultipleSelection: message["multiple"] as? Bool == true,
                                           allowsDirectories: folder, over: view, completion: answer)
        }
        guard let window = view.window else { return answer(nil) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = message["name"] as? String ?? "Untitled"
        panel.beginSheetModal(for: window) { answer($0 == .OK ? panel.url.map { [$0] } : nil) }
    }

    func helperEnded() {
        created = false
        if session?.storeWindow === self { return }
        session?.chromiumHistory.close()
        loaded = false
        sharedCookies()
        finishScripts()
        view.show(context: 0)
        session?.loadingState = .idle
        if let session { session.chromiumLoadFailed(code: 0, name: "Chromium stopped", url: session.url) }  // Else the page is just blank.
    }

    /// A tab closed without leaving Chromium: its page goes too.
    deinit {
        let id = id
        Task { @MainActor in ChromiumEngine.shared.closeIfOpen(id) }
    }
}

/// The challenge Vega's sign-in handler takes; its answer goes back by the handler's completion, not here.
private final class NoSender: NSObject, URLAuthenticationChallengeSender {
    static let shared = NoSender()
    func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
    func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
    func cancel(_ challenge: URLAuthenticationChallenge) {}
}
