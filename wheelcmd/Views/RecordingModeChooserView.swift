//
//  RecordingModeChooserView.swift
//  wheelcmd
//
//  Translucent bar shown above the Dock to pick a recording mode and toggle
//  microphone / system audio / webcam before recording. Minimal chips; menu
//  chips put a chevron beside the label.
//

import SwiftUI

enum RecordingChooserMode {
    case fullScreen, window, region
}

/// Scales/dims a control briefly on press so a tap reads as "clicked".
struct PressableChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1.0)
            .opacity(configuration.isPressed ? 0.7 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

struct RecordingModeChooserView: View {
    /// (mode, includeMicrophone, includeSystemAudio)
    let onSelect: (RecordingChooserMode, Bool, Bool) -> Void
    let onCancel: () -> Void

    @State private var micOn = true
    @State private var systemOn = true

    var body: some View {
        HStack(spacing: 6) {
            ModeButton(icon: "rectangle.inset.filled", label: "Full") {
                onSelect(.fullScreen, micOn, systemOn)
            }
            .background(shortcut("1") { onSelect(.fullScreen, micOn, systemOn) })

            ModeButton(icon: "rectangle.dashed", label: "Free Size") {
                onSelect(.region, micOn, systemOn)
            }
            .background(shortcut("2") { onSelect(.region, micOn, systemOn) })

            Divider().frame(height: 34).padding(.horizontal, 1)

            ToggleChip(icon: systemOn ? "speaker.wave.2.fill" : "speaker.slash.fill", label: "System", isOn: $systemOn)
            MicChip(isOn: $micOn)
            WebcamChip()

            Divider().frame(height: 34).padding(.horizontal, 1)

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(.primary.opacity(0.06)))
            }
            .buttonStyle(PressableChipStyle())
        }
        .padding(8)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(.white.opacity(0.1), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 16, y: 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Button("", action: onCancel).keyboardShortcut(.cancelAction).opacity(0))
    }

    private func shortcut(_ key: KeyEquivalent, _ action: @escaping () -> Void) -> some View {
        Button("", action: action).keyboardShortcut(key, modifiers: []).opacity(0)
    }
}

// MARK: - Chip shared metrics

private enum Chip {
    static let width: CGFloat = 58
    static let height: CGFloat = 46
    static let iconSize: CGFloat = 15
    static let labelSize: CGFloat = 9.5
    static let corner: CGFloat = 9
}

private struct ModeButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: Chip.iconSize, weight: .regular))
                Text(label).font(.system(size: Chip.labelSize, weight: .medium))
            }
            .frame(width: Chip.width + 8, height: Chip.height)
            .foregroundStyle(hovering ? Color.accentColor : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: Chip.corner, style: .continuous)
                    .fill(.primary.opacity(hovering ? 0.1 : 0.045))
            )
            .contentShape(Rectangle()) // whole tile is clickable, not just the icon
        }
        .buttonStyle(PressableChipStyle())
        .onHover { hovering = $0 }
    }
}

private struct ToggleChip: View {
    let icon: String
    let label: String
    @Binding var isOn: Bool
    @State private var hovering = false

    var body: some View {
        Button { isOn.toggle() } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: Chip.iconSize, weight: .regular))
                Text(label).font(.system(size: Chip.labelSize, weight: .medium))
            }
            .frame(width: Chip.width, height: Chip.height)
            .foregroundStyle(isOn ? Color.accentColor : (hovering ? Color.primary : Color.secondary))
            .background(chipBackground(isOn: isOn, hovering: hovering))
            .contentShape(Rectangle()) // whole tile is clickable, not just the icon
        }
        .buttonStyle(PressableChipStyle())
        .onHover { hovering = $0 }
    }
}

/// A chip whose centered icon+label toggles, with a right-hand chevron column
/// (vertically centered, divided by a faint separator) that opens a menu.
private struct MenuChip<MenuContent: View>: View {
    let icon: String
    let label: String
    let isOn: Bool
    var help: String = ""
    let onToggle: () -> Void
    @ViewBuilder let menuContent: () -> MenuContent
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onToggle) {
                VStack(spacing: 4) {
                    Image(systemName: icon).font(.system(size: Chip.iconSize, weight: .regular))
                    Text(label).font(.system(size: Chip.labelSize, weight: .medium))
                }
                .frame(width: Chip.width, height: Chip.height)
                .contentShape(Rectangle()) // whole left column toggles (chevron column is separate)
            }
            .buttonStyle(PressableChipStyle())

            Rectangle()
                .fill(.primary.opacity(0.13))
                .frame(width: 1, height: Chip.height * 0.5)

            Menu {
                menuContent()
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 8, weight: .bold))
                    .opacity(0.55)
                    .frame(width: 18, height: Chip.height) // full height → vertically centered
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help(help)
        }
        .foregroundStyle(isOn ? Color.accentColor : (hovering ? Color.primary : Color.secondary))
        .background(chipBackground(isOn: isOn, hovering: hovering))
        .onHover { hovering = $0 }
    }
}

private struct MicChip: View {
    @Binding var isOn: Bool
    @ObservedObject private var audio = RecordingAudioSettings.shared

    var body: some View {
        MenuChip(
            icon: isOn ? "mic.fill" : "mic.slash.fill",
            label: "Mic",
            isOn: isOn,
            help: "Microphone: \(audio.selectedMicName)",
            onToggle: { isOn.toggle() }
        ) {
            Button { audio.micDeviceUID = nil } label: {
                if audio.micDeviceUID == nil { Label("Default", systemImage: "checkmark") } else { Text("Default") }
            }
            ForEach(audio.micDevices(), id: \.uid) { device in
                Button { audio.micDeviceUID = device.uid; isOn = true } label: {
                    if audio.micDeviceUID == device.uid { Label(device.name, systemImage: "checkmark") } else { Text(device.name) }
                }
            }
        }
    }
}

private struct WebcamChip: View {
    @ObservedObject private var webcam = WebcamController.shared
    private let fovPresets: [(name: String, crop: CGFloat)] = [
        ("Wide", 1.0), ("Standard", 1.5), ("Close-up", 2.6)
    ]

    var body: some View {
        MenuChip(
            icon: webcam.isEnabled ? "video.fill" : "video.slash.fill",
            label: "Webcam",
            isOn: webcam.isEnabled,
            help: "Webcam shape & field of view",
            onToggle: { webcam.toggle(on: ActionExecutorFactory.currentScreen) }
        ) {
            Section("Shape") {
                Button { webcam.shape = .circle } label: {
                    if webcam.shape == .circle { Label("Circle", systemImage: "checkmark") } else { Text("Circle") }
                }
                Button { webcam.shape = .roundedSquare } label: {
                    if webcam.shape == .roundedSquare { Label("Rounded Square", systemImage: "checkmark") } else { Text("Rounded Square") }
                }
            }
            Section("Field of View") {
                ForEach(fovPresets, id: \.name) { preset in
                    Button { webcam.zoom = preset.crop } label: {
                        if abs(webcam.zoom - preset.crop) < 0.01 { Label(preset.name, systemImage: "checkmark") } else { Text(preset.name) }
                    }
                }
            }
        }
    }
}

// MARK: - Shared chip pieces

private func chipBackground(isOn: Bool, hovering: Bool = false) -> some View {
    RoundedRectangle(cornerRadius: Chip.corner, style: .continuous)
        .fill(isOn
              ? Color.accentColor.opacity(hovering ? 0.24 : 0.15)
              : Color.primary.opacity(hovering ? 0.12 : 0.045))
        .overlay(
            RoundedRectangle(cornerRadius: Chip.corner, style: .continuous)
                .strokeBorder(isOn ? Color.accentColor.opacity(0.45) : .clear, lineWidth: 1)
        )
}
