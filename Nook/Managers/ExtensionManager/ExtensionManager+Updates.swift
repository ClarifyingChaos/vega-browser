// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionManager+Updates.swift
//  Nook
//
//  Automatic updates for extensions installed from the Chrome Web Store, Edge Add-ons or Firefox
//  Add-ons, and the same daily pass for Safari imports and installs from before stable IDs.
//

import AppKit
import Foundation
import os
import SwiftData

extension ExtensionManager {

    private static let updateInterval: TimeInterval = 24 * 60 * 60

    /// Whether the package's background worker was lost to the renamed build (see `ExtensionCompatPatcher`).
    static func hasLostWorker(at packagePath: String) -> Bool {
        let root = URL(fileURLWithPath: packagePath)
        guard let data = try? Data(contentsOf: root.appendingPathComponent("manifest.json")),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return ExtensionCompatPatcher.workerIsLost(manifest: manifest, packageAt: root)
    }

    /// Installs again, from its store, each extension whose background can no longer start. Its data and settings stay.
    /// One installed from a file or from Safari can only be added again by hand, so it is named in the log.
    func repairLostExtensions() {
        let broken = ((try? context.fetch(FetchDescriptor<ExtensionEntity>())) ?? [])
            .filter { $0.isEnabled && Self.hasLostWorker(at: $0.packagePath) }
            .map { (id: $0.id, store: $0.source.store, name: $0.name) }
        guard !broken.isEmpty else { return }
        Task(priority: .utility) { @MainActor [weak self] in
            for item in broken {
                guard let store = item.store else {
                    Self.logger.error("'\(item.name, privacy: .public)' cannot start its background: add it again")
                    continue
                }
                Self.logger.info("Installing '\(item.name, privacy: .public)' again: its background could not start")
                await self?.installQuietly(item.id, from: store, name: item.name)
            }
        }
    }

    /// An install from the store that never shows a sheet: one asking for more permissions is left alone.
    private func installQuietly(_ id: String, from store: ExtensionStore, name: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            installFromWebStore(
                extensionId: id, store: store,
                presenter: { _ in
                    Self.logger.info("Skipping update of '\(name, privacy: .public)': new version requests additional permissions")
                    return false
                }
            ) { result in
                if case .failure(let error) = result, !(error.isCancelled) {
                    Self.logger.error("Update failed for '\(name, privacy: .public)': \(error.localizedDescription, privacy: .public)")
                }
                continuation.resume()
            }
        }
    }

    /// Check store-installed extensions for new versions at most once a day. Runs after
    /// extensions load and when the app becomes active; there is no timer. Updates that
    /// request new permissions are skipped until the user reinstalls from the store.
    func checkForExtensionUpdatesIfDue() {
        let defaults = UserDefaults.standard
        let lastCheck = defaults.double(forKey: lastUpdateCheckKey)
        let entities = (try? context.fetch(FetchDescriptor<ExtensionEntity>())) ?? []
        // The first launch that can migrate does not wait out the day.
        let legacyWaiting = isDefaultSet && !defaults.bool(forKey: Self.migrationTriedKey)
            && entities.contains { Self.isLegacy(id: $0.id, sourceStore: $0.sourceStore) }
        guard !isIdle, !isCheckingForUpdates,
              legacyWaiting || Date().timeIntervalSince1970 - lastCheck > Self.updateInterval
        else { return }

        let candidates: [(id: String, store: ExtensionStore, version: String, name: String)] =
            entities.compactMap { entity in
                guard let store = entity.source.store else { return nil }
                return (entity.id, store, entity.version, entity.name)
            }
        guard !entities.isEmpty else { return }

        isCheckingForUpdates = true
        let checkKey = lastUpdateCheckKey

        Task(priority: .utility) { @MainActor [weak self] in
            // Stay clear of launch and activation work.
            try? await Task.sleep(for: .seconds(30))
            // Marked once the pass starts, so a quit during the wait leaves it due.
            defaults.set(Date().timeIntervalSince1970, forKey: checkKey)
            defaults.set(true, forKey: Self.migrationTriedKey)
            await self?.migrateLegacyInstalls()
            await self?.refreshSafariImports()
            for candidate in candidates {
                guard let newVersion = await WebStoreDownloader.availableUpdate(
                    extensionId: candidate.id, store: candidate.store, currentVersion: candidate.version
                ) else { continue }
                Self.logger.info("Updating '\(candidate.name, privacy: .public)' \(candidate.version, privacy: .public) -> \(newVersion, privacy: .public)")
                await self?.installQuietly(candidate.id, from: candidate.store, name: candidate.name)
            }
            self?.isCheckingForUpdates = false
        }
    }
}
