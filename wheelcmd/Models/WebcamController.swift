//
//  WebcamController.swift
//  wheelcmd
//
//  Loom-style webcam bubble: a draggable circular / rounded-square camera preview
//  that is composited into full-screen recordings. Manual framing (position + zoom).
//

import AppKit
import AVFoundation
import Combine

enum WebcamShape {
    case circle, roundedSquare
}

/// Thread-safe holder shared with the compositor: the latest camera frame plus the
/// bubble's live geometry (center in global AppKit points, size, zoom, shape).
final class WebcamFrameStore: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    struct Snapshot {
        let buffer: CVPixelBuffer?
        let centerGlobal: CGPoint
        let diameter: CGFloat
        let zoom: CGFloat
        let circle: Bool
    }

    private let lock = NSLock()
    private var buffer: CVPixelBuffer?
    private var centerGlobal: CGPoint = .zero
    private var diameter: CGFloat = 200
    private var zoom: CGFloat = 1.6
    private var circle = true

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.lock(); buffer = pb; lock.unlock()
    }

    func updateGeometry(center: CGPoint, diameter: CGFloat, zoom: CGFloat, circle: Bool) {
        lock.lock()
        self.centerGlobal = center; self.diameter = diameter; self.zoom = zoom; self.circle = circle
        lock.unlock()
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return Snapshot(buffer: buffer, centerGlobal: centerGlobal, diameter: diameter, zoom: zoom, circle: circle)
    }
}

@MainActor
final class WebcamController: ObservableObject {
    static let shared = WebcamController()

    /// Transparent padding around the bubble inside its panel, so the drop shadow
    /// has room to render (and isn't clipped by the window bounds).
    static let bubblePadding: CGFloat = 24

    @Published private(set) var isEnabled = false
    @Published var shape: WebcamShape = .circle { didSet { pushGeometry() } }
    /// Camera crop factor (higher = narrower field of view / more zoom). 1.0 = native square.
    @Published var zoom: CGFloat = 1.5 { didSet { pushGeometry() } }
    @Published var diameter: CGFloat = 200 { didSet { resizeBubble(); pushGeometry() } }

    let session = AVCaptureSession()
    let store = WebcamFrameStore()

    private var configured = false
    private let output = AVCaptureVideoDataOutput()
    private let frameQueue = DispatchQueue(label: "com.wheelcmd.webcam.frames")
    private let sessionQueue = DispatchQueue(label: "com.wheelcmd.webcam.session")
    private var bubble: WebcamBubblePanel?
    private var moveObserver: Any?

    func toggle(on screen: NSScreen?) {
        Task {
            if isEnabled { disable() } else { await enable(on: screen) }
        }
    }

    private func enable(on screen: NSScreen?) async {
        guard await requestCameraAccess() else {
            await NotificationHelper.showNotification(
                title: "Camera",
                message: "Camera access is required for the webcam bubble. Enable wheelcmd in System Settings → Privacy & Security → Camera."
            )
            return
        }
        guard configureIfNeeded() else {
            await NotificationHelper.showNotification(title: "Camera", message: "No camera was available.")
            return
        }
        isEnabled = true
        // Attach the preview (sets previewLayer.session on the main thread) BEFORE
        // starting the session on a background queue, so the two never mutate the
        // session's connections concurrently ("collection mutated while enumerated").
        showBubble(on: screen ?? NSScreen.main)
        let session = self.session
        sessionQueue.async { if !session.isRunning { session.startRunning() } }
    }

    func disable() {
        guard isEnabled else { return }
        isEnabled = false
        // Stop the session first (serialized on its queue), then remove the preview on
        // main, so stopping and tearing down the preview don't race.
        let session = self.session
        sessionQueue.async {
            if session.isRunning { session.stopRunning() }
            Task { @MainActor in self.hideBubble() }
        }
    }

    /// True while the bubble should be composited into a recording.
    var isActive: Bool { isEnabled }

    // MARK: - Capture session

    private func configureIfNeeded() -> Bool {
        if configured { return true }
        session.beginConfiguration()
        session.sessionPreset = .high
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return false
        }
        session.addInput(input)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(store, queue: frameQueue)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        configured = true
        return true
    }

    private func requestCameraAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    // MARK: - Bubble overlay

    private func showBubble(on screen: NSScreen?) {
        hideBubble()
        guard let screen = screen ?? NSScreen.main else { return }
        let panel = WebcamBubblePanel(diameter: diameter, session: session, controller: self)
        // Default position: lower-left, above the Dock.
        let origin = NSPoint(x: screen.visibleFrame.minX + 40, y: screen.visibleFrame.minY + 40)
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
        bubble = panel
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pushGeometry() }
        }
        pushGeometry()
    }

    private func hideBubble() {
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        moveObserver = nil
        bubble?.orderOut(nil)
        bubble = nil
    }

    private func resizeBubble() {
        guard let bubble else { return }
        let c = NSPoint(x: bubble.frame.midX, y: bubble.frame.midY)
        let full = diameter + Self.bubblePadding * 2
        bubble.setContentSize(NSSize(width: full, height: full))
        bubble.setFrameOrigin(NSPoint(x: c.x - full / 2, y: c.y - full / 2))
    }

    /// Push the bubble's current geometry into the thread-safe store for the compositor.
    /// Reports the bubble's own diameter (not the padded panel) and the panel center.
    func pushGeometry() {
        guard let bubble else { return }
        let center = CGPoint(x: bubble.frame.midX, y: bubble.frame.midY)
        store.updateGeometry(center: center, diameter: diameter, zoom: zoom, circle: shape == .circle)
    }
}
