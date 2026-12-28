//
//  ScrollingCaptureController.swift
//  wheelcmd
//
//  Drives the scrolling-capture flow:
//    1. Framing — a full-screen overlay where the user drags out the region.
//    2. Capturing — periodically grab just that region (ScreenCaptureKit, excluding our
//       own windows) while the user scrolls; a click-through border marks the area and a
//       small floating control offers Stop / Cancel.
//    3. Stitch the frames into one tall image and hand it to the normal preview flow.
//

import AppKit
import SwiftUI
import Combine
import ScreenCaptureKit
import CoreGraphics

@MainActor
final class ScrollCaptureProgress: ObservableObject {
    @Published var frames = 0
    @Published var height = 0
}

@MainActor
final class ScrollingCaptureController {
    static let shared = ScrollingCaptureController()

    /// ~12 fps. A faster rate means less movement between frames, so fast scrolling still
    /// leaves enough overlap for the stitcher to lock onto. The stitcher skips no-movement
    /// frames, so over-sampling while the user pauses is free.
    private static let captureIntervalNanos: UInt64 = 80_000_000

    private var config: ScreenshotConfig?
    private var screen: NSScreen?

    private var selectionPanel: NSPanel?
    private var borderPanel: NSPanel?
    private var controlPanel: NSPanel?

    private var stitcher = ScrollStitcher()
    private let progress = ScrollCaptureProgress()
    private var captureTask: Task<Void, Never>?
    private var contentFilter: SCContentFilter?
    private var regionLocal: CGRect = .zero
    private var scale: CGFloat = 2

    private init() {}

    // MARK: - Phase 1: framing

    func begin(config: ScreenshotConfig) {
        cleanup()
        self.config = config
        self.screen = ActionExecutorFactory.currentScreen ?? NSScreen.main
        guard let screen else { return }

        let panel = ScrollOverlayPanel(frame: screen.frame, interactive: true)
        let view = RegionSelectionView(
            onStart: { [weak self] rect in self?.beginCapture(region: rect) },
            onCancel: { [weak self] in self?.cancel() }
        )
        panel.setContent(view)
        selectionPanel = panel
        panel.present(makeKey: true)
    }

    // MARK: - Phase 2: capturing

    private func beginCapture(region: CGRect) {
        guard let screen, region.width > 8, region.height > 8 else { cancel(); return }
        regionLocal = region
        scale = screen.backingScaleFactor

        // Swap the interactive framing overlay for a click-through border.
        selectionPanel?.orderOut(nil)
        selectionPanel = nil

        stitcher = ScrollStitcher()
        progress.frames = 0
        progress.height = 0

        let border = ScrollOverlayPanel(frame: screen.frame, interactive: false)
        border.setContent(CaptureBorderView(rect: region))
        border.present(makeKey: false)
        borderPanel = border

        let control = makeControlPanel(on: screen)
        controlPanel = control
        control.present(makeKey: true)

        captureTask = Task { [weak self] in
            await self?.runCaptureLoop()
        }
    }

    private func runCaptureLoop() async {
        // Permission + capture source. If anything fails, bail cleanly.
        guard ScreenRecordingPermission.ensureGranted() else { cancel(); return }
        guard await buildContentFilter() else { cancel(); return }

        while !Task.isCancelled {
            if let frame = await captureRegion() {
                stitcher.add(frame: frame)
                progress.frames = stitcher.frameCount
                progress.height = stitcher.capturedHeight
            }
            try? await Task.sleep(nanoseconds: Self.captureIntervalNanos)
        }
    }

    private func buildContentFilter() async -> Bool {
        guard let screen else { return false }
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value ?? CGMainDisplayID()
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let scDisplay = content.displays.first(where: { $0.displayID == displayID }) else { return false }
            // Exclude our ENTIRE app, not enumerated windows: the borderless, non-activating
            // overlay/control panels don't reliably show up in `content.windows`, so a
            // per-window filter misses them and they get captured (red Stop box, blue border).
            // Excluding the application removes all of our windows and re-composites the
            // real content behind them.
            let ours = content.applications.filter {
                $0.bundleIdentifier == Bundle.main.bundleIdentifier
            }
            contentFilter = SCContentFilter(display: scDisplay,
                                            excludingApplications: ours,
                                            exceptingWindows: [])
            return true
        } catch {
            print("Scrolling capture: failed to build content filter — \(error.localizedDescription)")
            return false
        }
    }

    private func captureRegion() async -> CGImage? {
        guard let filter = contentFilter else { return nil }
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = regionLocal
        cfg.width = Int(regionLocal.width * scale)
        cfg.height = Int(regionLocal.height * scale)
        cfg.showsCursor = false
        cfg.scalesToFit = false
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        } catch {
            print("Scrolling capture: frame grab failed — \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Phase 3: finish

    private func stop() {
        captureTask?.cancel()
        captureTask = nil
        let composite = stitcher.finalize()
        cleanup()
        guard let composite, let config else { return }
        deliver(composite, config: config)
    }

    private func deliver(_ image: CGImage, config: ScreenshotConfig) {
        let folder = (config.saveToFolder.isEmpty ? "~/Desktop" : config.saveToFolder as NSString)
            .expandingTildeInPath
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let fileName = "screenshot-scroll-\(formatter.string(from: Date())).png"
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(fileName)

        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        do { try data.write(to: tempURL) } catch {
            print("Scrolling capture: failed to write composite — \(error.localizedDescription)")
            return
        }

        // Shutter click once the scrolling capture is finalized.
        ScreenshotSound.playShutter()

        Task {
            await ScreenshotPreviewManager.shared.present(
                imageURL: tempURL,
                destinationFolder: folder,
                fileName: fileName,
                openInEditor: false
            )
        }
    }

    private func cancel() {
        captureTask?.cancel()
        captureTask = nil
        cleanup()
    }

    private func cleanup() {
        selectionPanel?.orderOut(nil); selectionPanel = nil
        borderPanel?.orderOut(nil); borderPanel = nil
        controlPanel?.orderOut(nil); controlPanel = nil
        contentFilter = nil
    }

    private func makeControlPanel(on screen: NSScreen) -> ScrollOverlayPanel {
        let size = CGSize(width: 320, height: 84)
        let visible = screen.visibleFrame
        let frame = NSRect(
            x: visible.midX - size.width / 2,
            y: visible.minY + 24,
            width: size.width,
            height: size.height
        )
        let panel = ScrollOverlayPanel(frame: frame, interactive: true)
        let view = CaptureControlView(
            progress: progress,
            onStop: { [weak self] in self?.stop() },
            onCancel: { [weak self] in self?.cancel() }
        )
        panel.setContent(view)
        return panel
    }
}

// MARK: - Shared overlay panel

/// A borderless panel for the scrolling-capture overlays. `interactive: false` makes it
/// click-through (the border that sits over the live, scrollable content).
final class ScrollOverlayPanel: NSPanel {
    init(frame: NSRect, interactive: Bool) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = interactive ? .screenSaver : .floating
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.ignoresMouseEvents = !interactive
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false
        self.interactive = interactive
    }

    private var interactive = false
    override var canBecomeKey: Bool { interactive }

    func setContent<V: View>(_ view: V) {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = contentRect(forFrameRect: frame)
        hosting.autoresizingMask = [.width, .height]
        contentView = hosting
    }

    func present(makeKey: Bool) {
        if makeKey {
            NSApp.activate(ignoringOtherApps: true)
            makeKeyAndOrderFront(nil)
        } else {
            orderFrontRegardless()
        }
    }
}
