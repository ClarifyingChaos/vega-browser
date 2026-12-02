// Licensed under GPL-3.0. See LICENSE.
//
//  VegaUpdaterController.swift
//  Nook
//
//  FORK: Sparkle's updater with Vega's own dialog. Stands where SPUStandardUpdaterController stood.
//

import Sparkle

@MainActor
final class VegaUpdaterController {
    let updater: SPUUpdater
    private let driver = VegaUpdateDriver()

    init(delegate: SPUUpdaterDelegate) {
        updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: delegate)
        driver.updater = updater
        do { try updater.start() } catch { NSLog("Vega: the updater did not start: \(error.localizedDescription)") }
    }

    func checkForUpdates(_ sender: Any?) { updater.checkForUpdates() }
}
