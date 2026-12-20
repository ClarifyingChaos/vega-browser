// Licensed under GPL-3.0. See LICENSE.
//
//  AlertPresenter.swift
//  NookWeb
//
//  The native panels a page can ask for. Each is presented over the window showing `view` (a WebKit or Chromium page).
//

import WebKit

/// The answer to a page asking to open another app.
public enum AppOpenAnswer { case open, cancel, never }

@MainActor
public protocol AlertPresenter: AnyObject {
    // `host` is the frame that asked, so an iframe cannot speak as the page embedding it. A
    // non-nil `onSuppress` means offer "no more dialogs" and call it, before `completion`, if
    // the user takes it.
    func presentAlert(
        message: String, host: String, over view: PlatformView,
        onSuppress: (() -> Void)?, completion: @escaping () -> Void)
    func presentConfirm(
        message: String, host: String, over view: PlatformView,
        onSuppress: (() -> Void)?, completion: @escaping (Bool) -> Void)
    func presentPrompt(
        prompt: String, defaultText: String?, host: String, over view: PlatformView,
        onSuppress: (() -> Void)?, completion: @escaping (String?) -> Void)
    func presentOpenPanel(
        allowsMultipleSelection: Bool, allowsDirectories: Bool, over view: PlatformView,
        completion: @escaping ([URL]?) -> Void)
    /// A question Nook asks about a page, in Nook's voice rather than as the page speaking.
    func presentQuestion(
        _ question: String, detail: String, allowTitle: String, denyTitle: String, over view: PlatformView,
        completion: @escaping (Bool) -> Void)
    /// A page's own (not clicked) request to open another app, with a way to stop the site asking.
    func presentAppOpen(message: String, host: String, over view: PlatformView, completion: @escaping (AppOpenAnswer) -> Void)
}

public extension AlertPresenter {
    func presentQuestion(
        _ question: String, detail: String, allowTitle: String, denyTitle: String, over view: PlatformView,
        completion: @escaping (Bool) -> Void
    ) {
        presentConfirm(message: question, host: "", over: view, onSuppress: nil, completion: completion)
    }

    func presentAppOpen(message: String, host: String, over view: PlatformView, completion: @escaping (AppOpenAnswer) -> Void) {
        presentConfirm(message: message, host: host, over: view, onSuppress: nil) { completion($0 ? .open : .cancel) }
    }
}
