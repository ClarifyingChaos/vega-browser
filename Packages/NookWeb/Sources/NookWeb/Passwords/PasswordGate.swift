// Licensed under GPL-3.0. See LICENSE.
//
//  PasswordGate.swift
//  NookWeb
//
//  FORK: a saved password is handed to a page only after the person proves it is them, with Touch ID or
//  the Mac's password. By default one proof lasts the session: until Vega quits, or the Mac sleeps or locks.
//  Asked "every time", a proof covers only the same site for a short while, so a sign-in that fills a username
//  and then a password asks once, not twice.
//

import Foundation
import LocalAuthentication
#if os(macOS)
import AppKit
#endif

@MainActor
public final class PasswordGate: NSObject {
    public static let shared = PasswordGate()

    /// The setting's key (PasswordSettings.askEveryTime).
    public static let everyTimeKey = "fork.passwords.askEveryTime"

    /// How long one proof covers the same site, when asking every time.
    public static let grace: TimeInterval = 60

    /// Asks the person. Replaceable so a check can answer without a Touch ID sensor.
    public var authenticate: (_ host: String) async -> Bool = { host in
        let context = LAContext()
        var error: NSError?
        // No Touch ID and no password on the Mac: nothing to ask, as in Settings › Passwords.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "use your saved password for \u{201C}\(host)\u{201D}")) ?? false
    }

    var asksEveryTime: () -> Bool = { UserDefaults.standard.bool(forKey: PasswordGate.everyTimeKey) }

    private var provedAt: [String: Date] = [:]
    /// Proved once this session, for every site.
    private var unlocked = false
    /// Counts resets, so a proof still being asked for when the Mac locked is not kept for later.
    public private(set) var resets = 0
    private var asking: [String: Task<Bool, Never>] = [:]
    var now: () -> Date = Date.init

    public override init() {
        super.init()
        #if os(macOS)
        // A session ends when the Mac sleeps, its screen sleeps or locks, or another user takes over.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(sessionEnded), name: name, object: nil)
        }
        // At once: AppKit otherwise holds distributed notifications back from an app that is not in front.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(sessionEnded),
                                                            name: Notification.Name("com.apple.screenIsLocked"), object: nil,
                                                            suspensionBehavior: .deliverImmediately)
        #endif
    }

    @objc private func sessionEnded() { reset() }

    /// True when the person may fill a saved password on this site now.
    public func allows(host: String) async -> Bool {
        let site = PasswordHosts.normalized(host)
        let everyTime = asksEveryTime()
        if everyTime {
            if let at = provedAt[site], now().timeIntervalSince(at) < Self.grace { return true }
        } else if unlocked {
            return true
        }
        // Two fills arriving together share one prompt: for the session, whatever their sites.
        let prompt = everyTime ? site : ""
        if let running = asking[prompt] { return await running.value }
        let task = Task { await authenticate(site) }
        asking[prompt] = task
        let asked = resets
        let ok = await task.value
        asking[prompt] = nil
        if ok, asked == resets {
            if everyTime { provedAt[site] = now() } else { unlocked = true }
        }
        return ok
    }

    /// The same proof given elsewhere, such as to open Settings › Passwords, unlocks the session too. `asked` is `resets`
    /// as the question went up.
    public func proved(asked: Int) {
        if asked == resets, !asksEveryTime() { unlocked = true }
    }

    /// Forget every proof, e.g. when the Mac locks.
    public func reset() {
        provedAt = [:]
        unlocked = false
        resets += 1
    }
}
