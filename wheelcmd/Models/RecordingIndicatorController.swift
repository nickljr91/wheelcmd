//
//  RecordingIndicatorController.swift
//  wheelcmd
//
//  Owns the floating pill shown while recording. Excluded from the capture
//  because the recording's content filter excludes our whole app.
//

import AppKit
import SwiftUI

@MainActor
final class RecordingIndicatorController {
    static let shared = RecordingIndicatorController()

    private var panel: RecordingIndicatorPanel?

    func present(on screen: NSScreen) {
        dismiss()
        let panel = RecordingIndicatorPanel()
        panel.setContent(RecordingIndicatorView())
        panel.positionTopCenter(on: screen)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}

/// Borderless, non-activating floating panel that hosts the indicator view.
final class RecordingIndicatorPanel: NSPanel {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 44),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .statusBar
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false
    }

    func setContent<V: View>(_ view: V) {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: fittingSize(for: hosting))
        self.setContentSize(hosting.fittingSize)
        self.contentView = hosting
    }

    private func fittingSize(for hosting: NSView) -> NSSize {
        let s = hosting.fittingSize
        return NSSize(width: max(s.width, 120), height: max(s.height, 36))
    }

    /// Place the pill near the top-center of the given screen, just below the menu bar.
    func positionTopCenter(on screen: NSScreen) {
        let visible = screen.visibleFrame
        let size = self.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.maxY - size.height - 12
        self.setFrameOrigin(NSPoint(x: x, y: y))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
