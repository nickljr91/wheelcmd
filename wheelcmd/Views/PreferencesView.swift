//
//  PreferencesView.swift
//  wheelcmd
//
//  User preferences and settings
//

import SwiftUI

enum ActivationMethod: String, CaseIterable {
    case combination = "Key Combination"
    case doublePress = "Double Press"
    
    var id: String { rawValue }
}

enum SpecialKey: String, CaseIterable, Identifiable {
    case shift = "Shift"
    case command = "Command"
    case control = "Control"
    case option = "Option"
    case space = "Space"
    case capsLock = "Caps Lock"
    case fn = "Fn"
    
    var id: String { rawValue }
    
    var keyCode: String {
        switch self {
        case .shift: return "shift"
        case .command: return "command"
        case .control: return "control"
        case .option: return "option"
        case .space: return "space"
        case .capsLock: return "capslock"
        case .fn: return "fn"
        }
    }
    
    static func fromKeyCode(_ code: String) -> SpecialKey? {
        return allCases.first { $0.keyCode == code.lowercased() }
    }
}

struct PreferencesView: View {
    @ObservedObject var appSettings = AppSettings.shared

    // Draft (staged) activation configuration. Edits here do NOT take effect until
    // the user clicks "Apply"; "Revert" reloads these from the saved settings.
    @State private var draftMethod: ActivationMethod = .combination
    @State private var draftModifiers: Set<KeyModifier> = []
    @State private var draftKey: String = ""
    @State private var draftDoublePressKey: SpecialKey = .space
    @State private var draftThreshold: TimeInterval = 0.3

    // Hotkey recorder session state (edits a temp copy, folded into the draft on Save).
    @State private var isEditingHotkey = false
    @State private var tempModifiers: Set<KeyModifier> = []
    @State private var tempKey: String = ""
    
    var body: some View {
        Form {
            // Activation method
            Section("Activation") {
                Picker("Method", selection: $draftMethod) {
                    ForEach(ActivationMethod.allCases, id: \.id) { method in
                        Text(method.rawValue).tag(method)
                    }
                }
                .pickerStyle(.radioGroup)
            }

            // Key combination
            if draftMethod == .combination {
                Section("Key Combination") {
                    LabeledContent("Shortcut") {
                        HStack(spacing: Theme.Spacing.tight) {
                            Text(draftHotkeyDisplay)
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: Theme.Radius.small)
                                        .fill(Color.accentColor.opacity(0.15))
                                )
                            Button("Change…") { startEditingHotkey() }
                            Button("Reset") {
                                draftModifiers = [.shift]
                                draftKey = "z"
                            }
                        }
                    }

                    if isEditingHotkey {
                        HotkeyRecorderView(
                            modifiers: $tempModifiers,
                            key: $tempKey,
                            onSave: saveHotkey,
                            onCancel: cancelEditingHotkey
                        )
                    }
                }
            }

            // Double press
            if draftMethod == .doublePress {
                Section("Double Press") {
                    Picker("Key", selection: $draftDoublePressKey) {
                        ForEach(SpecialKey.allCases) { key in
                            Text(key.rawValue).tag(key)
                        }
                    }

                    LabeledContent("Time Threshold") {
                        HStack(spacing: Theme.Spacing.row) {
                            Slider(value: $draftThreshold, in: 0.1...1.0, step: 0.05)
                                .frame(width: 200)
                            Text("\(Int(draftThreshold * 1000))ms")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 50, alignment: .trailing)
                        }
                    }

                    Button("Reset to Defaults") {
                        draftDoublePressKey = .space
                        draftThreshold = 0.3
                    }
                }
            }

            // Apply / Revert — commits the staged activation configuration above.
            Section {
                HStack {
                    Button("Revert") { loadDraft() }
                        .disabled(!hasUnsavedChanges)

                    Spacer()

                    Button("Apply") { applyDraft() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canApply)
                }
            } footer: {
                Text(hasUnsavedChanges
                     ? "You have unsaved changes. Click Apply to activate them."
                     : "Activation method and hotkey changes take effect when you click Apply.")
            }

            // App behavior (applies immediately — independent of activation)
            Section("App Behavior") {
                Toggle(isOn: $appSettings.activateIfRunning) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Activate if already running")
                        Text("Bring an already-running app to the front instead of launching a new instance")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }

            // About hotkeys footer
            Section("About Hotkeys") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("• The wheel hotkey opens the radial menu at your cursor position")
                    Text("• Double press activation opens the wheel by pressing a key twice quickly")
                    Text("• Press ESC to close the menu without selecting an item")
                    Text("• Activation changes take effect when you click Apply")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: loadDraft)
    }

    // MARK: - Draft helpers

    /// The activation method currently saved in settings.
    private var savedMethod: ActivationMethod {
        appSettings.doublePressEnabled ? .doublePress : .combination
    }

    /// Display string for the staged hotkey (modifiers shown in canonical order).
    private var draftHotkeyDisplay: String {
        let ordered = KeyModifier.allCases.filter { draftModifiers.contains($0) }
        return ordered.map { $0.symbol }.joined() + draftKey.uppercased()
    }

    /// Whether the draft differs from what's saved.
    private var hasUnsavedChanges: Bool {
        if draftMethod != savedMethod { return true }
        if draftModifiers != Set(appSettings.wheelHotkeyModifiers) { return true }
        if draftKey != appSettings.wheelHotkeyKeyCode { return true }
        if draftDoublePressKey.keyCode != appSettings.doublePressKeyCode { return true }
        if draftThreshold != appSettings.doublePressTimeThreshold { return true }
        return false
    }

    /// Apply is enabled only when there are valid changes to commit.
    private var canApply: Bool {
        guard hasUnsavedChanges else { return false }
        if draftMethod == .combination && draftKey.trimmingCharacters(in: .whitespaces).isEmpty {
            return false
        }
        return true
    }

    /// Load the draft from saved settings (also used by Revert).
    private func loadDraft() {
        draftMethod = savedMethod
        draftModifiers = Set(appSettings.wheelHotkeyModifiers)
        draftKey = appSettings.wheelHotkeyKeyCode
        draftDoublePressKey = SpecialKey.fromKeyCode(appSettings.doublePressKeyCode) ?? .space
        draftThreshold = appSettings.doublePressTimeThreshold
        isEditingHotkey = false
    }

    /// Commit the staged configuration to settings (auto-persists via AppSettings).
    private func applyDraft() {
        appSettings.wheelHotkeyModifiers = Array(draftModifiers)
        appSettings.wheelHotkeyKeyCode = draftKey
        appSettings.doublePressKeyCode = draftDoublePressKey.keyCode
        appSettings.doublePressTimeThreshold = draftThreshold
        // Set the mode last so the key code is already in place when enabling double press.
        appSettings.doublePressEnabled = (draftMethod == .doublePress)
        isEditingHotkey = false
        ToastManager.shared.show("Activation settings saved")
    }

    // MARK: - Hotkey recorder session

    private func startEditingHotkey() {
        tempModifiers = draftModifiers
        tempKey = draftKey
        isEditingHotkey = true
    }

    /// Fold the recorded keys into the draft (still not committed until Apply).
    private func saveHotkey() {
        draftModifiers = tempModifiers
        draftKey = tempKey
        isEditingHotkey = false
    }

    private func cancelEditingHotkey() {
        isEditingHotkey = false
    }
}

// MARK: - Hotkey Recorder View
struct HotkeyRecorderView: View {
    @Binding var modifiers: Set<KeyModifier>
    @Binding var key: String
    var onSave: () -> Void
    var onCancel: () -> Void
    
    @State private var isRecording = false
    @FocusState private var isFocused: Bool
    
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("Press your desired hotkey:")
                    .font(.caption)
                
                Spacer()
            }
            
            HStack(spacing: 12) {
                // Modifier checkboxes
                ForEach(KeyModifier.allCases, id: \.self) { modifier in
                    Toggle(isOn: Binding(
                        get: { modifiers.contains(modifier) },
                        set: { isOn in
                            if isOn {
                                modifiers.insert(modifier)
                            } else {
                                modifiers.remove(modifier)
                            }
                        }
                    )) {
                        Text(modifier.displayName)
                            .font(.caption)
                    }
                    .toggleStyle(.checkbox)
                }
                
                Text("+")
                    .foregroundColor(.secondary)
                
                // Key input field
                TextField("Key", text: $key)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                    .focused($isFocused)
                    .onAppear {
                        isFocused = true
                    }
                
                Spacer()
            }
            
            HStack {
                Button("Cancel") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)
                
                Button("Save") {
                    onSave()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(key.isEmpty)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.small)
                .fill(Color(NSColor.textBackgroundColor))
        )
    }
}

#Preview {
    PreferencesView()
}
