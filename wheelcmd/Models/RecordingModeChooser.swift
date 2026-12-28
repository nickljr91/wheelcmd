//
//  RecordingModeChooser.swift
//  wheelcmd
//
//  Presents the recording mode chooser bar, then routes the choice through
//  region framing (free size), a 3-2-1 countdown, and into ScreenRecordingManager.
//  Mirrors ScreenshotModeChooser.
//

import AppKit
import SwiftUI

@MainActor
final class RecordingModeChooser {
    static let shared = RecordingModeChooser()

    private var chooserPanel: RecordingModeChooserPanel?
    private var overlayPanel: ScrollOverlayPanel? // region framing + countdown reuse

    private var currentScreen: NSScreen? { ActionExecutorFactory.currentScreen ?? NSScreen.main }

    func present() {
        dismiss()
        let panel = RecordingModeChooserPanel(
            onSelect: { [weak self] mode, mic, system in
                self?.dismissChooser()
                Task { @MainActor in
                    // Prompt for the mic up front (before the countdown) if it's enabled.
                    if mic { await ScreenRecordingManager.shared.prewarmMicrophonePermission() }
                    // Let the bar disappear before framing/countdown (matches screenshot flow).
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    self?.route(mode: mode, includeMic: mic, includeSystem: system)
                }
            },
            onCancel: { [weak self] in self?.cancelFlow() }
        )
        chooserPanel = panel
        panel.present()
    }

    func dismiss() {
        dismissChooser()
        dismissOverlay()
    }

    /// Bail out of the whole flow: tear down the chooser + overlays and turn the
    /// webcam bubble off (so pressing X / Esc also closes the webcam).
    private func cancelFlow() {
        dismiss()
        RegionFocusOverlayController.shared.dismiss()
        WebcamController.shared.disable()
    }

    private func dismissChooser() {
        chooserPanel?.orderOut(nil)
        chooserPanel = nil
    }

    private func dismissOverlay() {
        overlayPanel?.orderOut(nil)
        overlayPanel = nil
    }

    // MARK: - Routing

    private func route(mode: RecordingChooserMode, includeMic: Bool, includeSystem: Bool) {
        let screen = currentScreen
        switch mode {
        case .fullScreen:
            countdownThenRecord(
                RecordingOptions(target: .fullScreen, includeMicrophone: includeMic, includeSystemAudio: includeSystem),
                on: screen
            )
        case .window:
            guard let screen else { return }
            WindowPickerController.shared.present(
                on: screen,
                onPick: { [weak self] windowID in
                    self?.countdownThenRecord(
                        RecordingOptions(target: .window(windowID), includeMicrophone: includeMic, includeSystemAudio: includeSystem),
                        on: screen
                    )
                },
                onCancel: { [weak self] in self?.cancelFlow() }
            )
        case .region:
            beginRegionFraming(includeMic: includeMic, includeSystem: includeSystem, on: screen)
        }
    }

    private func beginRegionFraming(includeMic: Bool, includeSystem: Bool, on screen: NSScreen?) {
        guard let screen else { return }
        let panel = ScrollOverlayPanel(frame: screen.frame, interactive: true)
        let view = RegionSelectionView(
            onStart: { [weak self] rect in
                self?.dismissOverlay()
                // Keep a dim/focus overlay around the region through the countdown + recording.
                RegionFocusOverlayController.shared.show(rect: rect, on: screen)
                self?.countdownThenRecord(
                    RecordingOptions(target: .region(rect), includeMicrophone: includeMic, includeSystemAudio: includeSystem),
                    on: screen
                )
            },
            onCancel: { [weak self] in self?.cancelFlow() },
            hint: "Drag to frame the recording area",
            startLabel: "Start Recording",
            startIcon: "record.circle.fill",
            startTint: .red,
            centerControls: true
        )
        panel.setContent(view)
        overlayPanel = panel
        panel.present(makeKey: true)
    }

    private func countdownThenRecord(_ options: RecordingOptions, on screen: NSScreen?) {
        guard let screen else { return }
        // Interactive so the countdown's cancel (X / Esc) is clickable.
        let panel = ScrollOverlayPanel(frame: screen.frame, interactive: true)
        let view = RecordingCountdownView(
            start: 3,
            onFinish: { [weak self] in
                self?.dismissOverlay()
                Task { await ScreenRecordingManager.shared.start(options: options, on: screen) }
            },
            onCancel: { [weak self] in self?.cancelFlow() }
        )
        panel.setContent(view)
        overlayPanel = panel
        panel.present(makeKey: true)
    }
}

// MARK: - Chooser panel

/// Borderless, non-activating bar positioned above the Dock (mirrors ScreenshotModeChooserPanel).
final class RecordingModeChooserPanel: NSPanel {
    private static let panelSize = CGSize(width: 540, height: 80)

    init(onSelect: @escaping (RecordingChooserMode, Bool, Bool) -> Void,
         onCancel: @escaping () -> Void) {
        let visible = (ActionExecutorFactory.currentScreen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = Self.panelSize
        let rect = NSRect(
            x: visible.midX - size.width / 2,
            y: visible.minY + 24,
            width: size.width,
            height: size.height
        )
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)

        self.level = .modalPanel
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false

        let hosting = NSHostingView(rootView: RecordingModeChooserView(onSelect: onSelect, onCancel: onCancel))
        hosting.frame = contentRect(forFrameRect: frame)
        hosting.autoresizingMask = [.width, .height]
        contentView = hosting
    }

    override var canBecomeKey: Bool { true }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }
}
