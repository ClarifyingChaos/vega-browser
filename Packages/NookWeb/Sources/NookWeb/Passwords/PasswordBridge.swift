// Licensed under GPL-3.0. See LICENSE.
//
//  PasswordBridge.swift
//  NookWeb
//
//  FORK: the native side of the password manager: answers the page script, and holds the "Save
//  password?" offer the window shows. Private and Agent pages neither save nor fill.
//

import Foundation
import Observation
import WebKit

/// A login the person has not decided about yet.
public struct PendingPassword: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let host: String
    public let username: String
    public let password: String
    /// True when this site and user are saved with another password.
    public let isUpdate: Bool
    public let itemID: UUID
    /// The profile whose vault it goes into.
    public let profileID: UUID?
}

@MainActor @Observable
public final class PasswordPrompter {
    public static let shared = PasswordPrompter()
    public private(set) var pending: PendingPassword?
    @ObservationIgnored private var expiry: Task<Void, Never>?

    public var vault: PasswordVault = KeychainVault.shared
    /// Opens the Passwords settings; the app sets it.
    public var openManager: (() -> Void)?

    /// The vault of one profile. A vault put in place by a check stands in for every profile.
    public func vault(for profileID: UUID?) -> PasswordVault {
        vault === KeychainVault.shared ? KeychainVault.forProfile(profileID) : vault
    }

    func offer(host: String, username: String, password: String, itemID: UUID, profileID: UUID?) {
        let vault = vault(for: profileID)
        let settings = PasswordSettings.shared
        guard settings.offerToSave, !settings.isNeverSaved(host), !password.isEmpty else { return }
        // Compared without a dialog. If the Keychain won't hand it over quietly, skip the offer rather than ask:
        // the one prompt a person should see is the one for filling.
        let saved = vault.quietly { vault.password(host: host, username: username) }
        if saved == password { return }
        let known = vault.all().contains { $0.host == PasswordHosts.normalized(host) && $0.username == username }
        if saved == nil && known { return }
        pending = PendingPassword(host: PasswordHosts.normalized(host), username: username, password: password,
                                  isUpdate: saved != nil, itemID: itemID, profileID: profileID)
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(120))
            if !Task.isCancelled { self?.pending = nil }
        }
    }

    public func savePending() {
        guard let p = pending else { return }
        vault(for: p.profileID).save(host: p.host, username: p.username, password: p.password)
        dismiss()
    }

    public func neverSavePending() {
        if let p = pending { PasswordSettings.shared.neverSave(p.host) }
        dismiss()
    }

    public func dismiss() {
        expiry?.cancel()
        pending = nil
    }
}

@MainActor
public final class PasswordBridge: NSObject, WKScriptMessageHandlerWithReply {
    static let world = WKContentWorld.world(name: "VegaPasswords")

    /// Shows the focused field's saved logins (or opens the password settings), from the field's right-click menu.
    @MainActor public static func showPasswords(in webView: WKWebView) {
        webView.evaluateJavaScript("window.__vegaShowPasswords && window.__vegaShowPasswords()", in: nil, in: world) { _ in }
    }
    private weak var session: PageSession?
    private weak var userContentController: WKUserContentController?

    public init(session: PageSession?, controller: WKUserContentController) {
        self.session = session
        userContentController = controller
        super.init()
        controller.removeScriptMessageHandler(forName: PasswordScript.handlerName, contentWorld: Self.world)
        controller.addScriptMessageHandler(self, contentWorld: Self.world, name: PasswordScript.handlerName)
        controller.addUserScript(WKUserScript(source: PasswordScript.source, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false, in: Self.world))
    }

    public func detach() {
        userContentController?.removeScriptMessageHandler(forName: PasswordScript.handlerName, contentWorld: Self.world)
        userContentController = nil
    }

    public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                                      replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        let origin = message.frameInfo.securityOrigin
        Self.answer(message.body, scheme: origin.protocol, host: origin.host, session: session) { replyHandler($0, nil) }
    }

    /// Answers the page script for a frame of `session` at `scheme`://`host`: WebKit's and Chromium's pages alike.
    @MainActor public static func answer(_ request: Any, scheme: String, host: String, session: PageSession?,
                                         reply: @escaping @MainActor @Sendable (Any?) -> Void) {
        guard let session, !session.isPrivate, !session.isAgentPage,
              let body = request as? [String: Any], let op = body["op"] as? String,
              PasswordHosts.isUsable(scheme: scheme, host: host) else { return reply(nil) }
        let prompter = PasswordPrompter.shared
        // Each profile fills from and saves to its own passwords.
        let profileID = session.profile?.id
        let vault = prompter.vault(for: profileID)
        switch op {
        case "list":
            guard PasswordSettings.shared.autofill else { return reply([]) }
            reply(vault.logins(forPageHost: host).map { ["u": $0.username] })
        case "fill":
            guard PasswordSettings.shared.autofill, let user = body["u"] as? String,
                  let login = vault.logins(forPageHost: host).first(where: { $0.username == user }) else { return reply(nil) }
            // The password leaves the Keychain only after Touch ID or the Mac's password.
            Task { @MainActor in
                guard await PasswordGate.shared.allows(host: login.host) else { return reply(nil) }
                reply(vault.password(host: login.host, username: login.username))
            }
        case "manage":
            prompter.openManager?()
            reply(nil)
        case "submit":
            if let user = body["u"] as? String, let secret = body["p"] as? String {
                prompter.offer(host: host, username: user, password: secret, itemID: session.itemID, profileID: profileID)
            }
            reply(nil)
        default:
            reply(nil)
        }
    }
}
