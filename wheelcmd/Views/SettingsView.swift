//
//  SettingsView.swift
//  wheelcmd
//
//  Main settings view with tabs for different configuration approaches
//

import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @State private var selectedTab = 0
    
    var body: some View {
        TabView(selection: $selectedTab) {
            AppConfigurationView()
                .tabItem {
                    Label("Configuration", systemImage: "list.bullet.rectangle")
                }
                .tag(0)
            
            PreferencesView()
                .tabItem {
                    Label("Preferences", systemImage: "gearshape")
                }
                .tag(1)

            CaptureSettingsView()
                .tabItem {
                    Label("Capture", systemImage: "camera.viewfinder")
                }
                .tag(2)

            AISearchSettingsView()
                .tabItem {
                    Label("Ask AI", systemImage: "sparkles")
                }
                .tag(5)

            AutomationsSettingsView()
                .tabItem {
                    Label("Automations", systemImage: "clock.arrow.2.circlepath")
                }
                .tag(7)

            MenuBarSettingsView()
                .tabItem {
                    Label("Menu Bar", systemImage: "menubar.rectangle")
                }
                .tag(6)

            AboutView()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
                .tag(4)
        }
        .frame(minWidth: 800, minHeight: 700)
        .withToast()
        .onReceive(NotificationCenter.default.publisher(for: .openMenuBarSettings)) { _ in
            selectedTab = 6
        }
        .onReceive(NotificationCenter.default.publisher(for: .openAutomationsSettings)) { _ in
            selectedTab = 7
        }
        // Front-most + centering on the active screen is handled centrally in
        // AppDelegate.windowDidBecomeKey (works reliably on every reopen).
    }
}

// MARK: - Capture Settings (screenshots + recordings)
struct CaptureSettingsView: View {
    @ObservedObject var appSettings = AppSettings.shared

    @State private var editingHotkeyKind: CaptureKind?
    @State private var tempModifiers: Set<KeyModifier> = []
    @State private var tempKey = ""
    @State private var accessibilityGranted = AXIsProcessTrusted()

    var body: some View {
        Form {
            providerSection

            if appSettings.usesBuiltInCapture {
                Section("Screenshots") {
                    folderField(
                        path: appSettings.screenshotSaveFolder,
                        expanded: appSettings.screenshotSaveFolderExpanded,
                        onChoose: { chooseFolder(forRecording: false) },
                        onReset: { appSettings.screenshotSaveFolder = AppSettings.defaultScreenshotSaveFolder }
                    )
                    if !folderExists(appSettings.screenshotSaveFolderExpanded) {
                        warning("This folder doesn't exist yet — screenshots may fail to save.")
                    }

                    Picker("Default mode", selection: $appSettings.screenshotCaptureMode) {
                        ForEach(ScreenshotConfig.CaptureMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)

                    Toggle("Open screenshot after capture", isOn: $appSettings.screenshotOpenAfterCapture)
                }

                Section("Recordings") {
                    Toggle("Save to the same folder as screenshots", isOn: $appSettings.recordingUsesScreenshotFolder)

                    if appSettings.recordingUsesScreenshotFolder {
                        LabeledContent("Save to") {
                            Text(appSettings.screenshotSaveFolder)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        folderField(
                            path: appSettings.recordingSaveFolder,
                            expanded: appSettings.recordingSaveFolderExpanded,
                            onChoose: { chooseFolder(forRecording: true) },
                            onReset: { appSettings.recordingSaveFolder = AppSettings.defaultRecordingSaveFolder }
                        )
                        if !folderExists(appSettings.recordingSaveFolderExpanded) {
                            warning("This folder doesn't exist yet — recordings may fail to save.")
                        }
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("These settings control the Screenshot and Record buttons on the wheel.")
                        Text("screenshot-<mode>-<timestamp>.png · recording-<timestamp>.mov")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Capture")
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityGranted = AXIsProcessTrusted()
        }
    }

    // MARK: Provider (built-in vs. external app)

    private var provider: CaptureProvider { appSettings.captureProvider }
    private var providerName: String { provider.resolvedDisplayName(customAppPath: appSettings.captureCustomAppPath) }
    private var usesURLCommands: Bool { provider.supportsURLScheme && appSettings.captureUsesURLCommands }

    /// Whether the hotkey row for `kind` is moot because a URL command handles it.
    private func urlCommandHandles(_ kind: CaptureKind) -> Bool {
        appSettings.captureUsesURLCommands && provider.urlSchemeCommand(for: kind) != nil
    }

    @ViewBuilder
    private var providerSection: some View {
        Section {
            if FeatureFlags.captureEnabled {
                // wheelcmd's own capture stack is only offered while it is enabled.
                Toggle(isOn: $appSettings.usesBuiltInCapture) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Use wheelcmd's built-in Screenshot & Record")
                        Text("Off: the wheel's two capture buttons hand off to another app by sending its shortcut, and show that app's icon.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("The wheel's Screenshot and Record buttons hand off to the app you pick here by sending its shortcut (or URL command), and show that app's icon. Pick a known app to get its default shortcuts, then adjust them if yours differ.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !appSettings.usesBuiltInCapture {
                Picker("Capture app", selection: $appSettings.captureProvider) {
                    ForEach(CaptureProvider.knownApps) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                    Divider()
                    Text(CaptureProvider.customApp.displayName).tag(CaptureProvider.customApp)
                }
                .pickerStyle(.menu)

                if provider == .customApp {
                    customAppRow
                }

                installStatusRow

                ForEach(CaptureKind.allCases) { kind in
                    hotkeyRow(kind)
                }

                if let kind = editingHotkeyKind {
                    HotkeyRecorderView(
                        modifiers: $tempModifiers,
                        key: $tempKey,
                        onSave: { saveHotkey(for: kind) },
                        onCancel: { editingHotkeyKind = nil }
                    )
                    Text("Tip: use a single character (\"4\"), a letter, or a name such as \"space\" / \"F5\".")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if provider.supportsURLScheme {
                    Toggle(isOn: $appSettings.captureUsesURLCommands) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(provider.urlCommandsToggleTitle)
                            Text(provider.urlCommandsToggleDetail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Text(provider.hotkeyHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !accessibilityGranted && !(urlCommandHandles(.screenshot) && urlCommandHandles(.recording)) {
                    warning("Sending shortcuts to another app needs Accessibility access (System Settings → Privacy & Security → Accessibility).")
                }
            }
        } header: {
            Text("Wheel capture buttons")
        }
    }

    @ViewBuilder
    private var customAppRow: some View {
        LabeledContent("App") {
            HStack(spacing: Theme.Spacing.tight) {
                if appSettings.captureCustomAppPath.isEmpty {
                    Text("None chosen")
                        .foregroundStyle(.secondary)
                } else {
                    if let icon = CaptureProvider.customApp.icon(customAppPath: appSettings.captureCustomAppPath) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 18, height: 18)
                    }
                    Text(CaptureProvider.appDisplayName(atPath: appSettings.captureCustomAppPath))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(appSettings.captureCustomAppPath)
                }
                Spacer()
                Button("Choose…") { chooseCaptureApp() }
            }
        }
    }

    @ViewBuilder
    private var installStatusRow: some View {
        let path = appSettings.captureCustomAppPath
        if provider == .customApp && path.isEmpty {
            warning("Choose the app the wheel should hand capture off to.")
        } else if !provider.isInstalled(customAppPath: path) {
            warning("\(providerName) isn't installed — the wheel's capture buttons will do nothing until it is.")
        } else {
            HStack(spacing: 6) {
                if let icon = provider.icon(customAppPath: path) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 16, height: 16)
                }
                Text("\(providerName) detected — the wheel buttons now show its icon.")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func hotkeyRow(_ kind: CaptureKind) -> some View {
        LabeledContent(kind.displayName) {
            HStack(spacing: Theme.Spacing.tight) {
                Text(appSettings.captureHotkeyDisplay(for: kind))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.small)
                            .fill(Color.accentColor.opacity(0.15))
                    )
                Button("Change…") { startEditingHotkey(kind) }
                if provider.defaultHotkey(for: kind) != nil {
                    Button("Reset") { appSettings.resetCaptureHotkey(for: kind) }
                } else if appSettings.captureHotkey(for: kind) != nil {
                    Button("Clear") { appSettings.setCaptureHotkey(nil, for: kind) }
                }
            }
        }
        .disabled(urlCommandHandles(kind))
        .opacity(urlCommandHandles(kind) ? 0.5 : 1)
    }

    private func startEditingHotkey(_ kind: CaptureKind) {
        let current = appSettings.captureHotkey(for: kind)
        tempModifiers = Set(current?.modifiers ?? [])
        tempKey = current?.key ?? ""
        editingHotkeyKind = kind
    }

    private func saveHotkey(for kind: CaptureKind) {
        let key = tempKey.trimmingCharacters(in: .whitespaces)
        let ordered = KeyModifier.allCases.filter { tempModifiers.contains($0) }
        appSettings.setCaptureHotkey(key.isEmpty ? nil : ShortcutConfig(key: key, modifiers: ordered), for: kind)
        editingHotkeyKind = nil
    }

    private func chooseCaptureApp() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.prompt = "Choose"
        panel.message = "Choose the app that should take screenshots and recordings"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        appSettings.captureCustomAppPath = url.path
        // A new app means new (unknown) shortcuts — clear whatever the previous one used.
        appSettings.resetCaptureHotkeysToDefaults()
    }

    // MARK: Folders

    @ViewBuilder
    private func folderField(path: String, expanded: String, onChoose: @escaping () -> Void, onReset: @escaping () -> Void) -> some View {
        LabeledContent("Save to") {
            HStack(spacing: Theme.Spacing.tight) {
                Text(path)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(expanded)
                Button("Choose…", action: onChoose)
                Button("Reset", action: onReset)
            }
        }
    }

    @ViewBuilder
    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundColor(.orange)
    }

    private func folderExists(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        return exists && isDir.boolValue
    }

    private func chooseFolder(forRecording: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = forRecording ? "Choose a folder to save recordings" : "Choose a folder to save screenshots"
        panel.directoryURL = URL(fileURLWithPath: forRecording ? appSettings.recordingSaveFolderExpanded : appSettings.screenshotSaveFolderExpanded)

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let stored = Self.portablePath(url.path)
        if forRecording {
            appSettings.recordingSaveFolder = stored
        } else {
            appSettings.screenshotSaveFolder = stored
        }
    }

    /// Store with a leading `~` when inside the home directory for portability.
    private static func portablePath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}

// MARK: - About View
struct AboutView: View {
    private let contentWidth: CGFloat = 400

    var body: some View {
        VStack(spacing: Theme.Spacing.section) {
            Image(nsImage: NSImage(named: NSImage.applicationIconName) ?? NSImage())
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 96, height: 96)
                .accessibilityLabel("wheelcmd")

            Text("wheelcmd")
                .font(.largeTitle)
                .fontWeight(.bold)

            Text("Menu & Shortcuts Configuration")
                .font(.title3)
                .foregroundColor(.secondary)

            Divider()
                .frame(width: contentWidth)

            VStack(alignment: .leading, spacing: Theme.Spacing.row) {
                Text("Configuration Tabs:")
                    .font(.headline)
                
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                    HStack(alignment: .top, spacing: Theme.Spacing.row) {
                        Image(systemName: "list.bullet.rectangle")
                            .foregroundColor(.accentColor)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Configuration")
                                .fontWeight(.semibold)
                            Text("Table-based editing for global and per-app menu configurations with import/export support")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    HStack(alignment: .top, spacing: Theme.Spacing.row) {
                        Image(systemName: "square.grid.3x3")
                            .foregroundColor(.accentColor)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Visual Builder")
                                .fontWeight(.semibold)
                            Text("Visual editor with tree view for both global and per-app configurations")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .frame(width: contentWidth, alignment: .leading)

            Divider()
                .frame(width: contentWidth)

            VStack(spacing: Theme.Spacing.tight) {
                Text("Features:")
                    .font(.headline)

                VStack(alignment: .leading, spacing: 4) {
                    FeatureRow(icon: "app.connected.to.app.below.fill", text: "App context detection - menus change based on active app")
                    FeatureRow(icon: "app.badge.checkmark", text: "Per-app custom menu configurations")
                    FeatureRow(icon: "square.and.arrow.up", text: "Import/Export configurations")
                    FeatureRow(icon: "exclamationmark.triangle", text: "Duplicate shortcut validation")
                    FeatureRow(icon: "arrow.clockwise", text: "Live reload support")
                    FeatureRow(icon: "keyboard", text: "Custom shortcut bindings")
                }
                .frame(width: contentWidth, alignment: .leading)
            }
            
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FeatureRow: View {
    let icon: String
    let text: String
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(.accentColor)
                .frame(width: 20)
            Text(text)
                .font(.caption)
        }
    }
}

#Preview {
    SettingsView()
}
