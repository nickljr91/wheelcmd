//
//  RecordingEditorController.swift
//  wheelcmd
//
//  A simple CleanShot-style video editor: trim (in/out) + playback speed, with a
//  frame-thumbnail timeline. Exports via AVAssetExportSession with a save-mode
//  choice (overwrite / new copy / keep both).
//

import AppKit
import AVFoundation
import Combine
import SwiftUI

@MainActor
final class RecordingEditorController {
    static let shared = RecordingEditorController()

    private var window: NSWindow?

    func present(url: URL, suggestedName: String, destinationFolder: String) {
        close()
        let model = RecordingEditorModel(url: url, suggestedName: suggestedName, destinationFolder: destinationFolder)
        model.onClose = { [weak self] in self?.close() }

        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 860, height: 640)
        let rect = NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2,
                          width: size.width, height: size.height)
        let win = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        win.title = "Edit Recording"
        win.titlebarAppearsTransparent = true
        win.isReleasedWhenClosed = false
        win.level = .floating
        win.contentView = NSHostingView(rootView: RecordingEditorView(model: model))
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        window = win

        Task { await model.load() }
    }

    func close() {
        window?.orderOut(nil)
        window = nil
    }
}

enum VideoSaveMode {
    case overwrite   // replace the same-named file in the destination
    case newCopy     // save edited as a new file, leave original
    case keepBoth    // save edited as new AND copy the original into the destination
}

@MainActor
final class RecordingEditorModel: ObservableObject {
    let sourceURL: URL
    let suggestedName: String
    let destinationFolder: String
    let player: AVPlayer

    @Published var duration: Double = 0
    @Published var trimStart: Double = 0
    @Published var trimEnd: Double = 0
    @Published var speed: Float = 1.0
    /// Linear gain applied to the microphone (last) audio track. 1.0 = unchanged.
    @Published var micVolume: Float = 1.0
    @Published var hasMicTrack = false
    @Published var thumbnails: [NSImage] = []
    @Published var isExporting = false
    @Published var exportError: String?

    var onClose: (() -> Void)?
    private var timeObserver: Any?

    init(url: URL, suggestedName: String, destinationFolder: String) {
        self.sourceURL = url
        self.suggestedName = suggestedName
        self.destinationFolder = destinationFolder.isEmpty
            ? (FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path ?? NSTemporaryDirectory())
            : (destinationFolder as NSString).expandingTildeInPath
        self.player = AVPlayer(url: url)
    }

    func load() async {
        let asset = AVURLAsset(url: sourceURL)
        if let d = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(d)
            duration = (seconds.isNaN || seconds.isInfinite) ? 0 : seconds
            trimEnd = duration
        }
        // Mic is the last audio track (writer order: video, system, mic). Only expose
        // the mic-volume control when there are ≥2 audio tracks (both were recorded).
        let audioCount = ((try? await asset.loadTracks(withMediaType: .audio)) ?? []).count
        hasMicTrack = audioCount >= 2
        await applyMicVolumeToPreview()
        await generateThumbnails(asset: asset)
    }

    /// Reflect the mic-volume gain in live preview by attaching an audio mix that
    /// boosts the last (mic) audio track on the player item.
    func applyMicVolumeToPreview() async {
        guard let item = player.currentItem else { return }
        guard hasMicTrack, micVolume != 1.0,
              let mic = (try? await item.asset.loadTracks(withMediaType: .audio))?.last else {
            item.audioMix = nil
            return
        }
        let params = AVMutableAudioMixInputParameters(track: mic)
        params.setVolume(micVolume, at: .zero)
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
    }

    private func generateThumbnails(asset: AVURLAsset, count: Int = 10) async {
        guard duration > 0 else { return }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 120)
        var images: [NSImage] = []
        for i in 0..<count {
            let t = duration * (Double(i) + 0.5) / Double(count)
            let time = CMTime(seconds: t, preferredTimescale: 600)
            if let result = try? await generator.image(at: time) {
                images.append(NSImage(cgImage: result.image, size: .zero))
            }
        }
        thumbnails = images
    }

    // MARK: - Playback helpers

    func togglePlay() {
        if player.timeControlStatus == .playing {
            player.pause()
        } else {
            // Restart from trim start if at/after the out point.
            let now = CMTimeGetSeconds(player.currentTime())
            if now >= trimEnd - 0.05 || now < trimStart {
                seek(to: trimStart)
            }
            player.rate = speed
        }
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func applySpeedIfPlaying() {
        if player.timeControlStatus == .playing { player.rate = speed }
    }

    // MARK: - Export

    func export(mode: VideoSaveMode) async {
        isExporting = true
        defer { isExporting = false }

        let asset = AVURLAsset(url: sourceURL)
        let comp = AVMutableComposition()

        let start = CMTime(seconds: trimStart, preferredTimescale: 600)
        let end = CMTime(seconds: max(trimStart + 0.1, trimEnd), preferredTimescale: 600)
        let range = CMTimeRange(start: start, end: end)

        var micBoostTrack: AVMutableCompositionTrack?
        do {
            if let srcVideo = try await asset.loadTracks(withMediaType: .video).first,
               let compVideo = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try compVideo.insertTimeRange(range, of: srcVideo, at: .zero)
                compVideo.preferredTransform = (try? await srcVideo.load(.preferredTransform)) ?? .identity
            }
            var lastAudioTrack: AVMutableCompositionTrack?
            for audio in try await asset.loadTracks(withMediaType: .audio) {
                if let compAudio = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                    try? compAudio.insertTimeRange(range, of: audio, at: .zero)
                    lastAudioTrack = compAudio
                }
            }

            // Apply speed by scaling the inserted range's duration.
            if speed != 1.0 {
                let inserted = CMTimeRange(start: .zero, duration: range.duration)
                let scaled = CMTimeMultiplyByFloat64(range.duration, multiplier: 1.0 / Float64(speed))
                comp.scaleTimeRange(inserted, toDuration: scaled)
            }
            micBoostTrack = (hasMicTrack && micVolume != 1.0) ? lastAudioTrack : nil
        } catch {
            exportError = error.localizedDescription
            return
        }

        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else {
            exportError = "Could not create export session."
            return
        }

        // Bake the mic-volume gain onto the mic (last) audio track.
        if let micTrack = micBoostTrack {
            let params = AVMutableAudioMixInputParameters(track: micTrack)
            params.setVolume(micVolume, at: .zero)
            let mix = AVMutableAudioMix()
            mix.inputParameters = [params]
            export.audioMix = mix
        }

        let finalURL = destinationURL(for: mode)
        // For "keep both", also copy the original into the destination.
        if mode == .keepBoth {
            let originalDest = RecordingFileNaming.uniqueURL(folder: destinationFolder, fileName: suggestedName)
            try? FileManager.default.copyItem(at: sourceURL, to: originalDest)
        }
        try? FileManager.default.createDirectory(atPath: destinationFolder, withIntermediateDirectories: true)
        // Export to a temp then move into place (safe for overwrite).
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("edit-\(UUID().uuidString).mov")
        export.outputURL = tmp
        export.outputFileType = .mov

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            export.exportAsynchronously { cont.resume() }
        }

        guard export.status == .completed else {
            exportError = export.error?.localizedDescription ?? "Export failed."
            try? FileManager.default.removeItem(at: tmp)
            return
        }

        let fm = FileManager.default
        if mode == .overwrite, fm.fileExists(atPath: finalURL.path) {
            try? fm.removeItem(at: finalURL)
        }
        do {
            try fm.moveItem(at: tmp, to: finalURL)
        } catch {
            exportError = error.localizedDescription
            try? fm.removeItem(at: tmp)
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([finalURL])
        onClose?()
    }

    private func destinationURL(for mode: VideoSaveMode) -> URL {
        let stem = (suggestedName as NSString).deletingPathExtension
        switch mode {
        case .overwrite:
            return URL(fileURLWithPath: destinationFolder).appendingPathComponent(suggestedName)
        case .newCopy, .keepBoth:
            let editedName = "\(stem) (edited).mov"
            return RecordingFileNaming.uniqueURL(folder: destinationFolder, fileName: editedName)
        }
    }
}
