//
//  ScreenshotModeChooser.swift
//  wheelcmd
//
//  A small, slightly-transparent option bar shown after the user picks the screenshot
//  icon from the wheel. Lets them choose the capture mode (full screen / free size /
//  window) per shot instead of being locked to the saved default.
//

import AppKit
import SwiftUI

@MainActor
final class ScreenshotModeChooser {
    static let shared = ScreenshotModeChooser()

    private var panel: ScreenshotModeChooserPanel?

    private init() {}

    /// Present the screenshot flow. The user's saved default mode runs **immediately**
    /// (bypass) without showing the bar, so the common case is one gesture. If they
    /// cancel that interactive capture (Esc), the chooser bar appears so they can switch
    /// to a different mode — including Scrolling.
    func present(config: ScreenshotConfig) {
        dismiss()

        let panel = ScreenshotModeChooserPanel(
            onSelect: { [weak self] mode in
                var cfg = config
                cfg.captureMode = mode
                self?.runCapture(cfg)
            },
            onScrolling: { [weak self] in
                self?.dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    ScrollingCaptureController.shared.begin(config: config)
                }
            },
            onCancel: { [weak self] in self?.dismiss() }
        )
        self.panel = panel

        // Bypass: fire the saved default mode right away; the bar stays hidden unless
        // the capture is cancelled.
        runCapture(config)
    }

    /// Hide the bar, run the capture for `config`, then finish (captured/failed) or
    /// bring the chooser up so the user can switch modes (cancelled).
    private func runCapture(_ config: ScreenshotConfig) {
        // Let the bar disappear before capture — matters for the interactive "free size"
        // selection overlay and for window-capture focus.
        panel?.orderOut(nil)
        // Full screen captures instantly (no interactive step), so a hint would flash
        // and vanish — only show it for the interactive modes.
        let showHint = config.captureMode != .fullScreen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            if showHint { ScreenshotCaptureHint.shared.show() }
            Task { @MainActor in
                let outcome = await ActionExecutorFactory.performScreenshotCapture(config)
                ScreenshotCaptureHint.shared.hide()
                switch outcome {
                case .cancelled:
                    // Reveal the chooser so the user can pick a different mode.
                    self?.panel?.present()
                case .captured, .failure:
                    self?.dismiss()
                }
            }
        }
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
        ScreenshotCaptureHint.shared.hide()
    }
}

// MARK: - Panel

final class ScreenshotModeChooserPanel: NSPanel {
    private static let panelSize = CGSize(width: 440, height: 80)

    init(onSelect: @escaping (ScreenshotConfig.CaptureMode) -> Void,
         onScrolling: @escaping () -> Void,
         onCancel: @escaping () -> Void) {

        // Use visibleFrame so the bar sits above the Dock (and below the menu bar).
        let screen = ActionExecutorFactory.currentScreen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = Self.panelSize
        // Fixed position: bottom-center, slightly above the Dock.
        let rect = NSRect(
            x: screen.midX - size.width / 2,
            y: screen.minY + 24,
            width: size.width,
            height: size.height
        )

        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = .modalPanel
        self.backgroundColor = .clear
        self.isOpaque = false
        // No window shadow: it draws as a ragged black outline around the rounded content
        // on a transparent panel. The view supplies its own soft .shadow.
        self.hasShadow = false
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false

        let content = ScreenshotModeChooserView(onSelect: onSelect, onScrolling: onScrolling, onCancel: onCancel)
        let hosting = NSHostingView(rootView: content)
        hosting.frame = self.contentRect(forFrameRect: self.frame)
        self.contentView = hosting
    }

    override var canBecomeKey: Bool { true }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }
}

// MARK: - Capture hint

/// A tiny "Press Esc for another option" banner shown near the top of the active
/// screen while an interactive capture is running. It floats above the native
/// screencapture overlay and uses `sharingType = .none` so it is excluded from the
/// captured image.
@MainActor
final class ScreenshotCaptureHint {
    static let shared = ScreenshotCaptureHint()

    private var panel: NSPanel?

    private init() {}

    func show() {
        hide()

        // visibleFrame so we sit above the Dock — and away from the menu bar / notch.
        let screen = ActionExecutorFactory.currentScreen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 320, height: 40)
        // Bottom-center, just above the Dock (the notch can cover a top-center banner).
        let rect = NSRect(
            x: screen.midX - size.width / 2,
            y: screen.minY + 24,
            width: size.width,
            height: size.height
        )

        let panel = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Float above the native screencapture overlay…
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        // …but keep it out of the screenshot itself.
        panel.sharingType = .none

        let hosting = NSHostingView(rootView: ScreenshotCaptureHintView())
        hosting.frame = panel.contentRect(forFrameRect: panel.frame)
        panel.contentView = hosting
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}
