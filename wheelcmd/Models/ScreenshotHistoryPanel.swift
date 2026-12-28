//
//  ScreenshotHistoryPanel.swift
//  wheelcmd
//
//  A floating window showing the screenshot archive, opened from the menu bar.
//

import AppKit
import SwiftUI

@MainActor
final class ScreenshotHistoryController {
    static let shared = ScreenshotHistoryController()

    private var panel: ScreenshotHistoryPanel?

    private init() {}

    /// Show the history window (bringing an existing one to front).
    func present() {
        if panel == nil {
            panel = ScreenshotHistoryPanel()
        }
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    func toggle() {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
        } else {
            present()
        }
    }
}

final class ScreenshotHistoryPanel: NSPanel {
    init() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width: CGFloat = 720
        let height: CGFloat = 520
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

        self.title = "Recent Screenshots"
        self.titlebarAppearsTransparent = true
        self.level = .floating
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false

        let hosting = NSHostingView(rootView: ScreenshotHistoryView())
        hosting.frame = self.contentRect(forFrameRect: self.frame)
        self.contentView = hosting
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
