//
//  AppSettings.swift
//  wheelcmd
//
//  Application settings and preferences
//

import Foundation
import SwiftUI
import Carbon
import Combine

// MARK: - App Settings
class AppSettings: ObservableObject {
    static let shared = AppSettings()
    
    // Keys for UserDefaults
    private let wheelHotkeyModifiersKey = "wheelHotkeyModifiers"
    private let wheelHotkeyKeyCodeKey = "wheelHotkeyKeyCode"
    private let doublePressEnabledKey = "doublePressEnabled"
    private let doublePressKeyCodeKey = "doublePressKeyCode"
    private let doublePressTimeThresholdKey = "doublePressTimeThreshold"
    private let activateIfRunningKey = "activateIfRunning"
    private let screenshotSaveFolderKey = "screenshotSaveFolder"
    private let screenshotCaptureModeKey = "screenshotCaptureMode"
    private let screenshotOpenAfterCaptureKey = "screenshotOpenAfterCapture"
    private let recordingSaveFolderKey = "recordingSaveFolder"
    private let recordingUsesScreenshotFolderKey = "recordingUsesScreenshotFolder"
    private let commandPaletteEnabledKey = "commandPaletteEnabled"
    private let wheelTypeToAskEnabledKey = "wheelTypeToAskEnabled"
    private let searchHotkeyModifiersKey = "searchHotkeyModifiers"
    private let searchHotkeyKeyCodeKey = "searchHotkeyKeyCode"
    private let llmProviderKey = "llmProvider"
    private let llmModelKey = "llmModel"
    private let webSearchEnabledKey = "webSearchEnabled"
    private let webSearchFastModeKey = "webSearchFastMode"
    private let aiScriptSaveFolderKey = "aiScriptSaveFolder"
    private let saveChatHistoryKey = "saveChatHistory"
    private let notesExportFolderKey = "notesExportFolder"
    private let notesExportAccountKey = "notesExportAccount"
    private let menuBarCollapseEnabledKey = "menuBarCollapseEnabled"
    private let menuBarIsCollapsedKey = "menuBarIsCollapsed"
    private let menuBarAutoCollapseSecondsKey = "menuBarAutoCollapseSeconds"
    private let menuBarFavouriteBundleIDsKey = "menuBarFavouriteBundleIDs"
    private let menuBarChevronShowsListKey = "menuBarChevronShowsList"
    private let captureProviderKey = "captureProvider"
    private let lastExternalCaptureProviderKey = "lastExternalCaptureProvider"
    private let captureScreenshotHotkeyKey = "captureScreenshotHotkey"
    private let captureRecordingHotkeyKey = "captureRecordingHotkey"
    private let captureCustomAppPathKey = "captureCustomAppPath"
    private let cleanShotUsesURLSchemeKey = "cleanShotUsesURLScheme"

    /// Maximum number of menu-bar apps a user can pin as favourites (always visible
    /// while the rest of the menu bar is collapsed).
    static let menuBarFavouritesLimit = 5

    /// Default folder for AI-generated scripts.
    static let defaultAIScriptSaveFolder = "~/Downloads"

    /// Default screenshot save location used when the user hasn't chosen one.
    static let defaultScreenshotSaveFolder = "~/Desktop"
    /// Default recording save location used when the user picks a custom folder.
    static let defaultRecordingSaveFolder = "~/Desktop"
    
    // Published properties for UI binding
    @Published var wheelHotkeyModifiers: [KeyModifier] {
        didSet {
            saveWheelHotkey()
        }
    }
    
    @Published var wheelHotkeyKeyCode: String {
        didSet {
            saveWheelHotkey()
        }
    }
    
    // Double press settings
    @Published var doublePressEnabled: Bool {
        didSet {
            saveDoublePressSettings()
        }
    }
    
    @Published var doublePressKeyCode: String {
        didSet {
            saveDoublePressSettings()
        }
    }
    
    @Published var doublePressTimeThreshold: TimeInterval {
        didSet {
            saveDoublePressSettings()
        }
    }
    
    @Published var activateIfRunning: Bool {
        didSet {
            UserDefaults.standard.set(activateIfRunning, forKey: activateIfRunningKey)
        }
    }

    // MARK: Screen capture settings

    /// Folder screenshots are saved to (supports a leading `~`). Default: ~/Desktop.
    @Published var screenshotSaveFolder: String {
        didSet {
            UserDefaults.standard.set(screenshotSaveFolder, forKey: screenshotSaveFolderKey)
        }
    }

    /// Default capture mode used by the wheel's quick screenshot button.
    @Published var screenshotCaptureMode: ScreenshotConfig.CaptureMode {
        didSet {
            UserDefaults.standard.set(screenshotCaptureMode.rawValue, forKey: screenshotCaptureModeKey)
        }
    }

    /// Whether to open each screenshot after it's captured.
    @Published var screenshotOpenAfterCapture: Bool {
        didSet {
            UserDefaults.standard.set(screenshotOpenAfterCapture, forKey: screenshotOpenAfterCaptureKey)
        }
    }

    /// When true, recordings save to the same folder as screenshots. Default: true.
    @Published var recordingUsesScreenshotFolder: Bool {
        didSet {
            UserDefaults.standard.set(recordingUsesScreenshotFolder, forKey: recordingUsesScreenshotFolderKey)
        }
    }

    /// Custom folder for recordings (used when `recordingUsesScreenshotFolder` is false).
    @Published var recordingSaveFolder: String {
        didSet {
            UserDefaults.standard.set(recordingSaveFolder, forKey: recordingSaveFolderKey)
        }
    }

    // MARK: Capture provider (who handles the wheel's Screenshot / Record buttons)

    /// Which app the wheel's two capture buttons hand off to (by sending its hotkey or
    /// URL command). `.builtIn` = wheelcmd's own capture stack, which is hidden while
    /// `FeatureFlags.captureEnabled` is off — a stored `.builtIn` is then resolved to
    /// the last external app used (macOS Screenshot the first time) at load, see
    /// `resolvedCaptureProvider`. Changing the provider re-maps both hotkeys to the new
    /// provider's defaults (the user can then remap them).
    @Published var captureProvider: CaptureProvider {
        didSet {
            UserDefaults.standard.set(captureProvider.rawValue, forKey: captureProviderKey)
            if captureProvider.isExternal {
                UserDefaults.standard.set(captureProvider.rawValue, forKey: lastExternalCaptureProviderKey)
            }
            if captureProvider != oldValue {
                resetCaptureHotkeysToDefaults()
            }
        }
    }

    /// Hotkey sent to the external provider for a screenshot (nil = none set).
    @Published var captureScreenshotHotkey: ShortcutConfig? {
        didSet { saveShortcut(captureScreenshotHotkey, forKey: captureScreenshotHotkeyKey) }
    }

    /// Hotkey sent to the external provider to start a screen recording (nil = none set).
    @Published var captureRecordingHotkey: ShortcutConfig? {
        didSet { saveShortcut(captureRecordingHotkey, forKey: captureRecordingHotkeyKey) }
    }

    /// Path of the app chosen for `CaptureProvider.customApp` ("" = none chosen yet).
    @Published var captureCustomAppPath: String {
        didSet { UserDefaults.standard.set(captureCustomAppPath, forKey: captureCustomAppPathKey) }
    }

    /// For providers that document URL commands (CleanShot X, Shottr): trigger those
    /// instead of sending hotkeys. **On by default** — URL commands keep working when the
    /// app's shortcuts are remapped. Ignored for providers without one.
    /// (Stored under the historical `cleanShotUsesURLScheme` key.)
    @Published var captureUsesURLCommands: Bool {
        didSet { UserDefaults.standard.set(captureUsesURLCommands, forKey: cleanShotUsesURLSchemeKey) }
    }

    /// The external app remembered from the last time one was chosen, or the default.
    private var rememberedExternalCaptureProvider: CaptureProvider {
        Self.rememberedExternalCaptureProvider(defaults: UserDefaults.standard, key: lastExternalCaptureProviderKey)
    }

    private static func rememberedExternalCaptureProvider(defaults: UserDefaults, key: String) -> CaptureProvider {
        let remembered = defaults.string(forKey: key).flatMap(CaptureProvider.init(rawValue:))
        return (remembered?.isExternal == true ? remembered : nil) ?? CaptureProvider.defaultExternal
    }

    /// The provider to actually use for a stored value: while the built-in capture stack
    /// is hidden (`FeatureFlags.captureEnabled` off) a stored `.builtIn` becomes the
    /// remembered external app. Pure so it can be unit-tested.
    static func resolvedCaptureProvider(stored: CaptureProvider, remembered: CaptureProvider, builtInAvailable: Bool = FeatureFlags.captureEnabled) -> CaptureProvider {
        if stored == .builtIn, !builtInAvailable {
            return remembered.isExternal ? remembered : CaptureProvider.defaultExternal
        }
        return stored
    }

    /// The Settings toggle: on = built-in capture, off = the last external provider used
    /// (macOS Screenshot the first time). Turning it on is a no-op while the built-in
    /// stack is hidden.
    var usesBuiltInCapture: Bool {
        get { captureProvider == .builtIn }
        set {
            if newValue {
                guard FeatureFlags.captureEnabled else { return }
                captureProvider = .builtIn
            } else {
                captureProvider = rememberedExternalCaptureProvider
            }
        }
    }

    func captureHotkey(for kind: CaptureKind) -> ShortcutConfig? {
        switch kind {
        case .screenshot: return captureScreenshotHotkey
        case .recording: return captureRecordingHotkey
        }
    }

    func setCaptureHotkey(_ hotkey: ShortcutConfig?, for kind: CaptureKind) {
        // Treat an empty key as "no hotkey".
        let cleaned = hotkey.flatMap { $0.key.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        switch kind {
        case .screenshot: captureScreenshotHotkey = cleaned
        case .recording: captureRecordingHotkey = cleaned
        }
    }

    /// Restore the current provider's default hotkey for one action.
    func resetCaptureHotkey(for kind: CaptureKind) {
        setCaptureHotkey(captureProvider.defaultHotkey(for: kind), for: kind)
    }

    /// Auto-map both hotkeys to the current provider's defaults.
    func resetCaptureHotkeysToDefaults() {
        for kind in CaptureKind.allCases { resetCaptureHotkey(for: kind) }
    }

    /// "⇧⌘4", or "Not set" when the provider has no hotkey for `kind`.
    func captureHotkeyDisplay(for kind: CaptureKind) -> String {
        captureHotkey(for: kind)?.displayString ?? "Not set"
    }

    /// The provider a fresh install gets: built-in when available, else macOS Screenshot.
    static var defaultCaptureProvider: CaptureProvider {
        FeatureFlags.captureEnabled ? .builtIn : CaptureProvider.defaultExternal
    }

    /// Reset every capture-provider setting to its default. Used by tests.
    func resetCaptureProviderSettings() {
        UserDefaults.standard.removeObject(forKey: lastExternalCaptureProviderKey)
        captureProvider = Self.defaultCaptureProvider
        resetCaptureHotkeysToDefaults()
        captureCustomAppPath = ""
        captureUsesURLCommands = true
    }

    private func saveShortcut(_ shortcut: ShortcutConfig?, forKey key: String) {
        if let shortcut, let data = try? JSONEncoder().encode(shortcut) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private static func loadShortcut(forKey key: String) -> ShortcutConfig? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ShortcutConfig.self, from: data)
    }

    // MARK: Ask AI (command palette) settings

    /// Master switch for the Ask AI bar (the Spotlight-style palette).
    @Published var commandPaletteEnabled: Bool {
        didSet {
            UserDefaults.standard.set(commandPaletteEnabled, forKey: commandPaletteEnabledKey)
        }
    }

    /// Typing a printable character while the wheel is open closes the wheel and opens
    /// the Ask AI bar with that character already in the prompt.
    @Published var wheelTypeToAskEnabled: Bool {
        didSet { UserDefaults.standard.set(wheelTypeToAskEnabled, forKey: wheelTypeToAskEnabledKey) }
    }

    /// True when the wheel should become the key window so it can see keystrokes.
    var wheelCapturesTyping: Bool { commandPaletteEnabled && wheelTypeToAskEnabled }

    /// Modifiers for the palette hotkey (default: ⌥).
    @Published var searchHotkeyModifiers: [KeyModifier] {
        didSet { saveSearchHotkey() }
    }

    /// Key for the palette hotkey (default: space).
    @Published var searchHotkeyKeyCode: String {
        didSet { saveSearchHotkey() }
    }

    /// The active LLM provider for "Ask AI" (one at a time).
    @Published var llmProvider: LLMProvider {
        didSet { UserDefaults.standard.set(llmProvider.rawValue, forKey: llmProviderKey) }
    }

    /// The model id sent to the active provider.
    @Published var llmModel: String {
        didSet { UserDefaults.standard.set(llmModel, forKey: llmModelKey) }
    }

    /// Whether the AI may search the web (Anthropic server-side tool).
    @Published var webSearchEnabled: Bool {
        didSet { UserDefaults.standard.set(webSearchEnabled, forKey: webSearchEnabledKey) }
    }

    /// Fast web search (basic tool, no code-execution result filtering). Default on.
    @Published var webSearchFastMode: Bool {
        didSet { UserDefaults.standard.set(webSearchFastMode, forKey: webSearchFastModeKey) }
    }

    /// Folder AI-generated scripts are saved to (supports a leading `~`).
    @Published var aiScriptSaveFolder: String {
        didSet { UserDefaults.standard.set(aiScriptSaveFolder, forKey: aiScriptSaveFolderKey) }
    }

    /// The AI script folder expanded to an absolute path.
    var aiScriptSaveFolderExpanded: String {
        (aiScriptSaveFolder as NSString).expandingTildeInPath
    }

    /// Whether AI chat sessions are saved to disk for later review.
    @Published var saveChatHistory: Bool {
        didSet { UserDefaults.standard.set(saveChatHistory, forKey: saveChatHistoryKey) }
    }

    /// Apple Notes folder "Save to Notes" writes into. Empty = the account's default
    /// folder. A folder that doesn't exist yet is created on first save.
    @Published var notesExportFolder: String {
        didSet { UserDefaults.standard.set(notesExportFolder, forKey: notesExportFolderKey) }
    }

    /// Apple Notes account that folder belongs to (iCloud, On My Mac, …). Empty =
    /// the default account.
    @Published var notesExportAccount: String {
        didSet { UserDefaults.standard.set(notesExportAccount, forKey: notesExportAccountKey) }
    }

    // MARK: Menu bar collapse settings

    /// Master switch for the menu-bar collapse feature (adds the chevron + separator
    /// items to the menu bar).
    @Published var menuBarCollapseEnabled: Bool {
        didSet { UserDefaults.standard.set(menuBarCollapseEnabled, forKey: menuBarCollapseEnabledKey) }
    }

    /// Whether the hidden section is currently collapsed. Persisted so the menu bar
    /// comes back collapsed after a relaunch.
    @Published var menuBarIsCollapsed: Bool {
        didSet { UserDefaults.standard.set(menuBarIsCollapsed, forKey: menuBarIsCollapsedKey) }
    }

    /// Seconds after an expand before the hidden section collapses again. 0 = never.
    @Published var menuBarAutoCollapseSeconds: Int {
        didSet { UserDefaults.standard.set(menuBarAutoCollapseSeconds, forKey: menuBarAutoCollapseSecondsKey) }
    }

    /// When true (default), clicking the chevron while collapsed drops down a list
    /// of the hidden items to pick from instead of expanding the bar — keeps the
    /// bar tidy on notched MacBooks where expanded items get cut off.
    @Published var menuBarChevronShowsList: Bool {
        didSet { UserDefaults.standard.set(menuBarChevronShowsList, forKey: menuBarChevronShowsListKey) }
    }

    /// Bundle identifiers of the menu-bar apps that stay visible when collapsed.
    /// Capped at `menuBarFavouritesLimit`; order = order the user picked them.
    @Published var menuBarFavouriteBundleIDs: [String] {
        didSet {
            UserDefaults.standard.set(menuBarFavouriteBundleIDs, forKey: menuBarFavouriteBundleIDsKey)
            NotificationCenter.default.post(name: .menuBarFavouritesChanged, object: nil)
        }
    }

    /// True when another favourite can still be added.
    var canAddMenuBarFavourite: Bool {
        menuBarFavouriteBundleIDs.count < AppSettings.menuBarFavouritesLimit
    }

    func isMenuBarFavourite(_ bundleID: String) -> Bool {
        menuBarFavouriteBundleIDs.contains(bundleID)
    }

    /// Adds a favourite. Returns false (and changes nothing) when the cap is reached
    /// or the id is empty; adding an existing favourite is a no-op that returns true.
    @discardableResult
    func addMenuBarFavourite(_ bundleID: String) -> Bool {
        let id = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return false }
        if menuBarFavouriteBundleIDs.contains(id) { return true }
        guard canAddMenuBarFavourite else { return false }
        menuBarFavouriteBundleIDs.append(id)
        return true
    }

    func removeMenuBarFavourite(_ bundleID: String) {
        menuBarFavouriteBundleIDs.removeAll { $0 == bundleID }
    }

    /// Toggles membership. Returns the resulting state, or nil when adding was
    /// refused because the cap is reached.
    @discardableResult
    func toggleMenuBarFavourite(_ bundleID: String) -> Bool? {
        if isMenuBarFavourite(bundleID) {
            removeMenuBarFavourite(bundleID)
            return false
        }
        return addMenuBarFavourite(bundleID) ? true : nil
    }

    /// Resets every menu-bar collapse setting to its default (used by tests).
    func resetMenuBarSettings() {
        menuBarCollapseEnabled = false
        menuBarIsCollapsed = false
        menuBarAutoCollapseSeconds = AppSettings.defaultMenuBarAutoCollapseSeconds
        menuBarFavouriteBundleIDs = []
        menuBarChevronShowsList = true
    }

    /// Default auto-collapse delay (seconds) once the feature is enabled.
    static let defaultMenuBarAutoCollapseSeconds = 10

    /// Builds a `ScreenshotConfig` from the saved screen-capture settings, for the
    /// wheel's quick screenshot action.
    var screenshotConfig: ScreenshotConfig {
        ScreenshotConfig(
            captureMode: screenshotCaptureMode,
            saveToFolder: screenshotSaveFolder,
            openAfterCapture: screenshotOpenAfterCapture
        )
    }

    /// The save folder expanded to an absolute path (for display / validation).
    var screenshotSaveFolderExpanded: String {
        (screenshotSaveFolder as NSString).expandingTildeInPath
    }

    /// The folder recordings save to (either the screenshot folder or a custom one).
    var recordingSaveFolderEffective: String {
        recordingUsesScreenshotFolder ? screenshotSaveFolder : recordingSaveFolder
    }

    /// The recording save folder expanded to an absolute path.
    var recordingSaveFolderExpanded: String {
        (recordingSaveFolderEffective as NSString).expandingTildeInPath
    }

    // Display string for the hotkey
    var wheelHotkeyDisplay: String {
        let modifierStrings = wheelHotkeyModifiers.map { $0.symbol }.joined()
        return modifierStrings + wheelHotkeyKeyCode.uppercased()
    }
    
    // Display string for double press
    var doublePressDisplay: String {
        return "Double Press \(doublePressKeyCode.uppercased())"
    }

    // Display string for the command palette hotkey
    var searchHotkeyDisplay: String {
        let modifierStrings = searchHotkeyModifiers.map { $0.symbol }.joined()
        let keyLabel = searchHotkeyKeyCode.lowercased() == "space"
            ? "Space"
            : searchHotkeyKeyCode.uppercased()
        return modifierStrings + keyLabel
    }
    
    private init() {
        // Load saved settings or use defaults
        if let savedModifiers = UserDefaults.standard.array(forKey: wheelHotkeyModifiersKey) as? [String] {
            self.wheelHotkeyModifiers = savedModifiers.compactMap { KeyModifier(rawValue: $0) }
        } else {
            // Default: Shift + Z
            self.wheelHotkeyModifiers = [.shift]
        }
        
        self.wheelHotkeyKeyCode = UserDefaults.standard.string(forKey: wheelHotkeyKeyCodeKey) ?? "z"
        
        // Load double press settings
        self.doublePressEnabled = UserDefaults.standard.bool(forKey: doublePressEnabledKey)
        self.doublePressKeyCode = UserDefaults.standard.string(forKey: doublePressKeyCodeKey) ?? "space"
        let threshold = UserDefaults.standard.double(forKey: doublePressTimeThresholdKey)
        self.doublePressTimeThreshold = threshold == 0 ? 0.3 : threshold
        
        // Load activate if running setting (default: true)
        if UserDefaults.standard.object(forKey: activateIfRunningKey) != nil {
            self.activateIfRunning = UserDefaults.standard.bool(forKey: activateIfRunningKey)
        } else {
            self.activateIfRunning = true
        }

        // Load screen capture settings
        self.screenshotSaveFolder = UserDefaults.standard.string(forKey: screenshotSaveFolderKey)
            ?? AppSettings.defaultScreenshotSaveFolder
        if let modeRaw = UserDefaults.standard.string(forKey: screenshotCaptureModeKey),
           let mode = ScreenshotConfig.CaptureMode(rawValue: modeRaw) {
            self.screenshotCaptureMode = mode
        } else {
            self.screenshotCaptureMode = .selection
        }
        self.screenshotOpenAfterCapture = UserDefaults.standard.bool(forKey: screenshotOpenAfterCaptureKey)

        // Load recording save location (default: same folder as screenshots).
        if UserDefaults.standard.object(forKey: recordingUsesScreenshotFolderKey) != nil {
            self.recordingUsesScreenshotFolder = UserDefaults.standard.bool(forKey: recordingUsesScreenshotFolderKey)
        } else {
            self.recordingUsesScreenshotFolder = true
        }
        self.recordingSaveFolder = UserDefaults.standard.string(forKey: recordingSaveFolderKey)
            ?? AppSettings.defaultRecordingSaveFolder

        // Load capture provider. A stored built-in choice (or none) is resolved to an
        // external app while the built-in stack is hidden; its default hotkeys are
        // filled in when nothing was stored, so a fresh install works out of the box.
        let storedProvider = UserDefaults.standard.string(forKey: captureProviderKey)
            .flatMap(CaptureProvider.init(rawValue:)) ?? .builtIn
        let resolvedProvider = AppSettings.resolvedCaptureProvider(
            stored: storedProvider,
            remembered: AppSettings.rememberedExternalCaptureProvider(defaults: UserDefaults.standard, key: lastExternalCaptureProviderKey)
        )
        let substitutedProvider = resolvedProvider != storedProvider
        self.captureProvider = resolvedProvider
        self.captureScreenshotHotkey = AppSettings.loadShortcut(forKey: captureScreenshotHotkeyKey)
            ?? (substitutedProvider ? resolvedProvider.defaultHotkey(for: .screenshot) : nil)
        self.captureRecordingHotkey = AppSettings.loadShortcut(forKey: captureRecordingHotkeyKey)
            ?? (substitutedProvider ? resolvedProvider.defaultHotkey(for: .recording) : nil)
        self.captureCustomAppPath = UserDefaults.standard.string(forKey: captureCustomAppPathKey) ?? ""
        self.captureUsesURLCommands = UserDefaults.standard.object(forKey: cleanShotUsesURLSchemeKey) == nil
            ? true
            : UserDefaults.standard.bool(forKey: cleanShotUsesURLSchemeKey)

        // Load command palette / AI search settings
        if UserDefaults.standard.object(forKey: commandPaletteEnabledKey) != nil {
            self.commandPaletteEnabled = UserDefaults.standard.bool(forKey: commandPaletteEnabledKey)
        } else {
            self.commandPaletteEnabled = true
        }
        if UserDefaults.standard.object(forKey: wheelTypeToAskEnabledKey) != nil {
            self.wheelTypeToAskEnabled = UserDefaults.standard.bool(forKey: wheelTypeToAskEnabledKey)
        } else {
            self.wheelTypeToAskEnabled = true
        }
        if let savedSearchModifiers = UserDefaults.standard.array(forKey: searchHotkeyModifiersKey) as? [String] {
            self.searchHotkeyModifiers = savedSearchModifiers.compactMap { KeyModifier(rawValue: $0) }
        } else {
            // Default: ⌥ + Space (Spotlight is ⌘Space; can't be disabled programmatically).
            self.searchHotkeyModifiers = [.option]
        }
        self.searchHotkeyKeyCode = UserDefaults.standard.string(forKey: searchHotkeyKeyCodeKey) ?? "space"
        if let providerRaw = UserDefaults.standard.string(forKey: llmProviderKey),
           let provider = LLMProvider(rawValue: providerRaw) {
            self.llmProvider = provider
        } else {
            self.llmProvider = .anthropic
        }
        self.llmModel = UserDefaults.standard.string(forKey: llmModelKey)
            ?? LLMProvider.anthropic.defaultModel
        if UserDefaults.standard.object(forKey: webSearchEnabledKey) != nil {
            self.webSearchEnabled = UserDefaults.standard.bool(forKey: webSearchEnabledKey)
        } else {
            self.webSearchEnabled = true
        }
        if UserDefaults.standard.object(forKey: webSearchFastModeKey) != nil {
            self.webSearchFastMode = UserDefaults.standard.bool(forKey: webSearchFastModeKey)
        } else {
            self.webSearchFastMode = true
        }
        self.aiScriptSaveFolder = UserDefaults.standard.string(forKey: aiScriptSaveFolderKey)
            ?? AppSettings.defaultAIScriptSaveFolder
        if UserDefaults.standard.object(forKey: saveChatHistoryKey) != nil {
            self.saveChatHistory = UserDefaults.standard.bool(forKey: saveChatHistoryKey)
        } else {
            self.saveChatHistory = true
        }
        self.notesExportFolder = UserDefaults.standard.string(forKey: notesExportFolderKey) ?? ""
        self.notesExportAccount = UserDefaults.standard.string(forKey: notesExportAccountKey) ?? ""

        // Load menu-bar collapse settings (feature off by default).
        self.menuBarCollapseEnabled = UserDefaults.standard.bool(forKey: menuBarCollapseEnabledKey)
        self.menuBarIsCollapsed = UserDefaults.standard.bool(forKey: menuBarIsCollapsedKey)
        if UserDefaults.standard.object(forKey: menuBarAutoCollapseSecondsKey) != nil {
            self.menuBarAutoCollapseSeconds = UserDefaults.standard.integer(forKey: menuBarAutoCollapseSecondsKey)
        } else {
            self.menuBarAutoCollapseSeconds = AppSettings.defaultMenuBarAutoCollapseSeconds
        }
        let savedFavourites = UserDefaults.standard.stringArray(forKey: menuBarFavouriteBundleIDsKey) ?? []
        self.menuBarFavouriteBundleIDs = Array(savedFavourites.prefix(AppSettings.menuBarFavouritesLimit))
        if UserDefaults.standard.object(forKey: menuBarChevronShowsListKey) != nil {
            self.menuBarChevronShowsList = UserDefaults.standard.bool(forKey: menuBarChevronShowsListKey)
        } else {
            self.menuBarChevronShowsList = true
        }
    }

    private func saveSearchHotkey() {
        let modifierStrings = searchHotkeyModifiers.map { $0.rawValue }
        UserDefaults.standard.set(modifierStrings, forKey: searchHotkeyModifiersKey)
        UserDefaults.standard.set(searchHotkeyKeyCode, forKey: searchHotkeyKeyCodeKey)
        NotificationCenter.default.post(name: .searchHotkeyChanged, object: nil)
    }

    /// Matches the command palette hotkey. Uses `extractKeyCode` so the space key
    /// ("space") works the same way the double-press path handles it.
    func matchesSearchHotkey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }

        let key = extractKeyCode(from: event)
        if key.isEmpty || key != searchHotkeyKeyCode.lowercased() { return false }

        let eventFlags = event.modifierFlags
        let requiredModifiers = Set(searchHotkeyModifiers)

        for modifier in requiredModifiers {
            switch modifier {
            case .command: if !eventFlags.contains(.command) { return false }
            case .control: if !eventFlags.contains(.control) { return false }
            case .option:  if !eventFlags.contains(.option) { return false }
            case .shift:   if !eventFlags.contains(.shift) { return false }
            }
        }

        if eventFlags.contains(.command) && !requiredModifiers.contains(.command) { return false }
        if eventFlags.contains(.control) && !requiredModifiers.contains(.control) { return false }
        if eventFlags.contains(.option) && !requiredModifiers.contains(.option) { return false }
        if eventFlags.contains(.shift) && !requiredModifiers.contains(.shift) { return false }

        return true
    }
    
    private func saveWheelHotkey() {
        let modifierStrings = wheelHotkeyModifiers.map { $0.rawValue }
        UserDefaults.standard.set(modifierStrings, forKey: wheelHotkeyModifiersKey)
        UserDefaults.standard.set(wheelHotkeyKeyCode, forKey: wheelHotkeyKeyCodeKey)
        
        // Notify that hotkey has changed
        NotificationCenter.default.post(name: .wheelHotkeyChanged, object: nil)
    }
    
    private func saveDoublePressSettings() {
        UserDefaults.standard.set(doublePressEnabled, forKey: doublePressEnabledKey)
        UserDefaults.standard.set(doublePressKeyCode, forKey: doublePressKeyCodeKey)
        UserDefaults.standard.set(doublePressTimeThreshold, forKey: doublePressTimeThresholdKey)
    }
    
    // Check if an event matches the current wheel hotkey
    func matchesWheelHotkey(_ event: NSEvent) -> Bool {
        // Modifier-only (.flagsChanged) events carry no characters, and accessing
        // charactersIgnoringModifiers on them raises an exception. The wheel hotkey
        // always requires a character key, so only key-down events can ever match.
        guard event.type == .keyDown else {
            return false
        }

        guard let key = event.charactersIgnoringModifiers?.lowercased() else {
            return false
        }
        
        // Check if key matches
        if key != wheelHotkeyKeyCode.lowercased() {
            return false
        }
        
        // Check modifiers - convert to Set for efficient lookup
        let eventFlags = event.modifierFlags
        let requiredModifiers = Set(wheelHotkeyModifiers)
        
        // Check all required modifiers are pressed
        for modifier in requiredModifiers {
            switch modifier {
            case .command:
                if !eventFlags.contains(.command) { return false }
            case .control:
                if !eventFlags.contains(.control) { return false }
            case .option:
                if !eventFlags.contains(.option) { return false }
            case .shift:
                if !eventFlags.contains(.shift) { return false }
            }
        }
        
        // Check that no extra modifiers are pressed
        if eventFlags.contains(.command) && !requiredModifiers.contains(.command) { return false }
        if eventFlags.contains(.control) && !requiredModifiers.contains(.control) { return false }
        if eventFlags.contains(.option) && !requiredModifiers.contains(.option) { return false }
        if eventFlags.contains(.shift) && !requiredModifiers.contains(.shift) { return false }
        
        return true
    }
    
    // Check if an event matches the double press key (without modifiers)
    func matchesDoublePressKey(_ event: NSEvent) -> Bool {
        guard doublePressEnabled else { return false }
        
        let pressedKey = doublePressKeyCode.lowercased()
        let eventFlags = event.modifierFlags
        
        // For modifier keys, we need to check flagsChanged events
        // and ensure only that specific modifier is pressed
        if event.type == .flagsChanged {
            if pressedKey == "shift" {
                return eventFlags.contains(.shift) && 
                       !eventFlags.contains(.command) && 
                       !eventFlags.contains(.control) && 
                       !eventFlags.contains(.option)
            } else if pressedKey == "command" {
                return eventFlags.contains(.command) && 
                       !eventFlags.contains(.shift) && 
                       !eventFlags.contains(.control) && 
                       !eventFlags.contains(.option)
            } else if pressedKey == "control" {
                return eventFlags.contains(.control) && 
                       !eventFlags.contains(.command) && 
                       !eventFlags.contains(.shift) && 
                       !eventFlags.contains(.option)
            } else if pressedKey == "option" {
                return eventFlags.contains(.option) && 
                       !eventFlags.contains(.command) && 
                       !eventFlags.contains(.control) && 
                       !eventFlags.contains(.shift)
            } else if pressedKey == "capslock" {
                return eventFlags.contains(.capsLock)
            } else if pressedKey == "fn" {
                return eventFlags.contains(.function)
            }
            return false
        }
        
        // For regular keys (keyDown events), ensure no modifier keys are pressed
        if eventFlags.contains(.command) || eventFlags.contains(.control) ||
           eventFlags.contains(.option) || eventFlags.contains(.shift) {
            return false
        }
        
        // Get the key code
        let key = extractKeyCode(from: event)
        
        // Check if key matches (no modifiers required)
        return key == pressedKey
    }
    
    // Extract key code from event
    func extractKeyCode(from event: NSEvent) -> String {
        // Handle flagsChanged events for modifier keys
        if event.type == .flagsChanged {
            let flags = event.modifierFlags
            if flags.contains(.shift) { return "shift" }
            if flags.contains(.command) { return "command" }
            if flags.contains(.control) { return "control" }
            if flags.contains(.option) { return "option" }
            if flags.contains(.capsLock) { return "capslock" }
            if flags.contains(.function) { return "fn" }
            return ""
        }
        
        // Handle keyDown events
        if event.keyCode == 49 { // Space bar
            return "space"
        } else if let chars = event.charactersIgnoringModifiers?.lowercased() {
            return chars
        } else {
            return ""
        }
    }
    
    // Reset to default hotkey
    func resetWheelHotkey() {
        wheelHotkeyModifiers = [.shift]
        wheelHotkeyKeyCode = "z"
    }
    
    // Reset double press to defaults
    func resetDoublePressSettings() {
        doublePressEnabled = false
        doublePressKeyCode = "space"
        doublePressTimeThreshold = 0.3
    }
}

// MARK: - Notification Names
extension Notification.Name {
    static let wheelHotkeyChanged = Notification.Name("wheelHotkeyChanged")
    static let searchHotkeyChanged = Notification.Name("searchHotkeyChanged")
    static let menuBarFavouritesChanged = Notification.Name("menuBarFavouritesChanged")
}
