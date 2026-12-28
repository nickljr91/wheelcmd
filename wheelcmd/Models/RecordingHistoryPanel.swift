//
//  RecordingHistoryPanel.swift
//  wheelcmd
//
//  Floating window listing recent recordings. Mirrors ScreenshotHistoryPanel.
//

import AppKit
import SwiftUI

@MainActor
final class RecordingHistoryController {
    static let shared = RecordingHistoryController()

    private var panel: RecordingHistoryPanel?

    func present() {
        if panel == nil {
            panel = RecordingHistoryPanel()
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

final class RecordingHistoryPanel: NSPanel {
    init() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width: CGFloat = 720
        let height: CGFloat = 520
        let rect = NSRect(x: screen.midX - width / 2, y: screen.midY - height / 2, width: width, height: height)

        super.init(contentRect: rect, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)

        self.title = "Recent Recordings"
        self.titlebarAppearsTransparent = true
        self.level = .floating
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false

        let hosting = NSHostingView(rootView: RecordingHistoryView())
        hosting.frame = contentRect(forFrameRect: frame)
        self.contentView = hosting
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
