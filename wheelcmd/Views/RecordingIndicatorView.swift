//
//  RecordingIndicatorView.swift
//  wheelcmd
//
//  The small floating pill shown while a screen recording is in progress:
//  a pulsing red dot, elapsed time, and a Stop button.
//

import SwiftUI

struct RecordingIndicatorView: View {
    @ObservedObject var recorder = ScreenRecordingManager.shared
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color.red)
                .frame(width: 10, height: 10)
                .opacity(pulse ? 0.35 : 1.0)
                .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                .onAppear { pulse = true }

            Text(recorder.elapsedDisplay)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundColor(.white)

            Button {
                Task { await ScreenRecordingManager.shared.stop() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text("Stop")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.red.opacity(0.9)))
            }
            .buttonStyle(.plain)
            .help("Stop recording (⇧⌘2)")
            .onHover { hovering in
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(Color(red: 0.1, green: 0.1, blue: 0.1).opacity(0.9))
                .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 1))
        )
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        .fixedSize()
    }
}
