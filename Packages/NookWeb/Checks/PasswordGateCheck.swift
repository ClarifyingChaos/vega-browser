// Licensed under GPL-3.0. See LICENSE.
//
//  PasswordGateCheck.swift
//  Nook
//
//  A saved password is filled only after the person proves it is them: a refusal fills nothing, and two fills
//  at once ask once. Asked every time, one proof covers the same site for a minute and never another site;
//  once a session, it covers every site until the session ends.
//
//    swiftc -parse-as-library Packages/NookTabsCore/Sources/NookTabsCore/*.swift Packages/NookWeb/Sources/NookWeb/Passwords/PasswordGate.swift \
//           Packages/NookWeb/Sources/NookWeb/Passwords/PasswordLogic.swift Packages/NookWeb/Sources/NookWeb/Passwords/PublicSuffix.swift Packages/NookWeb/Sources/NookWeb/Passwords/TOTP.swift Packages/NookWeb/Sources/NookWeb/Passwords/PasswordSync.swift \
//           Packages/NookWeb/Checks/PasswordGateCheck.swift -o /tmp/password-gate-check && /tmp/password-gate-check

import AppKit

@main
struct PasswordGateCheck {
    @MainActor static func main() async {
        let gate = PasswordGate()
        var asked: [String] = []
        var answer = false
        gate.asksEveryTime = { true }
        gate.authenticate = { host in asked.append(host); try? await Task.sleep(for: .milliseconds(30)); return answer }

        var ok = await gate.allows(host: "www.example.com")
        precondition(!ok, "a refused proof fills nothing")
        ok = await gate.allows(host: "example.com")
        precondition(!ok && asked.count == 2, "a refusal is not remembered")

        answer = true
        ok = await gate.allows(host: "example.com")
        precondition(ok, "a proof fills")
        ok = await gate.allows(host: "www.example.com")
        precondition(ok, "the same site, www or not, is covered")
        precondition(asked.count == 3, "the second fill did not ask again: \(asked)")
        ok = await gate.allows(host: "other.com")
        precondition(ok && asked.count == 4 && asked.last == "other.com", "another site proves again, by name")

        var clock = Date()
        gate.now = { clock }
        gate.reset()
        ok = await gate.allows(host: "example.com")
        clock = clock.addingTimeInterval(PasswordGate.grace + 1)
        let before = asked.count
        ok = await gate.allows(host: "example.com")
        precondition(ok && asked.count == before + 1, "the cover runs out")

        gate.reset()
        let n = asked.count
        async let first = gate.allows(host: "twice.com")
        async let second = gate.allows(host: "twice.com")
        let both = await (first, second)
        precondition(both.0 && both.1 && asked.count == n + 1, "two fills at once ask once")
        // Once a session: every site, however long after, until the Mac sleeps or locks.
        gate.asksEveryTime = { false }
        gate.reset()
        let s = asked.count
        async let a = gate.allows(host: "one.com")
        async let b = gate.allows(host: "two.com")
        let pair = await (a, b)
        precondition(pair.0 && pair.1 && asked.count == s + 1, "one prompt for the session")
        clock = clock.addingTimeInterval(3600)
        ok = await gate.allows(host: "three.com")
        precondition(ok && asked.count == s + 1, "still unlocked an hour on")
        gate.reset()
        answer = false
        ok = await gate.allows(host: "one.com")
        precondition(!ok && asked.count == s + 2, "the session's end locks again")
        // A proof still on screen as the session ends fills that once and unlocks nothing.
        answer = true
        async let late = gate.allows(host: "one.com")
        try? await Task.sleep(for: .milliseconds(5))
        gate.reset()
        _ = await late
        ok = await gate.allows(host: "one.com")
        precondition(ok && asked.count == s + 4, "asked again after a lock during the prompt")
        // The Mac going to sleep ends it, with nothing else said.
        let before2 = asked.count
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        ok = await gate.allows(host: "one.com")
        precondition(ok && asked.count == before2 + 1, "asked again after sleep")
        // Opening Settings > Passwords is the same proof, unless the Mac locked meanwhile or every fill must ask.
        gate.reset()
        gate.proved(asked: gate.resets)
        let before3 = asked.count
        ok = await gate.allows(host: "one.com")
        precondition(ok && asked.count == before3, "unlocked from the Passwords page")
        let stale = gate.resets
        gate.reset()
        gate.proved(asked: stale)
        ok = await gate.allows(host: "one.com")
        precondition(ok && asked.count == before3 + 1, "a proof from before a lock unlocks nothing")
        gate.reset()
        gate.asksEveryTime = { true }
        gate.proved(asked: gate.resets)
        ok = await gate.allows(host: "one.com")
        precondition(ok && asked.count == before3 + 2, "asked every time, the page unlocks no fill")
        print("PasswordGateCheck ok")
    }
}
