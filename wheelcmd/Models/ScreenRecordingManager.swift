//
//  ScreenRecordingManager.swift
//  wheelcmd
//
//  Full-screen screen recording (video + system audio + microphone) via
//  ScreenCaptureKit and AVFoundation, muxed into a single .mov.
//

import AppKit
import Combine
import AVFoundation
import ScreenCaptureKit
import CoreMedia

/// What area a recording captures.
enum RecordingTarget: Equatable {
    case fullScreen
    /// A sub-rectangle of the display, in display points (top-left origin — the
    /// coordinate space `RegionSelectionView` produces).
    case region(CGRect)
    /// A specific window chosen in the hover picker (its CGWindowID); nil falls
    /// back to the largest on-screen non-wheelcmd window.
    case window(CGWindowID?)
}

/// User-selected recording options from the mode chooser bar.
struct RecordingOptions {
    var target: RecordingTarget = .fullScreen
    var includeMicrophone: Bool = true
    var includeSystemAudio: Bool = true
}

/// Records the current display to a .mov. Video and system audio come from a
/// `SCStream`; the microphone is captured separately via `AVCaptureSession`
/// (SCStream microphone capture is macOS 15+, and we deploy to 14.0). All three
/// feed one `AVAssetWriter` as separate tracks — playback mixes them.
///
/// UI/lifecycle lives on the main actor here; the actual sample-buffer writing
/// happens off-actor in `RecordingSink`, which the capture queues call into.
@MainActor
final class ScreenRecordingManager: NSObject, ObservableObject {
    static let shared = ScreenRecordingManager()

    /// True while a recording is in progress. Drives the menu-bar indicator + panel.
    @Published private(set) var isRecording = false
    /// Seconds elapsed since the current recording started (for the indicator).
    @Published private(set) var elapsed: TimeInterval = 0

    private var stream: SCStream?
    private var sink: RecordingSink?
    private let micSession = AVCaptureSession()
    private var micConfigured = false
    private var outputURL: URL?            // temp file the writer targets
    private var destinationFolder = ""     // where "Save" commits the recording
    private var fileName = ""

    private let videoQueue = DispatchQueue(label: "com.wheelcmd.recording.video")
    private let audioQueue = DispatchQueue(label: "com.wheelcmd.recording.systemAudio")
    private let micQueue = DispatchQueue(label: "com.wheelcmd.recording.mic")

    private var elapsedTimer: Timer?
    private var startDate: Date?

    // MARK: - Public API

    /// Start recording with the given options on the given screen (falls back to main).
    func start(options: RecordingOptions, on screen: NSScreen?) async {
        guard !isRecording else { return }
        guard let screen = screen ?? NSScreen.main else { return }

        // Screen Recording TCC — reuse the existing helper (shows prompt/guidance).
        guard ScreenRecordingPermission.ensureGranted() else {
            await NotificationHelper.showNotification(
                title: "Screen Recording",
                message: "Screen Recording permission is required. Enable wheelcmd in System Settings → Privacy & Security → Screen Recording, then try again."
            )
            return
        }

        // Ask for the mic only when the user enabled it; if denied we record without it.
        let micGranted = options.includeMicrophone ? await requestMicrophoneAccess() : false

        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value ?? CGMainDisplayID()

        do {
            try await beginCapture(displayID: displayID, screen: screen, options: options, includeMic: micGranted)
        } catch {
            await teardown()
            await NotificationHelper.showNotification(
                title: "Screen Recording Failed",
                message: error.localizedDescription
            )
            return
        }

        isRecording = true
        elapsed = 0
        startDate = Date()
        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let start = self.startDate else { return }
                self.elapsed = Date().timeIntervalSince(start)
            }
        }
        RecordingIndicatorController.shared.present(on: screen)
    }

    private func beginCapture(displayID: CGDirectDisplayID, screen: NSScreen, options: RecordingOptions, includeMic: Bool) async throws {
        // Content filter: exclude our own app so the recording indicator / countdown
        // panels (and any wheelcmd window) aren't captured — same reasoning as the
        // scrolling-capture filter.
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scDisplay = content.displays.first(where: { $0.displayID == displayID }) else {
            throw RecordingError.noDisplay
        }
        let ours = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }

        // Resolve the content filter, pixel dimensions, and (for region) a sub-rect.
        let filter: SCContentFilter
        var sourceRect: CGRect?
        switch options.target {
        case .fullScreen:
            filter = SCContentFilter(display: scDisplay, excludingApplications: ours, exceptingWindows: [])
        case .region(let rect):
            filter = SCContentFilter(display: scDisplay, excludingApplications: ours, exceptingWindows: [])
            sourceRect = rect
        case .window(let windowID):
            guard let window = Self.resolveWindow(in: content, windowID: windowID) else {
                throw RecordingError.noWindow
            }
            filter = SCContentFilter(desktopIndependentWindow: window)
        }

        let ps = CGFloat(filter.pointPixelScale) // pixels per point
        let pixelWidth: Int
        let pixelHeight: Int
        if let rect = sourceRect {
            pixelWidth = max(2, Int((rect.width * ps).rounded()))
            pixelHeight = max(2, Int((rect.height * ps).rounded()))
        } else {
            pixelWidth = max(2, Int((filter.contentRect.width * ps).rounded()))
            pixelHeight = max(2, Int((filter.contentRect.height * ps).rounded()))
        }

        let cfg = SCStreamConfiguration()
        cfg.width = pixelWidth
        cfg.height = pixelHeight
        if let rect = sourceRect {
            cfg.sourceRect = rect
            cfg.scalesToFit = false
        }
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.showsCursor = true
        cfg.captureResolution = .best // capture at native pixel quality, no downscaling
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60) // up to 60fps
        cfg.queueDepth = 8
        cfg.capturesAudio = options.includeSystemAudio
        cfg.sampleRate = 48_000
        cfg.channelCount = 2
        cfg.excludesCurrentProcessAudio = true // don't record our own sounds

        // Record to a temp file first; "Save" in the preview commits it to the
        // destination folder, so a discarded recording leaves nothing on disk.
        let folder = resolveDestinationFolder()
        let filename = "recording-\(Self.timestamp()).mov"
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
        outputURL = url
        destinationFolder = folder
        fileName = filename

        let writer = try AVAssetWriter(url: url, fileType: .mov)

        // Video track (H.264 for broad compatibility). AVAssetWriter's default
        // H.264 bitrate is low and makes high-motion screen content look blocky,
        // so set an explicit high average bitrate scaled to the pixel count
        // (~0.10 bits/pixel/frame @ 60fps, clamped) plus a High-profile hint.
        // ~36 Mbps for a Retina laptop display, ~50 Mbps for true 4K.
        let bitrate = min(80_000_000,
                          max(12_000_000, Int(Double(pixelWidth * pixelHeight) * 0.10 * 60)))
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: pixelWidth,
            AVVideoHeightKey: pixelHeight,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: 60,
                AVVideoMaxKeyFrameIntervalKey: 120
            ] as [String: Any]
        ]
        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(vInput) else { throw RecordingError.writerSetup }
        writer.add(vInput)

        // Webcam bubble compositing (full screen only) — the pixel-buffer adaptor must be
        // created before startWriting(). Composited frames are appended through it.
        var webcamCompositor: WebcamCompositor?
        var pixelAdaptor: AVAssetWriterInputPixelBufferAdaptor?
        if case .fullScreen = options.target, WebcamController.shared.isActive {
            webcamCompositor = WebcamCompositor(width: pixelWidth, height: pixelHeight, scale: ps, screenFrame: screen.frame)
            pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: vInput,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: pixelWidth,
                    kCVPixelBufferHeightKey as String: pixelHeight
                ]
            )
        }

        // Audio tracks (AAC). System audio always; mic only if permitted.
        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 2,
            AVSampleRateKey: 48_000,
            AVEncoderBitRateKey: 128_000
        ]
        var sysInput: AVAssetWriterInput?
        if options.includeSystemAudio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = true
            if writer.canAdd(input) {
                writer.add(input)
                sysInput = input
            }
        }

        // Only add a mic track if the mic session actually configures (device present).
        var micIn: AVAssetWriterInput?
        if includeMic, (try? configureMicSession()) != nil {
            let mInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            mInput.expectsMediaDataInRealTime = true
            if writer.canAdd(mInput) {
                writer.add(mInput)
                micIn = mInput
            }
        }

        guard writer.startWriting() else {
            throw writer.error ?? RecordingError.writerSetup
        }

        let sink = RecordingSink(writer: writer, videoInput: vInput, systemAudioInput: sysInput, micInput: micIn)
        sink.onUnexpectedStop = { [weak self] in
            Task { @MainActor in
                guard let self, self.isRecording else { return }
                await self.stop()
            }
        }
        if let webcamCompositor, let pixelAdaptor {
            sink.webcamCompositor = webcamCompositor
            sink.pixelAdaptor = pixelAdaptor
            sink.webcamStore = WebcamController.shared.store
        }
        self.sink = sink

        // Attach the mic output delegate to the sink now that it exists.
        if micIn != nil {
            attachMicDelegate(sink)
        }

        // Build and start the stream
        let stream = SCStream(filter: filter, configuration: cfg, delegate: sink)
        try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: videoQueue)
        if sysInput != nil {
            try stream.addStreamOutput(sink, type: .audio, sampleHandlerQueue: audioQueue)
        }
        self.stream = stream
        try await stream.startCapture()

        if micIn != nil {
            micSession.startRunning()
        }
    }

    /// Sets up the mic capture session's device input + data output once.
    private func configureMicSession() throws {
        guard !micConfigured else { return }
        micSession.beginConfiguration()
        guard let device = RecordingAudioSettings.shared.resolvedMicDevice() else {
            micSession.commitConfiguration()
            throw RecordingError.noMicrophone
        }
        let input = try AVCaptureDeviceInput(device: device)
        if micSession.canAddInput(input) { micSession.addInput(input) }
        let audioOutput = AVCaptureAudioDataOutput()
        if micSession.canAddOutput(audioOutput) { micSession.addOutput(audioOutput) }
        micSession.commitConfiguration()
        micConfigured = true
    }

    /// Points the mic session's audio output at the current sink.
    private func attachMicDelegate(_ sink: RecordingSink) {
        for output in micSession.outputs {
            if let audioOutput = output as? AVCaptureAudioDataOutput {
                audioOutput.setSampleBufferDelegate(sink, queue: micQueue)
            }
        }
    }

    // MARK: - Stop

    func stop() async {
        guard isRecording else { return }
        isRecording = false

        elapsedTimer?.invalidate()
        elapsedTimer = nil
        RecordingIndicatorController.shared.dismiss()
        // Turn the webcam bubble off when recording ends (Loom behavior).
        WebcamController.shared.disable()

        if let stream {
            try? await stream.stopCapture()
        }
        if micSession.isRunning { micSession.stopRunning() }

        // Detach the mic delegate so no late buffers reach a finished sink.
        for output in micSession.outputs {
            (output as? AVCaptureAudioDataOutput)?.setSampleBufferDelegate(nil, queue: nil)
        }

        await sink?.finish()

        let savedURL = outputURL
        let folder = destinationFolder
        let name = fileName
        await teardown()

        // Hand off to the bottom-left preview card (copy / edit / save / discard),
        // mirroring the screenshot flow — no auto-open of the file.
        if let url = savedURL, FileManager.default.fileExists(atPath: url.path) {
            await RecordingPreviewManager.shared.present(videoURL: url, destinationFolder: folder, fileName: name)
        }
    }

    private func teardown() async {
        if let stream { try? await stream.stopCapture() }
        stream = nil
        sink = nil
        outputURL = nil
        RegionFocusOverlayController.shared.dismiss() // no-op for non-region recordings
    }

    // MARK: - Helpers

    /// Request microphone permission up front (before the countdown) so the system
    /// prompt isn't buried after it. `start()` re-checks (no second prompt).
    func prewarmMicrophonePermission() async {
        _ = await requestMicrophoneAccess()
    }

    private func requestMicrophoneAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        default:
            return false
        }
    }

    private func resolveDestinationFolder() -> String {
        let configured = AppSettings.shared.recordingSaveFolderEffective
        if !configured.isEmpty {
            return (configured as NSString).expandingTildeInPath
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path
            ?? NSTemporaryDirectory()
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: Date())
    }

    /// Elapsed time formatted as m:ss for the indicator.
    var elapsedDisplay: String {
        let total = Int(elapsed)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Resolve the chosen window by id against a fresh content snapshot; fall back to
    /// the largest on-screen non-wheelcmd window if the id is missing/stale.
    private static func resolveWindow(in content: SCShareableContent, windowID: CGWindowID?) -> SCWindow? {
        if let windowID, let match = content.windows.first(where: { $0.windowID == windowID }) {
            return match
        }
        let ourBundle = Bundle.main.bundleIdentifier
        let candidates = content.windows.filter { w in
            w.isOnScreen
                && w.windowLayer == 0
                && w.frame.width > 40 && w.frame.height > 40
                && w.owningApplication?.bundleIdentifier != ourBundle
        }
        return candidates.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
    }

    enum RecordingError: LocalizedError {
        case noDisplay, writerSetup, noMicrophone, noWindow

        var errorDescription: String? {
            switch self {
            case .noDisplay: return "Could not find the display to record."
            case .writerSetup: return "Could not set up the video writer."
            case .noMicrophone: return "No microphone was available."
            case .noWindow: return "Could not find a window to record."
            }
        }
    }
}

// MARK: - RecordingSink (off-actor sample-buffer writing)

/// Owns the `AVAssetWriter` and its inputs and does all sample-buffer appending.
/// Capture callbacks arrive on background queues; a lock guards the shared timing
/// state. Created after `startWriting()` and used until `finish()`.
final class RecordingSink: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let systemAudioInput: AVAssetWriterInput?
    private let micInput: AVAssetWriterInput?

    private let lock = NSLock()
    private var sessionStartPTS: CMTime?
    private var finishing = false

    /// Invoked if the stream stops on its own (e.g. display disconnect).
    var onUnexpectedStop: (() -> Void)?

    // Webcam compositing (full-screen only). Set before capture starts.
    var webcamCompositor: WebcamCompositor?
    var pixelAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    var webcamStore: WebcamFrameStore?

    init(writer: AVAssetWriter, videoInput: AVAssetWriterInput, systemAudioInput: AVAssetWriterInput?, micInput: AVAssetWriterInput?) {
        self.writer = writer
        self.videoInput = videoInput
        self.systemAudioInput = systemAudioInput
        self.micInput = micInput
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        switch type {
        case .screen:
            // Only append frames flagged "complete"; SCStream also emits idle/blank status frames.
            if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
               let statusRaw = attachments.first?[.status] as? Int,
               let status = SCFrameStatus(rawValue: statusRaw),
               status != .complete {
                return
            }
            appendVideo(sampleBuffer)
        case .audio:
            _ = appendAudio(sampleBuffer, to: systemAudioInput)
        default:
            break
        }
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onUnexpectedStop?()
    }

    // MARK: Microphone

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        appendAudio(sampleBuffer, to: micInput)
    }

    // MARK: Appending

    private func appendVideo(_ sampleBuffer: CMSampleBuffer) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        lock.lock()
        if finishing { lock.unlock(); return }
        if sessionStartPTS == nil {
            sessionStartPTS = pts
            writer.startSession(atSourceTime: pts)
        }
        lock.unlock()

        guard videoInput.isReadyForMoreMediaData else { return }

        // If the webcam bubble is active, bake it in; otherwise append the frame as-is.
        if let compositor = webcamCompositor, let adaptor = pixelAdaptor, let store = webcamStore,
           let screenPB = CMSampleBufferGetImageBuffer(sampleBuffer),
           let composited = compositor.composite(screen: screenPB, snapshot: store.snapshot()) {
            adaptor.append(composited, withPresentationTime: pts)
        } else {
            videoInput.append(sampleBuffer)
        }
    }

    @discardableResult
    private func appendAudio(_ sampleBuffer: CMSampleBuffer, to input: AVAssetWriterInput?) -> Bool {
        lock.lock()
        let finishing = self.finishing
        let start = sessionStartPTS
        lock.unlock()
        // Drop audio that arrives before the first video frame (writer session start).
        guard !finishing, let start else { return false }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard CMTimeCompare(pts, start) >= 0 else { return false }
        guard let input, input.isReadyForMoreMediaData else { return false }
        input.append(sampleBuffer)
        return true
    }

    // MARK: Finish

    func finish() async {
        lock.lock(); finishing = true; lock.unlock()
        videoInput.markAsFinished()
        systemAudioInput?.markAsFinished()
        micInput?.markAsFinished()
        if writer.status == .writing {
            await withCheckedContinuation { continuation in
                writer.finishWriting { continuation.resume() }
            }
        }
    }
}
