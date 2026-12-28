//
//  CaptureProvider.swift
//  wheelcmd
//
//  Who handles the wheel's Screenshot / Record quick actions.
//
//  wheelcmd's position is shortcuts, so the wheel's two capture buttons hand off to
//  another app: the macOS Screenshot utility (the default), one of the known
//  third-party tools (CleanShot X, Shottr, Snagit, Xnapper) or any other app the
//  user picks. External providers are driven by *sending that app's own hotkey*
//  (pre-mapped per provider, remappable in Settings → Capture because apps change
//  their bindings) or, where the app documents one, a URL command. The wheel
//  buttons show the provider's app icon.
//
//  `.builtIn` (wheelcmd's own capture stack) still exists but is hidden while
//  `FeatureFlags.captureEnabled` is off — see `AppSettings.captureProvider`.
//

import AppKit
import Foundation

// MARK: - Capture kind

/// The two quick actions on the wheel that a provider has to cover.
enum CaptureKind: String, CaseIterable, Identifiable {
    case screenshot
    case recording

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .screenshot: return "Screenshot"
        case .recording: return "Screen recording"
        }
    }

    /// SF Symbol used for the wheel button when the built-in provider is active,
    /// and as the small corner badge over an external provider's app icon.
    var symbolName: String {
        switch self {
        case .screenshot: return "camera.viewfinder"
        case .recording: return "video.fill"
        }
    }
}

// MARK: - Provider

enum CaptureProvider: String, Codable, CaseIterable, Identifiable {
    /// wheelcmd's own capture stack (mode chooser, preview, editor, history…).
    case builtIn = "built_in"
    /// The macOS Screenshot utility (⇧⌘3/4/5).
    case macOS = "macos"
    /// CleanShot X by MTW.
    case cleanShotX = "cleanshot_x"
    /// Shottr (screenshots only — it doesn't record video).
    case shottr = "shottr"
    /// TechSmith Snagit.
    case snagit = "snagit"
    /// Xnapper (screenshots only).
    case xnapper = "xnapper"
    /// Any other app the user picks; hotkeys must be set by hand.
    case customApp = "custom_app"

    var id: String { rawValue }

    /// Everything the "Capture app" dropdown offers, in display order: the known apps
    /// (shortcuts pre-mapped) followed by "Other app…".
    static let externalCases: [CaptureProvider] = [.macOS, .cleanShotX, .shottr, .snagit, .xnapper, .customApp]

    /// The apps wheelcmd knows the shortcuts / URL commands of (the dropdown minus "Other app…").
    static let knownApps: [CaptureProvider] = externalCases.filter { $0 != .customApp }

    /// The provider used when no external app has been picked yet.
    static let defaultExternal: CaptureProvider = .macOS

    var isExternal: Bool { self != .builtIn }

    var displayName: String {
        switch self {
        case .builtIn: return "wheelcmd (built-in)"
        case .macOS: return "macOS Screenshot"
        case .cleanShotX: return "CleanShot X"
        case .shottr: return "Shottr"
        case .snagit: return "Snagit"
        case .xnapper: return "Xnapper"
        case .customApp: return "Other app…"
        }
    }

    /// Bundle identifiers the app is known to ship under (direct + Setapp builds…).
    /// Apps whose identifier changes per release (Snagit is versioned by year) are
    /// found by name instead — see `applicationNamePrefixes`.
    var bundleIdentifiers: [String] {
        switch self {
        case .builtIn, .customApp, .snagit, .xnapper: return []
        case .macOS: return ["com.apple.screenshot.launcher"]
        case .cleanShotX: return ["pl.maketheweb.cleanshotx", "pl.maketheweb.cleanshotx-setapp"]
        case .shottr: return ["cc.ffitch.shottr"]
        }
    }

    /// The primary bundle identifier, when the app has a stable one.
    var bundleIdentifier: String? { bundleIdentifiers.first }

    /// App-bundle name prefixes looked up in the Applications folders when no bundle
    /// identifier matched ("Snagit" finds "Snagit 2024.app").
    var applicationNamePrefixes: [String] {
        switch self {
        case .builtIn, .customApp, .macOS: return []
        case .cleanShotX: return ["CleanShot X"]
        case .shottr: return ["Shottr"]
        case .snagit: return ["Snagit"]
        case .xnapper: return ["Xnapper"]
        }
    }

    /// Whether the provider is an app that must be running to receive its hotkey.
    /// macOS handles its capture shortcuts system-wide, so nothing needs launching.
    var requiresRunningApp: Bool {
        switch self {
        case .cleanShotX, .shottr, .snagit, .xnapper, .customApp: return true
        case .builtIn, .macOS: return false
        }
    }

    /// False for screenshot-only apps. Their Record button falls back to the macOS
    /// Screenshot toolbar (⇧⌘5), which the system handles without launching the app.
    var handlesRecording: Bool {
        switch self {
        case .shottr, .xnapper: return false
        case .builtIn, .macOS, .cleanShotX, .snagit, .customApp: return true
        }
    }

    /// Whether `kind` is served by the provider app itself (and so needs it running),
    /// as opposed to the system-wide macOS fallback.
    func needsRunningApp(for kind: CaptureKind) -> Bool {
        guard requiresRunningApp else { return false }
        return kind == .screenshot || handlesRecording
    }

    /// The hotkey wheelcmd sends for `kind` unless the user remapped it. These are the
    /// apps' documented defaults and only a starting point — apps change their bindings
    /// and users remap them, which is why every one is editable in Settings → Capture.
    /// - macOS: ⇧⌘4 (area/window selection) and ⇧⌘5 (the Screenshot toolbar, which is
    ///   where screen recording lives — macOS has no dedicated record shortcut).
    /// - CleanShot X: ⇧⌘4 Capture Area / ⇧⌘6 Record Screen — its defaults when it takes
    ///   over the system shortcuts during onboarding. URL commands are preferred by
    ///   default because they don't depend on the bindings at all.
    /// - Shottr: no documented default for area capture (its `shottr://grab/area` URL
    ///   command is used instead); no video, so Record sends the macOS ⇧⌘5.
    /// - Snagit: ⌃⇧C capture / ⌃⇧V video (TechSmith's documented Mac defaults).
    /// - Xnapper: ⌃⌥⌘4 capture; no video, so Record sends the macOS ⇧⌘5.
    /// - Custom apps have no known defaults.
    func defaultHotkey(for kind: CaptureKind) -> ShortcutConfig? {
        switch (self, kind) {
        case (.macOS, .screenshot): return ShortcutConfig(key: "4", modifiers: [.command, .shift])
        case (.macOS, .recording): return ShortcutConfig(key: "5", modifiers: [.command, .shift])
        case (.cleanShotX, .screenshot): return ShortcutConfig(key: "4", modifiers: [.command, .shift])
        case (.cleanShotX, .recording): return ShortcutConfig(key: "6", modifiers: [.command, .shift])
        case (.shottr, .screenshot): return nil
        case (.snagit, .screenshot): return ShortcutConfig(key: "C", modifiers: [.control, .shift])
        case (.snagit, .recording): return ShortcutConfig(key: "V", modifiers: [.control, .shift])
        case (.xnapper, .screenshot): return ShortcutConfig(key: "4", modifiers: [.command, .control, .option])
        case (.shottr, .recording), (.xnapper, .recording):
            // Screenshot-only apps: hand recording to the macOS Screenshot toolbar.
            return CaptureProvider.macOS.defaultHotkey(for: .recording)
        case (.builtIn, _), (.customApp, _): return nil
        }
    }

    /// Documented URL-scheme commands — a deterministic alternative to hotkeys for apps
    /// that publish one: CleanShot X (https://cleanshot.com/docs-api) and Shottr
    /// (https://shottr.cc/kb/urlschemes; screenshots only).
    func urlSchemeCommand(for kind: CaptureKind) -> URL? {
        switch (self, kind) {
        case (.cleanShotX, .screenshot): return URL(string: "cleanshot://capture-area")
        case (.cleanShotX, .recording): return URL(string: "cleanshot://record-screen")
        case (.shottr, .screenshot): return URL(string: "shottr://grab/area")
        default: return nil
        }
    }

    var supportsURLScheme: Bool { CaptureKind.allCases.contains { urlSchemeCommand(for: $0) != nil } }

    /// Title / detail for the "use URL commands" toggle in Settings.
    var urlCommandsToggleTitle: String {
        "Trigger \(displayName) with its URL commands instead of shortcuts"
    }

    var urlCommandsToggleDetail: String {
        switch self {
        case .cleanShotX:
            return "Uses cleanshot://capture-area and cleanshot://record-screen, so it works however CleanShot X's shortcuts are set."
        case .shottr:
            return "Uses shottr://grab/area for screenshots, so it works however Shottr's shortcuts are set. Recording still uses the shortcut below."
        default:
            return ""
        }
    }

    /// Footnote shown under the hotkey rows in Settings.
    var hotkeyHint: String {
        switch self {
        case .builtIn:
            return ""
        case .macOS:
            return "Sends the system shortcuts: ⇧⌘4 selects an area (press Space for a window), ⇧⌘5 opens the Screenshot toolbar with the recording options. Change them here if you remapped them in System Settings → Keyboard → Shortcuts → Screenshots."
        case .cleanShotX:
            return "Pre-mapped to CleanShot X's defaults. Make sure they match CleanShot X → Settings → Shortcuts (Capture Area / Record Screen), or keep the URL-command option on, which doesn't depend on shortcuts."
        case .shottr:
            return "Shottr's area capture is triggered with its URL command by default; turn that off and enter your Shottr shortcut to use the key instead. Shottr doesn't record video, so Record sends the macOS ⇧⌘5 toolbar shortcut unless you change it."
        case .snagit:
            return "Pre-mapped to Snagit's documented Mac defaults (⌃⇧C capture, ⌃⇧V video). Check them against Snagit → Settings → Shortcuts — they've changed between versions."
        case .xnapper:
            return "Pre-mapped to Xnapper's default ⌃⌥⌘4. Xnapper doesn't record video, so Record sends the macOS ⇧⌘5 toolbar shortcut unless you change it."
        case .customApp:
            return "Enter the shortcuts your app uses for taking a screenshot and starting a recording. If a shortcut is left empty, the wheel just opens the app."
        }
    }

    // MARK: Installation lookup

    /// Where the provider's app lives, or nil when it isn't installed.
    func applicationURL(customAppPath: String) -> URL? {
        switch self {
        case .builtIn:
            return Bundle.main.bundleURL
        case .customApp:
            let expanded = (customAppPath as NSString).expandingTildeInPath
            guard !expanded.isEmpty, FileManager.default.fileExists(atPath: expanded) else { return nil }
            return URL(fileURLWithPath: expanded)
        case .macOS, .cleanShotX, .shottr, .snagit, .xnapper:
            for bundleID in bundleIdentifiers {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    return url
                }
            }
            return Self.applicationURL(namePrefixes: applicationNamePrefixes)
        }
    }

    /// Folders scanned for known apps that can't be found by bundle identifier.
    static let applicationFolders: [URL] = [
        URL(fileURLWithPath: "/Applications"),
        URL(fileURLWithPath: "/Applications/Setapp"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
    ]

    /// First `.app` bundle in `folders` whose name starts with one of `namePrefixes`
    /// ("Snagit" matches "Snagit 2024.app"). Case-insensitive.
    static func applicationURL(namePrefixes: [String], folders: [URL] = applicationFolders) -> URL? {
        guard !namePrefixes.isEmpty else { return nil }
        let prefixes = namePrefixes.map { $0.lowercased() }
        for folder in folders {
            guard let entries = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ) else { continue }
            let match = entries
                .filter { $0.pathExtension == "app" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .first { entry in
                    let name = entry.deletingPathExtension().lastPathComponent.lowercased()
                    return prefixes.contains { name.hasPrefix($0) }
                }
            if let match { return match }
        }
        return nil
    }

    func isInstalled(customAppPath: String) -> Bool {
        applicationURL(customAppPath: customAppPath) != nil
    }

    /// The bundle identifier to check for a running instance. Prefers the installed
    /// bundle's own identifier (covers Setapp builds, custom apps and year-versioned
    /// apps), falling back to the first known one.
    func runningBundleIdentifier(customAppPath: String) -> String? {
        if let url = applicationURL(customAppPath: customAppPath),
           let installed = Bundle(url: url)?.bundleIdentifier {
            return installed
        }
        return bundleIdentifier
    }

    func isRunning(customAppPath: String) -> Bool {
        guard let bundleID = runningBundleIdentifier(customAppPath: customAppPath) else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Human-readable name for a custom app path ("CleanShot X" for "/Applications/CleanShot X.app").
    static func appDisplayName(atPath path: String) -> String {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        if let bundle = Bundle(url: url),
           let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String),
           !name.isEmpty {
            return name
        }
        return url.deletingPathExtension().lastPathComponent
    }

    /// What the wheel should call this provider in tooltips and Settings.
    func resolvedDisplayName(customAppPath: String) -> String {
        if self == .customApp, !customAppPath.isEmpty {
            return Self.appDisplayName(atPath: customAppPath)
        }
        return displayName
    }

    // MARK: Icon

    /// The app icon shown on the wheel's quick-action buttons for external providers.
    /// Falls back to the Screenshot utility's icon for macOS, or nil (caller shows a symbol).
    func icon(customAppPath: String) -> NSImage? {
        guard isExternal else { return nil }
        guard let url = applicationURL(customAppPath: customAppPath) else {
            // Not installed: still show *something* recognisable for the known apps.
            if self == .macOS { return NSImage(systemSymbolName: "camera.on.rectangle", accessibilityDescription: nil) }
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

// MARK: - Launcher

/// Turns a wheel quick action into "send this app its hotkey" (or open a URL command).
enum ExternalCaptureLauncher {

    /// A fully resolved decision; pure so it can be unit-tested without AppKit side effects.
    enum Plan: Equatable {
        /// Post the hotkey. `launchFirst` = the target app isn't running yet and must be
        /// started (and given a moment) before the key event will reach it.
        case sendHotkey(ShortcutConfig, launchFirst: Bool)
        /// Open a URL-scheme command (CleanShot X).
        case openURL(URL)
        /// No hotkey configured — just bring the app up.
        case openApp
        /// Nothing sensible to do; `reason` is user-facing.
        case unavailable(reason: String)
    }

    static func plan(
        kind: CaptureKind,
        provider: CaptureProvider,
        hotkey: ShortcutConfig?,
        useURLScheme: Bool,
        isInstalled: Bool,
        isRunning: Bool,
        providerName: String? = nil
    ) -> Plan {
        let name = providerName ?? provider.displayName
        guard provider.isExternal else {
            return .unavailable(reason: "Built-in capture is handled by wheelcmd itself.")
        }
        guard isInstalled else {
            return .unavailable(reason: "\(name) isn't installed.")
        }
        if useURLScheme, let url = provider.urlSchemeCommand(for: kind) {
            return .openURL(url)
        }
        guard let hotkey, !hotkey.key.trimmingCharacters(in: .whitespaces).isEmpty else {
            return provider.needsRunningApp(for: kind)
                ? .openApp
                : .unavailable(reason: "No \(kind.displayName.lowercased()) shortcut is set for \(name).")
        }
        let launchFirst = provider.needsRunningApp(for: kind) && !isRunning
        return .sendHotkey(hotkey, launchFirst: launchFirst)
    }

    /// Delay between launching a not-yet-running provider app and posting its hotkey.
    static let launchSettleDelay: TimeInterval = 1.5

    /// Resolve the plan from settings and carry it out.
    @MainActor
    @discardableResult
    static func trigger(_ kind: CaptureKind) -> Plan {
        let settings = AppSettings.shared
        let provider = settings.captureProvider
        let customPath = settings.captureCustomAppPath
        let plan = plan(
            kind: kind,
            provider: provider,
            hotkey: settings.captureHotkey(for: kind),
            useURLScheme: settings.captureUsesURLCommands,
            isInstalled: provider.isInstalled(customAppPath: customPath),
            isRunning: provider.isRunning(customAppPath: customPath),
            providerName: provider.resolvedDisplayName(customAppPath: customPath)
        )
        perform(plan, provider: provider, customAppPath: customPath)
        return plan
    }

    @MainActor
    static func perform(_ plan: Plan, provider: CaptureProvider, customAppPath: String) {
        switch plan {
        case .sendHotkey(let hotkey, let launchFirst):
            if launchFirst, let url = provider.applicationURL(customAppPath: customAppPath) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + launchSettleDelay) {
                        hotkey.execute()
                    }
                }
            } else {
                hotkey.execute()
            }
        case .openURL(let url):
            NSWorkspace.shared.open(url)
        case .openApp:
            if let url = provider.applicationURL(customAppPath: customAppPath) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
            }
        case .unavailable(let reason):
            print("Capture provider unavailable: \(reason)")
        }
    }
}
