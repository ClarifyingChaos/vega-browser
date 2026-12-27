// Licensed under GPL-3.0. See LICENSE.
//
// Chromium's download, the first time someone chooses it, and its updates. Installed only when the manifest's signature,
// the file's hash and the app's code signature (Vega's own team) are all right (docs/CHROMIUM-PLAN.md, Hosting).

import AppKit
import NookDesign
import NookUI
import OSLog
import Security
import SwiftUI

@MainActor
final class ChromiumDownload {
    static let shared = ChromiumDownload()
    /// The Vega Chromium released with this Vega (release.sh checks). An older one is replaced, never started: until the new
    /// one is here, its sites open in WebKit.
    static let oldest = 10
    private static let feed = URL(string: "https://clarifyingchaos.github.io/vega-browser/chromium.json")!
    private nonisolated static let name = "Vega Chromium.app"
    private let log = Logger(subsystem: "com.vega.browser", category: "Chromium")
    private var busy = false

    enum Failure: LocalizedError {
        case unavailable, damaged
        var errorDescription: String? {
            switch self {
            case .unavailable: "Chromium isn\u{2019}t available right now. Try again later."
            case .damaged: "The download didn\u{2019}t pass Vega\u{2019}s checks, so it was removed."
            }
        }
    }

    // MARK: Installed

    private var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.vega.browser").appendingPathComponent("ChromiumEngine")
    }
    private var installed: URL { folder.appendingPathComponent(Self.name) }
    /// A checked update, waiting for Chromium to be off.
    private var waiting: URL { folder.appendingPathComponent("Next").appendingPathComponent(Self.name) }

    private static func build(of app: URL) -> Int {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        return (info?["CFBundleVersion"] as? String).flatMap(Int.init) ?? 0
    }

    private lazy var installedBuild = Self.build(of: installed)
    /// The installed helper, if this Vega can use it.
    var app: URL? { installedBuild >= Self.oldest ? installed : nil }

    /// Puts a waiting update in place. Only while the helper is off.
    func useWaiting() {
        guard FileManager.default.fileExists(atPath: waiting.path) else { return }
        do {
            try? FileManager.default.removeItem(at: installed)
            try FileManager.default.moveItem(at: waiting, to: installed)
            try? FileManager.default.removeItem(at: waiting.deletingLastPathComponent())
        } catch { log.error("Chromium update not installed: \(error.localizedDescription)") }
        installedBuild = Self.build(of: installed)
    }

    // MARK: First use

    /// Asks, downloads with progress and runs `then`. At once when Chromium is already there.
    func get(over window: NSWindow?, then: @escaping () -> Void) {
        if ChromiumEngine.shared.isAvailable { return then() }
        guard let window = window ?? NSApp.keyWindow, window.attachedSheet == nil, !busy else { return }
        busy = true
        Task {
            let manifest: ChromiumManifest
            do { manifest = try await latest() } catch { busy = false; return report(error, over: window) }
            let ask = VegaAlert()
            ask.messageText = "Download Chromium?"
            ask.informativeText = "\(Self.megabytes(manifest.size)), once"
            ask.symbol = "square.and.arrow.down"
            ask.addButton(withTitle: "Download")
            ask.addButton(withTitle: "Cancel")
            ask.beginSheetModal(for: window) { [self] response in
                guard response == .alertFirstButtonReturn else { busy = false; return }
                // The asking sheet must be gone before the next one.
                DispatchQueue.main.async { self.fetch(manifest, over: window, then: then) }
            }
        }
    }

    private func fetch(_ manifest: ChromiumManifest, over window: NSWindow, then: @escaping () -> Void) {
        let state = DownloadState(total: manifest.size)
        let sheet = VegaAlert()
        sheet.messageText = "Downloading Chromium"
        sheet.informativeText = "Opens when ready"
        sheet.symbol = "square.and.arrow.down"
        let view = NSHostingView(rootView: DownloadProgress(state: state))
        view.frame.size = CGSize(width: VegaAlert.contentWidth, height: 36)
        sheet.accessoryView = view
        sheet.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        let work = Task {
            let result: Result<Void, Error>
            do { try await install(manifest, state: state); result = .success(()) } catch { result = .failure(error) }
            busy = false
            guard !Task.isCancelled else { return }
            if let shown = window.attachedSheet { window.endSheet(shown, returnCode: .stop) }
            switch result {
            case .success: then()
            case .failure(let error): DispatchQueue.main.async { self.report(error, over: window) }
            }
        }
        sheet.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { work.cancel() } }
    }

    private func report(_ error: Error, over window: NSWindow) {
        log.error("Chromium not downloaded: \(error.localizedDescription)")
        let alert = VegaAlert()
        alert.danger = true
        alert.symbol = "exclamationmark.triangle"
        alert.messageText = "Couldn\u{2019}t get Chromium"
        alert.informativeText = error.localizedDescription
        alert.beginSheetModal(for: window)
    }

    // MARK: Updates

    /// Quietly, for someone who has Chromium: once a day at most if Vega may check for updates, and always after Vega's own.
    func update() {
        let key = "fork.chromium.checked", outdated = app == nil
        let allowed = UserDefaults.standard.object(forKey: "SUEnableAutomaticChecks") as? Bool ?? true  // Settings › Updates.
        guard installedBuild > 0, !busy, outdated || allowed && Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: key) > 86_400 else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let manifest = try await latest()
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key)
                guard manifest.build > max(installedBuild, Self.build(of: waiting)) else { return }
                try await install(manifest, state: DownloadState(total: manifest.size))
                log.notice("Chromium \(manifest.version) ready")
            } catch { log.error("Chromium update failed: \(error.localizedDescription)") }
        }
    }

    // MARK: Fetching and checking

    private func latest() async throws -> ChromiumManifest {
        var feed = Self.feed
        #if DEBUG
        if let test = UserDefaults.standard.string(forKey: "fork.chromium.feed").flatMap(URL.init(string:)) { feed = test }
        #endif
        let request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        let vega = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init) ?? 0
        guard (response as? HTTPURLResponse)?.statusCode == 200, let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              let manifest = ChromiumManifest(signed: data, key: key), manifest.build >= Self.oldest, manifest.vega <= vega else { throw Failure.unavailable }
        return manifest
    }

    private func install(_ manifest: ChromiumManifest, state: DownloadState) async throws {
        let files = FileManager.default
        let work = folder.appendingPathComponent("Download-" + UUID().uuidString)
        try files.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: work) }
        let zip = work.appendingPathComponent("Chromium.zip")
        try await download(manifest.url, to: zip, state: state)
        try await Task.detached {
            guard try manifest.matches(zip) else { throw Failure.damaged }
            let unpack = Process()
            unpack.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unpack.arguments = ["-x", "-k", zip.path, work.path]
            try unpack.run()
            unpack.waitUntilExit()
            guard unpack.terminationStatus == 0, Self.isVegas(work.appendingPathComponent(Self.name)) else { throw Failure.damaged }
        }.value
        try Task.checkCancellation()
        guard Self.build(of: work.appendingPathComponent(Self.name)) == manifest.build else { throw Failure.damaged }
        try? files.removeItem(at: waiting.deletingLastPathComponent())
        try files.createDirectory(at: waiting.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: work.appendingPathComponent(Self.name), to: waiting)
        if ChromiumEngine.shared.helperID == nil { useWaiting() }
    }

    private func download(_ url: URL, to file: URL, state: DownloadState) async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var watch: NSKeyValueObservation?
        defer { watch?.invalidate() }
        let holder = TaskHolder()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                let task = session.downloadTask(with: url) { temporary, response, error in
                    done.resume(with: Result {
                        if let error { throw error }
                        guard let temporary, (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.unavailable }
                        try FileManager.default.moveItem(at: temporary, to: file)
                    })
                }
                watch = task.observe(\.countOfBytesReceived) { task, _ in
                    let received = task.countOfBytesReceived
                    Task { @MainActor in state.received = received }
                }
                holder.task = task
                task.resume()
            }
        } onCancel: { holder.task?.cancel() }
    }

    /// Signed by the team that signed this Vega, unchanged, and Vega Chromium.
    nonisolated static func isVegas(_ app: URL) -> Bool {
        var me: SecCode?, mine: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
              SecCodeCopySigningInformation(mine, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String else { return false }
        var code: SecStaticCode?, rule: SecRequirement?
        let text = "identifier \"com.vega.chromium\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, rule) == errSecSuccess
    }

    static func megabytes(_ bytes: Int64) -> String { "\(Int((Double(bytes) / 1_000_000).rounded())) MB" }
}

private final class TaskHolder: @unchecked Sendable { var task: URLSessionTask? }

@MainActor @Observable
private final class DownloadState {
    let total: Int64
    var received: Int64 = 0
    init(total: Int64) { self.total = total }
}

private struct DownloadProgress: View {
    let state: DownloadState

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.sm) {
            ProgressView(value: Double(min(state.received, state.total)), total: Double(state.total)).progressViewStyle(.vega)
            Text(state.received < state.total ? "\(ChromiumDownload.megabytes(state.received)) of \(ChromiumDownload.megabytes(state.total))" : "Checking\u{2026}")
                .font(NookDesign.Font.secondary).foregroundStyle(.secondary).monospacedDigit()
        }
        .vegaText()
    }
}
