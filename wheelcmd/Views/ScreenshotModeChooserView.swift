//
//  ScreenshotModeChooserView.swift
//  wheelcmd
//
//  The translucent capture-mode option bar (full screen / free size / window).
//

import SwiftUI

struct ScreenshotModeChooserView: View {
    let onSelect: (ScreenshotConfig.CaptureMode) -> Void
    let onScrolling: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            modeButton(.fullScreen, icon: "rectangle.inset.filled", label: "Full Screen", key: "1")
            modeButton(.selection, icon: "rectangle.dashed", label: "Free Size", key: "2")
            modeButton(.frontWindow, icon: "macwindow", label: "Window", key: "3")
            ModeButton(icon: "arrow.up.and.down.text.horizontal", label: "Scrolling", action: onScrolling)
                .background(
                    Button("", action: onScrolling)
                        .keyboardShortcut("4", modifiers: [])
                        .opacity(0)
                )

            Divider().frame(height: 34).padding(.horizontal, 1)

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(.primary.opacity(0.06)))
            }
            .buttonStyle(PressableChipStyle())
            .help("Cancel (Esc)")
        }
        .padding(8)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 16, y: 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            // Invisible Esc handler.
            Button("", action: onCancel)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
        )
    }

    private func modeButton(_ mode: ScreenshotConfig.CaptureMode,
                            icon: String,
                            label: String,
                            key: Character) -> some View {
        ModeButton(icon: icon, label: label) { onSelect(mode) }
            // Number-key shortcut for quick selection.
            .background(
                Button("", action: { onSelect(mode) })
                    .keyboardShortcut(KeyEquivalent(key), modifiers: [])
                    .opacity(0)
            )
    }
}

/// A single mode tile — matches the recording chooser (minimal icon, hover
/// highlight, press animation).
private struct ModeButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .regular))
                Text(label)
                    .font(.system(size: 9.5, weight: .medium))
            }
            .frame(width: 74, height: 46)
            .foregroundStyle(hovering ? Color.accentColor : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.primary.opacity(hovering ? 0.1 : 0.045))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableChipStyle())
        .onHover { hovering = $0 }
        .help(label)
    }
}

/// Tiny always-on-top hint shown during an interactive capture, telling the user
/// they can back out to the mode chooser. Rendered in a `sharingType = .none`
/// panel so it never lands in the screenshot itself.
struct ScreenshotCaptureHintView: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "escape")
                .font(.system(size: 11, weight: .semibold))
            Text("Press Esc for another capture option")
                .font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(.white.opacity(0.95))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            Capsule().fill(Color.black.opacity(0.8))
        )
        .overlay(
            Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
