// Licensed under GPL-3.0. See LICENSE.
//
//  Profile.swift
//  Nook
//
//  One space's login context: the persistent, isolated WKWebsiteDataStore keyed by the space's
//  id, plus its stats and cleanup. There is no profile as a user-facing concept; spaces own
//  their data. `TabsController.profile(forSpace:)` vends these, one per space, and a private
//  window holds an ephemeral one that is destroyed when the window closes.
//

import Foundation
import WebKit
import Observation
import OSLog

@MainActor
@Observable
public final class Profile: NSObject, Identifiable {
    public let id: UUID
    public var name: String
    public var icon: String
    public let dataStore: WKWebsiteDataStore
    // Metadata (not yet persisted)
    public var createdDate: Date = Date()
    public var lastUsed: Date = Date()
    public var isDefault: Bool { name.lowercased() == "default" }
    
    /// Whether this is an ephemeral/incognito profile (no disk persistence)
    public var isEphemeral: Bool = false
    
    // Cached stats
    public private(set) var cachedCookieCount: Int = 0
    public private(set) var cachedRecordCount: Int = 0
    public var estimatedDataSize: String { "Cookies: \(cachedCookieCount), Records: \(cachedRecordCount)" }
    public var cookieCount: Int { cachedCookieCount }
    public var hasStoredData: Bool { cachedCookieCount > 0 || cachedRecordCount > 0 }

    @ObservationIgnored private var sessionCookieSave: Task<Void, Never>?
    @ObservationIgnored private var savedSessionCookies: Data?
    /// True from a change in the cookie store until the saved copy has caught up with it. A cookie missing then was
    /// deleted on purpose (a sign-out, cleared website data), not lost, and must not be put back.
    @ObservationIgnored private var sessionCookiesChanging = false

    public init(
        id: UUID = UUID(),
        name: String = "Default Profile",
        icon: String = "person.crop.circle"
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        // A persistent store identified by the space's UUID, so it is stable across launches.
        self.dataStore = WKWebsiteDataStore(forIdentifier: id)
        super.init()
        restoreSessionCookies()
        dataStore.httpCookieStore.add(self)
    }

    /// Initialize with a custom data store (used for ephemeral profiles)
    public init(
        id: UUID = UUID(),
        name: String,
        icon: String,
        dataStore: WKWebsiteDataStore
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.dataStore = dataStore
        super.init()
    }

    // MARK: - Ephemeral Profile Factory
    /// Create a new ephemeral/incognito profile with non-persistent data store
    public static func createEphemeral() -> Profile {
        let profile = Profile(
            id: UUID(),
            name: "Incognito",
            icon: "eye.slash",
            dataStore: .nonPersistent()
        )
        profile.isEphemeral = true
        return profile
    }

    // MARK: - Validation & Stats
    public func validateDataStore() async -> Bool {
        // Basic check: store exists and is persistent
        if dataStore.isPersistent == false { return false }
        await refreshDataStoreStats()
        return true
    }

    @MainActor
    public func refreshDataStoreStats() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            dataStore.httpCookieStore.getAllCookies { cookies in
                self.cachedCookieCount = cookies.count
                cont.resume()
            }
        }
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeLocalStorage,
            WKWebsiteDataTypeIndexedDBDatabases,
            WKWebsiteDataTypeFetchCache,
            WKWebsiteDataTypeServiceWorkerRegistrations
        ]
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            self.dataStore.fetchDataRecords(ofTypes: types) { records in
                self.cachedRecordCount = records.count
                cont.resume()
            }
        }
    }

    // MARK: - Cleanup
    public func clearAllData() async {
        // Everything WebKit supports, not a hand-written list: the old one missed session
        // storage, WebSQL and the origin-private filesystem, which survived "clear all data".
        let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            self.dataStore.removeData(ofTypes: allTypes, modifiedSince: .distantPast) {
                cont.resume()
            }
        }
        await refreshDataStoreStats()
    }
    
    /// Destroys the ephemeral data store by clearing all data.
    /// This should be called before releasing an ephemeral profile to ensure
    /// all incognito data is wiped and the store can be properly deallocated.
    /// - Parameter completion: Optional completion handler called when destruction is complete
    public func destroyEphemeralDataStore(completion: (() -> Void)? = nil) {
        guard isEphemeral else {
            completion?()
            return
        }
        
        let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        
        // Clear all data from the store
        dataStore.removeData(ofTypes: allTypes, modifiedSince: .distantPast) { [weak self] in
            guard let self = self else {
                completion?()
                return
            }
            
            // Also clear cookies specifically
            self.dataStore.httpCookieStore.getAllCookies { cookies in
                for cookie in cookies {
                    self.dataStore.httpCookieStore.delete(cookie)
                }
                
                completion?()
            }
        }
    }
}

// MARK: - Session Cookies

/// WebKit keeps cookies without an expiry in memory only, so a relaunch signed people out of
/// sites like App Store Connect. Each space saves its session cookies on change and restores them
/// before its first page loads, as Chrome does with session restore.
extension Profile: WKHTTPCookieStoreObserver {
    private var sessionCookiesURL: URL {
        TabsController.defaultDirectory.deletingLastPathComponent()
            .appendingPathComponent("SessionCookies", isDirectory: true)
            .appendingPathComponent("\(id.uuidString).plist")
    }

    /// Queued on the store's connection ahead of any load, so the first page already sends them.
    fileprivate func restoreSessionCookies() {
        guard let data = try? Data(contentsOf: sessionCookiesURL),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
        else { return }
        savedSessionCookies = data
        for properties in list {
            let keyed = Dictionary(uniqueKeysWithValues: properties.map { (HTTPCookiePropertyKey($0.key), $0.value) })
            if let cookie = HTTPCookie(properties: keyed) {
                dataStore.httpCookieStore.setCookie(cookie)
            }
        }
    }

    /// Puts back a saved session cookie the store no longer has, before a page loads. WebKit holds these in the network
    /// process's memory, so one that ended while every tab of the space slept (or under memory pressure) took the
    /// sign-ins with it, and the tabs came back asking for them. Never replaces a cookie the store still has: a
    /// newer value (a rotated token) must win over the copy on disk.
    public func reapplyMissingSessionCookies() {
        guard !isEphemeral, !sessionCookiesChanging,
              let data = savedSessionCookies ?? (try? Data(contentsOf: sessionCookiesURL)),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]],
              !list.isEmpty
        else { return }
        let saved: [HTTPCookie] = list.compactMap { properties in
            let keyed = Dictionary(uniqueKeysWithValues: properties.map { (HTTPCookiePropertyKey($0.key), $0.value) })
            return HTTPCookie(properties: keyed)
        }
        let store = dataStore.httpCookieStore
        store.getAllCookies { current in
            let have = Set(current.map { "\($0.domain)|\($0.path)|\($0.name)" })
            for cookie in saved where !have.contains("\(cookie.domain)|\(cookie.path)|\(cookie.name)") {
                store.setCookie(cookie)
            }
        }
    }

    /// Writes the saved copy now, for a removal that must not wait: the app may be quitting.
    func saveSessionCookiesNow() async {
        guard !isEphemeral else { return }
        sessionCookieSave?.cancel()
        let cookies = await dataStore.httpCookieStore.allCookies()
        writeSessionCookies(cookies.filter(\.isSessionOnly))
        sessionCookiesChanging = false
    }

    public func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        // Set at once: a sign-out deletes its cookie and loads the next page well inside the second the save waits.
        sessionCookiesChanging = true
        sessionCookieSave?.cancel()
        sessionCookieSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            let cookies = await self.dataStore.httpCookieStore.allCookies()
            guard !Task.isCancelled else { return }
            self.writeSessionCookies(cookies.filter(\.isSessionOnly))
            self.sessionCookiesChanging = false
        }
    }

    private func writeSessionCookies(_ cookies: [HTTPCookie]) {
        let url = sessionCookiesURL
        guard !cookies.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            // Known empty, not unknown: a file the removal could not delete must not be read back and put in again.
            savedSessionCookies = Data()
            return
        }
        let list = cookies.compactMap { cookie in
            cookie.properties.map { Dictionary(uniqueKeysWithValues: $0.map { ($0.key.rawValue, $0.value) }) }
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0),
              data != savedSessionCookies
        else { return }
        // What is put back follows the store even if the disk write fails.
        savedSessionCookies = data
        do {
            // Login tokens: the folder is owner-only, so the moment between the atomic write and the chmod exposes nothing.
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try data.write(to: url, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "Tabs")
                .error("Saving session cookies failed: \(String(describing: error), privacy: .public)")
        }
    }
}
