// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceLock.swift
//  NookWeb
//
//  A space that hides its tabs and pages until the Mac's owner unlocks it with Touch ID or the Mac's password.
//  Like the profile lock it keeps people at this Mac out; it encrypts nothing. Which spaces lock is kept on this Mac
//  only. A locking space opens locked and locks again when the Mac sleeps or locks, or after 15 minutes unused.
//

import Foundation
import LocalAuthentication
import Observation
#if os(macOS)
import AppKit
#endif

@MainActor @Observable
public final class SpaceLock {
    public static let shared = SpaceLock()
    public static let idleSeconds: TimeInterval = 15 * 60
    private static let key = "spaceLock.spaces"

    public private(set) var locking: Set<UUID>
    private var unlocked: Set<UUID> = []
    @ObservationIgnored private var usedAt: [UUID: Date] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var now: () -> Date = Date.init
    /// The spaces that just locked, so their media can stop.
    @ObservationIgnored public var onLock: (Set<UUID>) -> Void = { _ in }
    @ObservationIgnored public var provesOwner: (_ reason: String) async -> Bool = { reason in
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        locking = Set((defaults.stringArray(forKey: Self.key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    public func hasLock(_ space: UUID?) -> Bool { space.map(locking.contains) ?? false }
    public func isLocked(_ space: UUID?) -> Bool { space.map { locking.contains($0) && !unlocked.contains($0) } ?? false }

    /// Turns the lock on and locks the space at once.
    public func add(_ space: UUID) {
        locking.insert(space)
        save()
        lock([space])
    }

    /// Only from an unlocked space: whoever turns it off has already proved they own the Mac.
    public func remove(_ space: UUID) {
        guard hasLock(space), !isLocked(space) else { return }
        locking.remove(space)
        unlocked.remove(space)
        save()
    }

    public func lockNow(_ space: UUID) { lock([space]) }

    @discardableResult
    public func unlock(_ space: UUID, name: String) async -> Bool {
        guard isLocked(space), await provesOwner("unlock the \u{201C}\(name)\u{201D} space") else { return false }
        unlocked.insert(space)
        usedAt[space] = now()
        return true
    }

    /// Being looked at, or playing a call or a video, keeps an unlocked space open.
    public func used(_ space: UUID?) { if let space, unlocked.contains(space) { usedAt[space] = now() } }

    public func lockIdle() {
        lock(unlocked.filter { now().timeIntervalSince(usedAt[$0] ?? .distantPast) >= Self.idleSeconds })
    }

    public func lockAll() { lock(unlocked) }

    private func lock(_ ids: Set<UUID>) {
        let closing = ids.intersection(locking)
        guard !closing.isEmpty else { return }
        unlocked.subtract(closing)
        onLock(closing)
    }

    private func save() { defaults.set(locking.map(\.uuidString).sorted(), forKey: Self.key) }

    #if os(macOS)
    public func followMac() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.lockAll() } }
        }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lockAll() }
        }
    }
    #endif
}
