//
//  RecordingEditorView.swift
//  wheelcmd
//
//  CleanShot-style trim + speed editor: video preview, a frame-thumbnail
//  timeline with draggable in/out handles and a playhead, and export.
//

import SwiftUI
import AVKit

struct RecordingEditorView: View {
    @ObservedObject var model: RecordingEditorModel
    @State private var currentTime: Double = 0
    @State private var timeObserver: Any?

    private static let timelineSpace = "recTimeline"
    private let speeds: [Float] = [0.5, 1.0, 1.5, 2.0]

    var body: some View {
        VStack(spacing: 14) {
            // Use AppKit's AVPlayerView (wrapped) rather than SwiftUI's VideoPlayer:
            // SwiftUI `VideoPlayer` (_AVKit_SwiftUI) aborts during Swift metadata
            // initialization on macOS, which crashed the editor. AVPlayerView avoids
            // that path and also gives native inline transport controls.
            AVPlayerViewRepresentable(player: model.player)
                .frame(maxWidth: .infinity)
                .frame(height: 360)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            transportRow
            timeline
            bottomBar
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: attachObserver)
        .onDisappear(perform: detachObserver)
    }

    // MARK: - Transport + speed

    private var transportRow: some View {
        HStack(spacing: 16) {
            Button(action: { model.togglePlay() }) {
                Image(systemName: model.player.timeControlStatus == .playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 32)
            }
            .buttonStyle(.plain)

            Text(timecode(currentTime) + " / " + timecode(model.trimEnd))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            if model.hasMicTrack {
                HStack(spacing: 6) {
                    Image(systemName: "mic.fill").font(.system(size: 12)).foregroundStyle(.secondary)
                    Slider(value: $model.micVolume, in: 0...3)
                        .frame(width: 110)
                        .onChange(of: model.micVolume) { _, _ in
                            Task { await model.applyMicVolumeToPreview() }
                        }
                    Text(String(format: "%.1f×", model.micVolume))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .leading)
                }
                .help("Microphone volume")
            }

            Picker("Speed", selection: $model.speed) {
                ForEach(speeds, id: \.self) { s in
                    Text(speedLabel(s)).tag(s)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 200)
            .labelsHidden()
            .onChange(of: model.speed) { _, _ in model.applySpeedIfPlaying() }
        }
    }

    // MARK: - Timeline

    private var timeline: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let dur = max(model.duration, 0.01)
            let startX = CGFloat(model.trimStart / dur) * w
            let endX = CGFloat(model.trimEnd / dur) * w
            let playX = CGFloat(min(max(currentTime, 0), dur) / dur) * w

            ZStack(alignment: .leading) {
                // Thumbnails
                HStack(spacing: 0) {
                    ForEach(Array(model.thumbnails.enumerated()), id: \.offset) { _, img in
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: w / CGFloat(max(model.thumbnails.count, 1)), height: 64)
                            .clipped()
                    }
                }
                .frame(width: w, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                // Dimmed outside-trim regions
                Rectangle().fill(.black.opacity(0.55)).frame(width: max(0, startX), height: 64)
                Rectangle().fill(.black.opacity(0.55)).frame(width: max(0, w - endX), height: 64)
                    .offset(x: endX)

                // Trim window border
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.accentColor, lineWidth: 2)
                    .frame(width: max(0, endX - startX), height: 64)
                    .offset(x: startX)

                // Playhead
                Rectangle().fill(.white).frame(width: 2, height: 72).offset(x: playX - 1, y: -4)

                // Handles — driven by the absolute pointer x in the timeline space so
                // they track the mouse 1:1 (no translation + moving-anchor double count).
                handle(at: startX) { locX in
                    let t = clampTime(Double(locX / w) * dur, min: 0, max: model.trimEnd - 0.2)
                    model.trimStart = t
                    model.seek(to: t); currentTime = t
                }
                handle(at: endX) { locX in
                    let t = clampTime(Double(locX / w) * dur, min: model.trimStart + 0.2, max: dur)
                    model.trimEnd = t
                    model.seek(to: t); currentTime = t
                }
            }
            .coordinateSpace(name: Self.timelineSpace)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.timelineSpace))
                    .onEnded { value in
                        let t = clampTime(Double(value.location.x / w) * dur, min: model.trimStart, max: model.trimEnd)
                        model.seek(to: t); currentTime = t
                    }
            )
        }
        .frame(height: 72)
    }

    private func handle(at x: CGFloat, onDragTo: @escaping (CGFloat) -> Void) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color.accentColor)
            .frame(width: 14, height: 72)
            .overlay(Rectangle().fill(.white.opacity(0.9)).frame(width: 2, height: 26))
            .offset(x: x - 7, y: -4)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.timelineSpace))
                    .onChanged { value in onDragTo(value.location.x) }
            )
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack {
            Button("Cancel") { model.onClose?() }
                .keyboardShortcut(.cancelAction)
            Spacer()
            if model.isExporting {
                ProgressView().controlSize(.small)
                Text("Exporting…").foregroundStyle(.secondary)
            }
            if let err = model.exportError {
                Text(err).foregroundStyle(.red).font(.caption).lineLimit(1)
            }
            Button("Export…") { promptSaveMode() }
                .keyboardShortcut(.defaultAction)
                .disabled(model.isExporting)
        }
    }

    private func promptSaveMode() {
        let alert = NSAlert()
        alert.messageText = "Export Recording"
        alert.informativeText = "How should the edited recording be saved?"
        alert.addButton(withTitle: "Save as New Copy")
        alert.addButton(withTitle: "Overwrite")
        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        let mode: VideoSaveMode?
        switch response {
        case .alertFirstButtonReturn: mode = .newCopy
        case .alertSecondButtonReturn: mode = .overwrite
        case .alertThirdButtonReturn: mode = .keepBoth
        default: mode = nil
        }
        guard let mode else { return }
        Task { await model.export(mode: mode) }
    }

    // MARK: - Time observer

    private func attachObserver() {
        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = model.player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            let t = CMTimeGetSeconds(time)
            currentTime = t
            // Stop at the out point when playing.
            if model.player.timeControlStatus == .playing, t >= model.trimEnd - 0.02 {
                model.player.pause()
                model.seek(to: model.trimEnd)
            }
        }
    }

    private func detachObserver() {
        if let timeObserver { model.player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        model.player.pause()
    }

    // MARK: - Helpers

    private func clampTime(_ v: Double, min lo: Double, max hi: Double) -> Double {
        Swift.min(Swift.max(v, lo), hi)
    }

    private func timecode(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func speedLabel(_ s: Float) -> String {
        s == 1.0 ? "1×" : (s == floor(s) ? "\(Int(s))×" : String(format: "%.1f×", s))
    }
}

// AppKit AVPlayerView wrapped for SwiftUI. Replaces SwiftUI's `VideoPlayer`, whose
// `_AVKit_SwiftUI` generic metadata initialization aborts on macOS.
struct AVPlayerViewRepresentable: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .inline
        view.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}
