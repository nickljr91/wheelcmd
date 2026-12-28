//
//  RecordingCountdownView.swift
//  wheelcmd
//
//  Full-screen 3-2-1 countdown shown right before recording starts. Plays a
//  soft boop on each tick (replacing the screenshot shutter). A small X (or Esc)
//  cancels before recording begins.
//

import SwiftUI

struct RecordingCountdownView: View {
    let start: Int
    let onFinish: () -> Void
    let onCancel: () -> Void

    @State private var value: Int
    @State private var bump = false
    @State private var cancelled = false

    init(start: Int = 3, onFinish: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.start = start
        self.onFinish = onFinish
        self.onCancel = onCancel
        _value = State(initialValue: start)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay(Circle().strokeBorder(.white.opacity(0.15), lineWidth: 1))
                .frame(width: 190, height: 190)
                .shadow(color: .black.opacity(0.35), radius: 24, y: 8)

            Text("\(value)")
                .font(.system(size: 120, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .id(value)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
        .scaleEffect(bump ? 1.06 : 1.0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            Button(action: cancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(.black.opacity(0.55)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.15), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Cancel (Esc)")
            .padding(.bottom, 64)
            .onHover { hovering in
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
        }
        .background(Button("", action: cancel).keyboardShortcut(.cancelAction).opacity(0))
        .task { await runCountdown() }
    }

    private func cancel() {
        guard !cancelled else { return }
        cancelled = true
        onCancel()
    }

    private func runCountdown() async {
        tick()
        while value > 1 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if cancelled || Task.isCancelled { return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { value -= 1 }
            tick()
        }
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        if cancelled || Task.isCancelled { return }
        onFinish()
    }

    private func tick() {
        RecordingSound.playBoop()
        withAnimation(.easeOut(duration: 0.12)) { bump = true }
        Task {
            try? await Task.sleep(nanoseconds: 140_000_000)
            withAnimation(.easeIn(duration: 0.2)) { bump = false }
        }
    }
}
