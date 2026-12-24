// Licensed under GPL-3.0. See LICENSE.
//
// Vega's store extensions on Chromium pages too (docs/CHROMIUM-PLAN.md, step g): the profile's enabled Chrome and Edge ones,
// each from the store's own package, as Vega's copy is adapted for WebKit. They keep separate settings there, and their
// buttons open the Chromium copy's pop-up over a Chromium page (ChromiumExtensionPopup). Never in a private window.

import AppKit
import Combine
import Foundation
import OSLog

@MainActor
final class ChromiumExtensions {
    static let shared = ChromiumExtensions()
    private let log = Logger(subsystem: "com.vega.browser", category: "Chromium")
    private var watching: [UUID: AnyCancellable] = [:]
    private var work: [UUID: Task<Void, Never>] = [:]
    private var given: [UUID: [Item]] = [:]
    private var returned: AnyCancellable?

    /// Extensions just went in: the welcome pages they open were shown when Vega installed them.
    private(set) var isSettling = false
    private var settle: Task<Void, Never>?
    func settled(_ message: [String: Any]) {
        if let profile = (message["profile"] as? String).flatMap(UUID.init(uuidString:)) {
            running[profile] = message["installed"] as? [[String: Any]] ?? []
        }
        settle?.cancel()
        settle = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { isSettling = false } }
    }

    /// What Chromium says it runs, by profile.
    private var running: [UUID: [[String: Any]]] = [:]
    private func row(_ id: String, _ profile: UUID) -> [String: Any]? {
        running[profile]?.first { $0["id"] as? String == id && $0["on"] as? Bool == true }
    }
    func name(of id: String, profile: UUID) -> String? { row(id, profile)?["name"] as? String }

    /// The pop-up of an extension running there; nil when it has none.
    func popup(of id: String, profile: UUID) -> URL? {
        guard let path = row(id, profile)?["path"] as? String,
              let data = try? Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent("manifest.json")),
              let manifest = try? JSONSerialization.jsonObject(with: data, options: .json5Allowed) as? [String: Any],
              let page = (manifest["action"] as? [String: Any])?["default_popup"] as? String, !page.isEmpty else { return nil }
        return URL(string: page, relativeTo: URL(string: "chrome-extension://\(id)/"))?.absoluteURL
    }

    private struct Item: Equatable { let id: String, version: String, store: ExtensionStore }

    /// A normal page of the profile opens: its extensions go along, now and as they change.
    func use(profile: UUID) {
        guard watching[profile] == nil else { return }
        let registry = ExtensionSetRegistry.shared
        let manager = registry.manager(forSet: registry.setID(forProfile: profile))
        // Once the list is in: the empty one before it would turn them all off.
        watching[profile] = manager.$installedExtensions.combineLatest(manager.$extensionsLoaded).filter(\.1)
            .map { $0.0.compactMap { item -> Item? in
                // Chromium no longer runs manifest version 2.
                guard item.isEnabled, item.manifestVersion >= 3, case .store(let store) = item.source, store != .firefox else { return nil }
                return Item(id: item.id, version: item.version, store: store)
            } }
            .removeDuplicates()
            .sink { [weak self] items in self?.sync(items, profile: profile) }
    }

    /// The profile's extension set changed, or the helper ended (no profile): asked again with the next page.
    func reset(_ profile: UUID? = nil) {
        if let profile {
            guard watching.removeValue(forKey: profile) != nil else { return }
            use(profile: profile)
        } else { (watching, running, given) = ([:], [:], [:]) }
    }

    /// The Mac's native hosts of these extensions (Chrome Remote Desktop's), where Chromium looks for them. Again when the
    /// person comes back to Vega: they may have just installed one.
    private func linkHosts() {
        let folder = ChromiumEngine.shared.dataRoot.appendingPathComponent("NativeMessagingHosts")
        let files = FileManager.default
        let hosts = NativeMessagingHandler.manifests(for: Set(given.values.joined().map { "chrome-extension://\($0.id)/" }))
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            for link in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            where (try? files.destinationOfSymbolicLink(atPath: link.path)) != hosts[link.deletingPathExtension().lastPathComponent]?.path {
                try files.removeItem(at: link)
            }
            for (name, manifest) in hosts {
                let link = folder.appendingPathComponent(name + ".json")
                if (try? files.destinationOfSymbolicLink(atPath: link.path)) == nil { try files.createSymbolicLink(at: link, withDestinationURL: manifest) }
            }
        } catch { log.error("Native hosts not in Chromium: \(error.localizedDescription, privacy: .public)") }
    }

    private func sync(_ items: [Item], profile: UUID) {
        given[profile] = items
        linkHosts()
        returned = returned ?? NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.linkHosts() } }
        work[profile]?.cancel()
        work[profile] = Task {
            var packages: [[String: String]] = []
            for item in items {
                do { packages.append(["id": item.id, "path": try await package(item).path]) }
                catch { log.error("Extension \(item.id, privacy: .public) not in Chromium: \(error.localizedDescription, privacy: .public)") }
            }
            // Nothing to add, and nothing was ever added that would need turning off.
            guard !Task.isCancelled, !packages.isEmpty || FileManager.default.fileExists(atPath: folder.path) else { return }
            isSettling = true
            ChromiumEngine.shared.send(["method": "extensions", "profile": profile.uuidString, "packages": packages])
        }
    }

    // MARK: Packages

    /// Before the helper starts, when nothing has a package open: those of extensions no longer installed go, and each
    /// other's older versions. One needed again after all is fetched again.
    func tidy() {
        let managers = ExtensionSetRegistry.shared.loadedManagers
        guard managers.allSatisfy(\.extensionsLoaded) else { return }
        var versions: [String: Set<String>] = [:]
        for item in managers.flatMap(\.installedExtensions) { versions[item.id, default: []].insert(item.version) }
        ChromiumPackage.tidy(folder, keeping: versions)
    }

    private var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.vega.browser").appendingPathComponent("ChromiumExtensions")
    }

    private func package(_ item: Item) async throws -> URL {
        // One folder per version of Vega's own copy: an update there fetches the store's newest again.
        let place = folder.appendingPathComponent(item.id).appendingPathComponent(item.version)
        if FileManager.default.fileExists(atPath: place.appendingPathComponent("manifest.json").path) { return place }
        let chromium = ChromiumEngine.shared.version ?? "158.0.0.0"
        guard let url = item.store.updateServiceURL(response: "redirect", extensionId: item.id, version: nil, prodVersion: chromium) else { throw WebStoreError.invalidURL }
        let (data, response) = try await URLSession.cookieless.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw WebStoreError.noData }
        guard let checked = CRXVerifier.verified(data, extensionID: item.id) else { throw WebStoreError.signatureInvalid }
        try await Task.detached { try ChromiumPackage.unpack(checked.zip, key: checked.key, to: place) }.value
        return place
    }
}
