// Licensed under GPL-3.0. See LICENSE.
//
//  ProfileLock.swift
//  NookWeb
//
//  FORK: a profile's own password. It keeps other people at this Mac out of the profile's windows; it does not
//  encrypt what the profile has on disk. Only a salted PBKDF2 hash is kept, in the Keychain. A profile opens locked
//  and locks again when the Mac sleeps or locks, and sooner if asked.
//

import CommonCrypto
import Foundation
import LocalAuthentication
import Observation
import Security
#if os(macOS)
import AppKit
#endif

@MainActor @Observable
public final class ProfileLock {
    public static let shared = ProfileLock()

    public enum Relock: String, CaseIterable, Sendable {
        case session, idle, window

        public var title: String {
            switch self {
            case .session: "Vega quits or the Mac locks"
            case .idle: "After 5 minutes away"
            case .window: "When its window closes"
            }
        }
    }

    public enum Answer: Equatable, Sendable { case ok, wrong, wait(Int) }

    public static let minimumLength = 4
    public static let idleSeconds: TimeInterval = 300
    nonisolated private static let tries = 5
    nonisolated private static let pause: TimeInterval = 30

    /// What a profile with a password has: its presence locks, so a missing hash can never open it.
    private var relocks: [UUID: Relock] = [:]
    private var unlocked: Set<UUID> = []
    @ObservationIgnored private var usedAt: [UUID: Date] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let store: ProfileLockStore
    @ObservationIgnored var now: () -> Date = Date.init
    /// Told each time a profile locks, so its windows can be shut away.
    @ObservationIgnored public var onLock: (Set<UUID>) -> Void = { _ in }
    private static let key = "profileLock.relocks", triesKey = "profileLock.tries"

    /// Asks for Touch ID or the Mac's password. Replaceable for a check. False when the Mac cannot ask.
    @ObservationIgnored public var provesOwner: (_ name: String) async -> Bool = { name in
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "remove the password of the \u{201C}\(name)\u{201D} profile")) ?? false
    }

    public init(defaults: UserDefaults = .standard, store: ProfileLockStore = KeychainProfileLockStore()) {
        self.defaults = defaults
        self.store = store
        for (id, value) in defaults.dictionary(forKey: Self.key) ?? [:] {
            if let id = UUID(uuidString: id) { relocks[id] = (value as? String).flatMap(Relock.init) ?? .session }
        }
    }

    // MARK: - Asking

    public func hasPassword(_ id: UUID?) -> Bool { id.map { relocks[$0] != nil } ?? false }
    public func isLocked(_ id: UUID?) -> Bool { id.map { relocks[$0] != nil && !unlocked.contains($0) } ?? false }
    public var anyLocked: Bool { relocks.keys.contains { !unlocked.contains($0) } }
    public func relock(_ id: UUID) -> Relock { relocks[id] ?? .session }

    public func setRelock(_ relock: Relock, for id: UUID) {
        guard relocks[id] != nil, !isLocked(id) else { return }
        relocks[id] = relock
        save()
    }

    /// Whether `password` is the profile's. Five wrong ones in a row cost 30 seconds each time.
    public func check(_ password: String, for id: UUID) async -> Answer {
        let left = waiting(id)
        if left > 0 { return .wait(left) }
        // Counted before the slow part, so guesses sent together all count.
        let count = record(id).count + 1
        setRecord(id, count: count, until: count % Self.tries == 0 ? now().addingTimeInterval(Self.pause) : nil)
        let store = store
        let ok = await Task.detached { store.hash(for: id)?.matches(password) ?? false }.value
        if ok { setRecord(id, count: 0, until: nil); return .ok }
        let wait = waiting(id)
        return wait > 0 ? .wait(wait) : .wrong
    }

    /// Seconds before another try is allowed.
    public func waiting(_ id: UUID) -> Int {
        guard let until = record(id).until else { return 0 }
        // A clock set back must not hold the profile shut for longer than the pause.
        return max(0, Int(min(until.timeIntervalSince(now()), Self.pause).rounded(.up)))
    }

    // MARK: - Changing

    public func unlock(_ id: UUID, password: String) async -> Answer {
        let answer = await check(password, for: id)
        if answer == .ok { opened(id) }
        return answer
    }

    /// Sets or replaces the password and leaves the profile open. False when the Keychain refused: nothing changed.
    /// Replacing one asks for the old one first (`check`).
    public func setPassword(_ password: String, for id: UUID) async -> Bool {
        guard password.count >= Self.minimumLength, !isLocked(id) else { return false }
        let store = store
        guard await Task.detached(operation: { PasswordHash(password).map { store.save($0, for: id) } ?? false }).value else { return false }
        if relocks[id] == nil { relocks[id] = .session }
        opened(id)
        setRecord(id, count: 0, until: nil)
        save()
        return true
    }

    /// Takes the password off; also for a deleted profile. The caller has checked the password or the Mac's owner.
    public func remove(_ id: UUID) {
        relocks[id] = nil
        unlocked.remove(id)
        setRecord(id, count: 0, until: nil)
        save()
        store.delete(id)
    }

    /// A forgotten password goes once the Mac's owner proves it is them.
    public func removeForgotten(_ id: UUID, name: String) async -> Bool {
        guard await provesOwner(name) else { return false }
        remove(id)
        return true
    }

    // MARK: - Locking again

    public func lockAll() { lock(Set(relocks.keys)) }

    /// A profile's last window closed.
    public func windowClosed(_ id: UUID) { if relock(id) == .window { lock([id]) } }

    /// The person is using this profile now.
    public func used(_ id: UUID) { if unlocked.contains(id) { usedAt[id] = now() } }

    public func lockIdle() {
        lock(Set(relocks.filter { $0.value == .idle }.keys.filter {
            now().timeIntervalSince(usedAt[$0] ?? .distantPast) >= Self.idleSeconds
        }))
    }

    private func lock(_ ids: Set<UUID>) {
        let closing = ids.intersection(unlocked)
        guard !closing.isEmpty else { return }
        unlocked.subtract(closing)
        onLock(closing)
    }

    private func opened(_ id: UUID) {
        unlocked.insert(id)
        usedAt[id] = now()
    }

    #if os(macOS)
    /// Locks with the Mac: on sleep, screen lock, or another user taking over.
    public func followMac() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(macLocked), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(macLocked), name: Notification.Name("com.apple.screenIsLocked"),
                                                            object: nil, suspensionBehavior: .deliverImmediately)
    }

    @objc private func macLocked() { lockAll() }
    #endif

    // MARK: - Kept

    private func save() {
        defaults.set(Dictionary(uniqueKeysWithValues: relocks.map { ($0.key.uuidString, $0.value.rawValue) }), forKey: Self.key)
    }

    /// Wrong tries outlive a restart, or quitting would clear the pause.
    private func record(_ id: UUID) -> (count: Int, until: Date?) {
        let kept = (defaults.dictionary(forKey: Self.triesKey)?[id.uuidString] as? [String: Any]) ?? [:]
        return (kept["count"] as? Int ?? 0, kept["until"] as? Date)
    }

    private func setRecord(_ id: UUID, count: Int, until: Date?) {
        var all = defaults.dictionary(forKey: Self.triesKey) ?? [:]
        var kept: [String: Any] = ["count": count]
        kept["until"] = until
        all[id.uuidString] = count == 0 ? nil : kept
        defaults.set(all, forKey: Self.triesKey)
    }
}

// MARK: - The hash

/// PBKDF2-HMAC-SHA256 of a password, under its own random salt.
public struct PasswordHash: Codable, Equatable, Sendable {
    let salt: Data
    let rounds: UInt32
    let hash: Data

    public init?(_ password: String, rounds: UInt32 = 600_000) {
        var salt = Data(count: 16)
        guard salt.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }) == errSecSuccess,
              let hash = Self.derive(password, salt, rounds) else { return nil }
        self.salt = salt
        self.rounds = rounds
        self.hash = hash
    }

    public func matches(_ password: String) -> Bool {
        guard hash.count == 32, let other = Self.derive(password, salt, rounds) else { return false }
        // Every byte is compared, so the time taken tells nothing.
        return zip(hash, other).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func derive(_ password: String, _ salt: Data, _ rounds: UInt32) -> Data? {
        // The same text typed on another keyboard can be other bytes.
        let bytes = Array(password.precomposedStringWithCanonicalMapping.utf8).map(CChar.init(bitPattern:))
        var out = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes {
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), bytes, bytes.count, $0.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
        }
        return status == kCCSuccess ? Data(out) : nil
    }
}

/// Where the hashes are kept.
public protocol ProfileLockStore: Sendable {
    func hash(for id: UUID) -> PasswordHash?
    func save(_ hash: PasswordHash, for id: UUID) -> Bool
    func delete(_ id: UUID)
}

/// Generic Keychain items of this Mac only, beside the saved passwords.
public struct KeychainProfileLockStore: ProfileLockStore {
    public init() {}

    private func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "\(KeychainVault.keychainPrefix).profile-lock",
         kSecAttrAccount as String: id.uuidString]
    }

    public func hash(for id: UUID) -> PasswordHash? {
        var query = query(id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(PasswordHash.self, from: data)
    }

    public func save(_ hash: PasswordHash, for id: UUID) -> Bool {
        guard let data = try? JSONEncoder().encode(hash) else { return false }
        let update = SecItemUpdate(query(id) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard update == errSecItemNotFound else { return update == errSecSuccess }
        var add = query(id)
        add[kSecValueData as String] = data
        add[kSecAttrLabel as String] = "Vega profile password"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    public func delete(_ id: UUID) { SecItemDelete(query(id) as CFDictionary) }
}
