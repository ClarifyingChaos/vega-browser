// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceLockCheck.swift
//  Nook
//
//  A locking space opens locked, only proof of the Mac's owner unlocks it, it locks again when unused or asked,
//  and its lock comes off only while it is open.
//
//    swiftc -parse-as-library Packages/NookWeb/Sources/NookWeb/Passwords/SpaceLock.swift \
//           Packages/NookWeb/Checks/SpaceLockCheck.swift -o /tmp/space-lock-check && /tmp/space-lock-check

import Foundation

@main
struct SpaceLockCheck {
    @MainActor static func main() async {
        let name = "space-lock-check", defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let a = UUID(), b = UUID()
        var owner = false, locked: Set<UUID> = []

        let lock = SpaceLock(defaults: defaults)
        lock.provesOwner = { _ in owner }
        lock.onLock = { locked.formUnion($0) }
        precondition(!lock.isLocked(a) && !lock.isLocked(nil))

        lock.add(a)
        precondition(lock.isLocked(a) && locked == [a] && !lock.isLocked(b), "added means locked now")
        lock.remove(a)
        precondition(lock.hasLock(a), "no turning it off while locked")

        let refused = await lock.unlock(a, name: "A")
        precondition(!refused && lock.isLocked(a), "no proof, stays locked")
        owner = true
        let opened = await lock.unlock(a, name: "A")
        precondition(opened && !lock.isLocked(a))

        var clock = Date()
        lock.now = { clock }
        lock.used(a)
        clock += SpaceLock.idleSeconds - 1
        lock.lockIdle()
        precondition(!lock.isLocked(a), "used recently stays open")
        clock += 2
        lock.lockIdle()
        precondition(lock.isLocked(a), "15 minutes unused locks")

        precondition(SpaceLock(defaults: defaults).isLocked(a), "a restart opens locked")

        await lock.unlock(a, name: "A")
        lock.lockAll()
        precondition(lock.isLocked(a), "the Mac sleeping locks it")
        await lock.unlock(a, name: "A")
        lock.remove(a)
        precondition(!lock.hasLock(a) && !SpaceLock(defaults: defaults).hasLock(a), "turned off, and kept off")
        print("SpaceLockCheck passed")
    }
}
