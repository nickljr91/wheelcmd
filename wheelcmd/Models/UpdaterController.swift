//
//  UpdaterController.swift
//  wheelcmd
//
//  Sparkle auto-update integration. Wraps SPUStandardUpdaterController and
//  exposes `canCheckForUpdates` so the menu-bar "Check for Updates…" item can
//  enable/disable itself. Background checks are scheduled per the SUEnable
//  AutomaticChecks / SUScheduledCheckInterval keys in Info.plist; the feed URL
//  and EdDSA public key also live there (SUFeedURL / SUPublicEDKey).
//

import Foundation
import Combine
import Sparkle

/// App-wide Sparkle updater. Use `AppUpdater.shared` from the menu.
final class AppUpdater: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = AppUpdater()

    private var controller: SPUStandardUpdaterController!

    /// Mirrors the updater's ability to check right now (false while a check is
    /// already in flight), so the menu item can disable itself.
    @Published var canCheckForUpdates = false

    private override init() {
        super.init()
        // The delegate has to be handed over at init (it's read-only afterwards), so the
        // controller is created with the updater stopped and started right after.
        controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: self,
            userDriverDelegate: nil
        )
        controller.startUpdater()   // kicks off the scheduled background update checks

        controller.updater
            .publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
    }

    /// User-initiated update check (shows Sparkle's UI, incl. "you're up to date").
    func checkForUpdates() {
        controller.updater.checkForUpdates()
    }

    // MARK: - SPUUpdaterDelegate

    /// Fires right before Sparkle installs the downloaded update and relaunches, so the
    /// next launch shows the "What's New" notes for the version being installed.
    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        Task { @MainActor in
            WhatsNewController.shared.markUpdateInstalling()
        }
    }
}
