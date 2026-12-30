//
//  WhatsNewController.swift
//  wheelcmd
//
//  Shows the "What's New" window after the app has been updated (and on demand from
//  the menu bar). Remembers the last version the user has seen in UserDefaults.
//

import AppKit
import SwiftUI

@MainActor
final class WhatsNewController {
    static let shared = WhatsNewController()

    /// UserDefaults key holding the marketing version whose notes the user last saw.
    static let lastSeenVersionKey = "whatsNewLastSeenVersion"
    /// Set by the updater right before Sparkle installs + relaunches, so the next launch
    /// knows it follows an update even when no last-seen version was ever recorded
    /// (i.e. the first update that ships this feature).
    static let updateInstalledKey = "whatsNewUpdateInstalled"

    /// Delay after launch before the window appears, so it doesn't fight the
    /// permission / update prompts that can show right at startup.
    static let launchDelay: TimeInterval = 1.5

    private var panel: WhatsNewPanel?
    private let defaults: UserDefaults
    private let bundle: Bundle

    init(defaults: UserDefaults = AppDefaults.store, bundle: Bundle = .main) {
        self.defaults = defaults
        self.bundle = bundle
    }

    // MARK: - State

    /// The app's marketing version (`CFBundleShortVersionString`).
    var currentVersion: String {
        (bundle.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
    }

    var lastSeenVersion: String? {
        get { defaults.string(forKey: Self.lastSeenVersionKey) }
        set { defaults.set(newValue, forKey: Self.lastSeenVersionKey) }
    }

    /// Called by the updater when an update is about to be installed (before relaunch).
    func markUpdateInstalling() {
        defaults.set(true, forKey: Self.updateInstalledKey)
    }

    private func consumeUpdateInstalledFlag() -> Bool {
        let flag = defaults.bool(forKey: Self.updateInstalledKey)
        defaults.removeObject(forKey: Self.updateInstalledKey)
        return flag
    }

    /// All released entries (the `Unreleased` block is never shown), newest first.
    var releases: [ChangelogRelease] {
        Changelog.bundled(in: bundle).filter { !$0.isUnreleased }
    }

    // MARK: - Launch check

    /// Call once from `applicationDidFinishLaunching`. Shows the notes for every version
    /// between the one last seen and the one now running; a first launch just records
    /// the current version so a fresh install isn't greeted with a changelog.
    func checkOnLaunch() {
        guard !isTestMode, !CommandLine.arguments.contains("--uitesting") else { return }
        let current = currentVersion
        let pending = Self.releasesToPresent(
            all: releases,
            lastSeen: lastSeenVersion,
            current: current,
            updateJustInstalled: consumeUpdateInstalledFlag()
        )
        lastSeenVersion = current
        guard !pending.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.launchDelay) { [weak self] in
            self?.show(releases: pending, isUpdate: true)
        }
    }

    /// Which releases an update from `lastSeen` to `current` should show (newest first).
    ///
    /// - With a recorded `lastSeen` older than `current`: every version in between, up to
    ///   and including `current`.
    /// - With no record (first launch of a build that has this feature): nothing — unless
    ///   `updateJustInstalled` says the updater brought us here, in which case the running
    ///   version's own notes are shown.
    /// Pure so it can be unit-tested.
    nonisolated static func releasesToPresent(
        all: [ChangelogRelease],
        lastSeen: String?,
        current: String,
        updateJustInstalled: Bool = false
    ) -> [ChangelogRelease] {
        guard let lastSeen else {
            return updateJustInstalled ? all.filter { $0.version == current } : []
        }
        guard Changelog.compare(lastSeen, current) == .orderedAscending else { return [] } // same / downgrade
        return all.filter { release in
            guard let version = release.version else { return false }
            return Changelog.compare(version, lastSeen) == .orderedDescending
                && Changelog.compare(version, current) != .orderedDescending
        }
    }

    // MARK: - Presentation

    /// Menu-bar "What's New…": the whole history with the running version on top.
    func present() {
        show(releases: releases, isUpdate: false)
    }

    private func show(releases: [ChangelogRelease], isUpdate: Bool) {
        let content = WhatsNewView(
            releases: releases,
            currentVersion: currentVersion,
            isUpdate: isUpdate,
            onClose: { [weak self] in self?.dismiss() }
        )
        if panel == nil {
            panel = WhatsNewPanel()
        }
        panel?.contentView = NSHostingView(rootView: content)
        NSApp.activate(ignoringOtherApps: true)
        panel?.center()
        panel?.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        panel?.orderOut(nil)
    }
}

// MARK: - Panel

final class WhatsNewPanel: NSPanel {
    init() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width: CGFloat = 520
        let height: CGFloat = 600
        let rect = NSRect(
            x: screen.midX - width / 2,
            y: screen.midY - height / 2,
            width: width,
            height: height
        )

        super.init(
            contentRect: rect,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.title = "What's New"
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        self.level = .floating
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}
