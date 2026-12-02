// Licensed under GPL-3.0. See LICENSE.
//
//  ProfileLockCheck.swift
//  Nook
//
//  A profile with a password opens locked, only its own password unlocks it, five wrong tries wait even after a
//  restart, and a hash that has gone keeps it shut.
//
//    swiftc -parse-as-library Packages/NookWeb/Sources/NookWeb/Passwords/ProfileLock.swift \
//           Packages/NookWeb/Checks/ProfileLockCheck.swift -o /tmp/profile-lock-check && /tmp/profile-lock-check

import Foundation

enum KeychainVault { static let keychainPrefix = "check" }

final class MemoryStore: ProfileLockStore, @unchecked Sendable {
    var kept: [UUID: PasswordHash] = [:]
    var refuses = false
    func hash(for id: UUID) -> PasswordHash? { kept[id] }
    func save(_ hash: PasswordHash, for id: UUID) -> Bool { if !refuses { kept[id] = hash }; return !refuses }
    func delete(_ id: UUID) { kept[id] = nil }
}

@main
struct ProfileLockCheck {
    @MainActor static func main() async {
        let name = "profile-lock-check", defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let store = MemoryStore(), a = UUID(), b = UUID()
        var time = Date(timeIntervalSince1970: 1_000_000)
        func fresh() -> ProfileLock { let lock = ProfileLock(defaults: defaults, store: store); lock.now = { time }; return lock }

        let hash = PasswordHash("pass", rounds: 1000)!
        precondition(hash.matches("pass") && !hash.matches("Pass") && !hash.matches(""))
        precondition(hash != PasswordHash("pass", rounds: 1000)!, "each has its own salt")

        var lock = fresh()
        precondition(!lock.isLocked(a) && !lock.isLocked(nil))
        store.refuses = true
        var saved = await lock.setPassword("secret", for: a)
        precondition(!saved && !lock.hasPassword(a), "nothing changes when the Keychain refuses")
        store.refuses = false
        saved = await lock.setPassword("abc", for: a)
        precondition(!saved, "too short")
        saved = await lock.setPassword("secret", for: a)
        precondition(saved && lock.hasPassword(a) && !lock.isLocked(a) && !lock.isLocked(b))

        lock = fresh()
        precondition(lock.isLocked(a), "it opens locked")
        saved = await lock.setPassword("other", for: a)
        precondition(!saved, "a locked one cannot be changed")
        lock.setRelock(.idle, for: a)
        precondition(lock.relock(a) == .session)
        var answer = await lock.unlock(a, password: "nope")
        precondition(answer == .wrong && lock.isLocked(a))
        answer = await lock.unlock(a, password: "secret")
        precondition(answer == .ok && !lock.isLocked(a))

        var told: Set<UUID> = []
        lock.onLock = { told = $0 }
        lock.lockAll()
        precondition(lock.isLocked(a) && told == [a])

        for _ in 0..<4 { answer = await lock.unlock(a, password: "nope"); precondition(answer == .wrong) }
        answer = await lock.unlock(a, password: "nope")
        precondition(answer == .wait(30))
        lock = fresh()
        answer = await lock.unlock(a, password: "secret")
        precondition(answer == .wait(30), "a restart does not clear the wait")
        time += 31
        answer = await lock.unlock(a, password: "secret")
        precondition(answer == .ok)

        lock.setRelock(.idle, for: a)
        time += 299; lock.lockIdle(); precondition(!lock.isLocked(a))
        lock.used(a)
        time += 299; lock.lockIdle(); precondition(!lock.isLocked(a))
        time += 2; lock.lockIdle(); precondition(lock.isLocked(a))
        answer = await lock.unlock(a, password: "secret")
        lock.windowClosed(a); precondition(!lock.isLocked(a))
        lock.setRelock(.window, for: a)
        lock.windowClosed(a); precondition(lock.isLocked(a))

        store.kept = [:]
        answer = await lock.unlock(a, password: "secret")
        precondition(answer == .wrong && lock.isLocked(a), "no hash keeps it shut")
        lock.provesOwner = { _ in false }
        var gone = await lock.removeForgotten(a, name: "A")
        precondition(!gone && lock.isLocked(a))
        lock.provesOwner = { _ in true }
        gone = await lock.removeForgotten(a, name: "A")
        precondition(gone && !lock.hasPassword(a) && !fresh().hasPassword(a))
        print("ProfileLockCheck passed")
    }
}
