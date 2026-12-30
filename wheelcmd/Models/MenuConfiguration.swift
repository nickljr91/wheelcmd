//
//  MenuConfiguration.swift
//  wheelcmd
//
//  Configuration models for menu items and shortcuts
//

import Foundation
import SwiftUI
import Combine
import Carbon

// MARK: - Menu Item Configuration
struct MenuItemConfig: Identifiable, Codable, Equatable {
    var id: UUID
    var label: String
    var icon: String
    var actionType: MenuActionType
    var shortcut: ShortcutConfig?
    var subItems: [MenuItemConfig]
    var order: Int
    /// Free-form reminder of what this item is for (e.g. "Staging dashboard for
    /// client X"). Shown under the item in the configuration table. Optional in
    /// the JSON on disk — omitted when empty so older configs keep decoding.
    var notes: String
    
    init(
        id: UUID = UUID(),
        label: String,
        icon: String,
        actionType: MenuActionType = .custom(""),
        shortcut: ShortcutConfig? = nil,
        subItems: [MenuItemConfig] = [],
        order: Int = 0,
        notes: String = ""
    ) {
        self.id = id
        self.label = label
        self.icon = icon
        self.actionType = actionType
        self.shortcut = shortcut
        self.subItems = subItems
        self.order = order
        self.notes = notes
    }

    /// Whitespace-trimmed notes; empty when nothing useful was entered.
    var trimmedNotes: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasNotes: Bool { !trimmedNotes.isEmpty }

    // MARK: Codable (backward compatible — `notes` is optional on disk)

    enum CodingKeys: String, CodingKey {
        case id, label, icon, actionType, shortcut, subItems, order, notes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        label = try container.decode(String.self, forKey: .label)
        icon = try container.decode(String.self, forKey: .icon)
        actionType = try container.decode(MenuActionType.self, forKey: .actionType)
        shortcut = try container.decodeIfPresent(ShortcutConfig.self, forKey: .shortcut)
        subItems = try container.decodeIfPresent([MenuItemConfig].self, forKey: .subItems) ?? []
        order = try container.decodeIfPresent(Int.self, forKey: .order) ?? 0
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(label, forKey: .label)
        try container.encode(icon, forKey: .icon)
        try container.encode(actionType, forKey: .actionType)
        try container.encodeIfPresent(shortcut, forKey: .shortcut)
        try container.encode(subItems, forKey: .subItems)
        try container.encode(order, forKey: .order)
        if hasNotes {
            try container.encode(notes, forKey: .notes)
        }
    }
    
    // Convert to RadialMenuItem for use in the radial menu
    func toRadialMenuItem() -> RadialMenuItem {
        let subMenuItems = subItems.map { $0.toSubMenuItem() }
        let shortcutToExecute = self.shortcut
        let actionTypeToExecute = self.actionType
        return RadialMenuItem(
            icon: icon,
            label: label,
            subItems: subMenuItems
        ) {
            print("Action: \(self.label)")
            // Only execute shortcut if action type is shortcutCommand
            if actionTypeToExecute.typeIdentifier == .shortcutCommand, let shortcut = shortcutToExecute {
                shortcut.execute()
            } else {
                // Execute action based on actionType
                Task {
                    await ActionExecutorFactory.executeAction(actionTypeToExecute)
                }
            }
        }
    }
    
    // Convert to SubMenuItem for submenu items
    func toSubMenuItem() -> SubMenuItem {
        let shortcutToExecute = self.shortcut
        let actionTypeToExecute = self.actionType
        return SubMenuItem(
            icon: icon,
            label: label
        ) {
            print("Sub Action: \(self.label)")
            // Only execute shortcut if action type is shortcutCommand
            if actionTypeToExecute.typeIdentifier == .shortcutCommand, let shortcut = shortcutToExecute {
                shortcut.execute()
            } else {
                // Execute action based on actionType
                Task {
                    await ActionExecutorFactory.executeAction(actionTypeToExecute)
                }
            }
        }
    }
}

// MARK: - Action Type Identifier
/// Simple identifier for action type selection in UI
enum ActionTypeIdentifier: String, CaseIterable, Codable {
    case shortcutCommand = "shortcut_command"
    case runScript = "run_script"
    case openFolder = "open_folder"
    case openFile = "open_file"
    case openApp = "open_app"
    case openURL = "open_url"
    case captureScreenshot = "capture_screenshot"
    case runAutomation = "run_automation"

    /// Action types the menu editors offer. `captureScreenshot` is dropped while
    /// `FeatureFlags.captureEnabled` is off, except when it is the item's *current*
    /// type (so an existing item's picker still shows a valid selection).
    static func pickerCases(current: ActionTypeIdentifier? = nil) -> [ActionTypeIdentifier] {
        allCases.filter { type in
            type.isAvailable || type == current
        }
    }

    /// False for action types hidden by a feature flag.
    var isAvailable: Bool {
        switch self {
        case .captureScreenshot: return FeatureFlags.captureEnabled
        default: return true
        }
    }
    
    var displayName: String {
        switch self {
        case .shortcutCommand: return "Shortcut Command"
        case .runScript: return "Run Script"
        case .openFolder: return "Open Folder"
        case .openFile: return "Open File"
        case .openApp: return "Open Application"
        case .openURL: return "Open URL"
        case .captureScreenshot: return "Capture Screenshot"
        case .runAutomation: return "Run Automation"
        }
    }
    
    /// Returns true if this action type can logically contain sub-items
    var canHaveSubItems: Bool {
        switch self {
        case .openFolder, .openApp:
            return true // Folders and apps can contain related items
        case .shortcutCommand, .runScript, .openFile, .openURL, .captureScreenshot, .runAutomation:
            return false // These are atomic actions
        }
    }
    
    var icon: String {
        switch self {
        case .shortcutCommand: return "keyboard"
        case .runScript: return "terminal"
        case .openFolder: return "folder"
        case .openFile: return "doc"
        case .openApp: return "app"
        case .openURL: return "link"
        case .captureScreenshot: return "camera.viewfinder"
        case .runAutomation: return "clock.arrow.2.circlepath"
        }
    }
    
    var helpText: String {
        switch self {
        case .shortcutCommand: return "Execute a keyboard shortcut command"
        case .runScript: return "Run a shell script or executable file"
        case .openFolder: return "Open a folder in Finder"
        case .openFile: return "Open a file with default or specified application"
        case .openApp: return "Launch an application"
        case .openURL: return "Open a URL in the default browser"
        case .captureScreenshot: return "Capture screenshot and save to a folder"
        case .runAutomation: return "Run one of your saved automations (Settings → Automations)"
        }
    }
}

// MARK: - Script Configuration
struct ScriptConfig: Codable, Equatable {
    var scriptPath: String
    var arguments: [String]
    var runInTerminal: Bool
    var workingDirectory: String?
    var enableDynamicArguments: Bool
    
    enum CodingKeys: String, CodingKey {
        case scriptPath
        case arguments
        case runInTerminal
        case workingDirectory
        case enableDynamicArguments
    }
    
    init(scriptPath: String = "", arguments: [String] = [], runInTerminal: Bool = false, workingDirectory: String? = nil, enableDynamicArguments: Bool = false) {
        self.scriptPath = scriptPath
        self.arguments = arguments
        self.runInTerminal = runInTerminal
        self.workingDirectory = workingDirectory
        self.enableDynamicArguments = enableDynamicArguments
    }
    
    // Custom decoder to handle backward compatibility
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scriptPath = try container.decode(String.self, forKey: .scriptPath)
        arguments = try container.decode([String].self, forKey: .arguments)
        runInTerminal = try container.decode(Bool.self, forKey: .runInTerminal)
        workingDirectory = try container.decodeIfPresent(String.self, forKey: .workingDirectory)
        // Default to false for old configs that don't have this field
        enableDynamicArguments = try container.decodeIfPresent(Bool.self, forKey: .enableDynamicArguments) ?? false
    }
}

// MARK: - Open File Configuration
struct OpenFileConfig: Codable, Equatable {
    var filePath: String
    var applicationBundleId: String?
    var applicationPath: String?
    
    init(filePath: String = "", applicationBundleId: String? = nil, applicationPath: String? = nil) {
        self.filePath = filePath
        self.applicationBundleId = applicationBundleId
        self.applicationPath = applicationPath
    }
}

// MARK: - Open App Configuration
struct OpenAppConfig: Codable, Equatable {
    var applicationPath: String
    var applicationBundleId: String?
    
    init(applicationPath: String = "", applicationBundleId: String? = nil) {
        self.applicationPath = applicationPath
        self.applicationBundleId = applicationBundleId
    }
}

// MARK: - Run Automation Configuration
/// Points a wheel item at a saved automation (see AutomationStore). `nil` until the
/// user picks one in the editor.
struct AutomationActionConfig: Codable, Equatable {
    var automationID: UUID?

    init(automationID: UUID? = nil) {
        self.automationID = automationID
    }
}

// MARK: - Screenshot Configuration
struct ScreenshotConfig: Codable, Equatable {
    enum CaptureMode: String, Codable, CaseIterable {
        case fullScreen = "full_screen"
        case frontWindow = "front_window"
        case selection = "selection"
        
        var displayName: String {
            switch self {
            case .fullScreen: return "Full Screen"
            case .frontWindow: return "Front Window"
            case .selection: return "Selection"
            }
        }
    }
    
    var captureMode: CaptureMode
    var saveToFolder: String
    var fileNameTemplate: String
    var openAfterCapture: Bool
    
    init(captureMode: CaptureMode = .fullScreen, saveToFolder: String = "~/Desktop", fileNameTemplate: String = "Screenshot_{timestamp}", openAfterCapture: Bool = false) {
        self.captureMode = captureMode
        self.saveToFolder = saveToFolder
        self.fileNameTemplate = fileNameTemplate
        self.openAfterCapture = openAfterCapture
    }
}

// MARK: - Menu Action Type
enum MenuActionType: Codable, Equatable {
    case custom(String)
    case openURL(String)
    case runScript(String)
    case sendKeys(String)
    // Extended action types
    case scriptAction(ScriptConfig)
    case openFolder(String)
    case openFile(OpenFileConfig)
    case openApp(OpenAppConfig)
    case captureScreenshot(ScreenshotConfig)
    case runAutomation(AutomationActionConfig)
    
    var description: String {
        switch self {
        case .custom(let value): return "Custom: \(value)"
        case .openURL(let url): return "Open URL: \(url)"
        case .runScript(let script): return "Run Script: \(script)"
        case .sendKeys(let keys): return "Send Keys: \(keys)"
        case .scriptAction(let config): return "Script: \(config.scriptPath)"
        case .openFolder(let path): return "Open Folder: \(path)"
        case .openFile(let config): return "Open File: \(config.filePath)"
        case .openApp(let config): return "Open App: \(config.applicationPath)"
        case .captureScreenshot(let config): return "Screenshot: \(config.captureMode.displayName)"
        case .runAutomation(let config): return "Automation: \(config.automationID?.uuidString ?? "none")"
        }
    }
    
    /// Returns the action type identifier for this action
    var typeIdentifier: ActionTypeIdentifier {
        switch self {
        case .custom, .sendKeys:
            return .shortcutCommand
        case .runScript, .scriptAction:
            return .runScript
        case .openFolder:
            return .openFolder
        case .openURL:
            return .openURL
        case .openFile:
            return .openFile
        case .openApp:
            return .openApp
        case .captureScreenshot:
            return .captureScreenshot
        case .runAutomation:
            return .runAutomation
        }
    }
    
    /// Creates a default action for the given type identifier
    static func defaultAction(for type: ActionTypeIdentifier) -> MenuActionType {
        switch type {
        case .shortcutCommand:
            return .custom("")
        case .runScript:
            return .scriptAction(ScriptConfig())
        case .openFolder:
            return .openFolder("")
        case .openFile:
            return .openFile(OpenFileConfig())
        case .openApp:
            return .openApp(OpenAppConfig())
        case .openURL:
            return .openURL("")
        case .captureScreenshot:
            return .captureScreenshot(ScreenshotConfig())
        case .runAutomation:
            return .runAutomation(AutomationActionConfig())
        }
    }
    
    /// Returns true if this menu action can logically contain sub-items
    /// Only menu containers (items with no specific action) can have sub-items
    var canHaveSubItems: Bool {
        switch self {
        case .custom(let payload):
            // Only allow menu containers (empty payload) to have sub-items
            return payload.isEmpty
        case .openFolder, .openApp, .runScript, .sendKeys, .scriptAction, .openFile, .openURL, .captureScreenshot, .runAutomation:
            // All specific action types cannot have sub-items
            return false
        }
    }
}

// MARK: - Shortcut Configuration
struct ShortcutConfig: Codable, Equatable, Hashable {
    var key: String
    var modifiers: [KeyModifier]
    
    init(key: String, modifiers: [KeyModifier] = []) {
        self.key = key
        self.modifiers = modifiers
    }
    
    var displayString: String {
        let modifierStrings = modifiers.map { $0.symbol }.joined()
        // Special handling for arrow keys and other special keys
        let keyDisplay: String
        switch key.uppercased() {
        case "ARROWLEFT": keyDisplay = "←"
        case "ARROWRIGHT": keyDisplay = "→"
        case "ARROWUP": keyDisplay = "↑"
        case "ARROWDOWN": keyDisplay = "↓"
        case "ENTER", "RETURN": keyDisplay = "↩"
        case "TAB": keyDisplay = "⇥"
        case "DELETE": keyDisplay = "⌫"
        case "ESCAPE", "ESC": keyDisplay = "⎋"
        case "FORWARDDELETE": keyDisplay = "⌦"
        case "HOME": keyDisplay = "↖"
        case "END": keyDisplay = "↘"
        case "PAGEUP": keyDisplay = "⇞"
        case "PAGEDOWN": keyDisplay = "⇟"
        default: keyDisplay = key.uppercased()
        }
        return modifierStrings + keyDisplay
    }
    
    static func parse(from string: String) -> ShortcutConfig? {
        // Simple parser for shortcuts like "Ctrl+O", "Cmd+Shift+S"
        let components = string.components(separatedBy: "+")
        guard !components.isEmpty else { return nil }
        
        let key = components.last ?? ""
        guard !key.isEmpty else { return nil }
        
        let modifierStrings = components.dropLast()
        
        var modifiers: [KeyModifier] = []
        for modString in modifierStrings {
            if let modifier = KeyModifier.from(string: modString.trimmingCharacters(in: .whitespaces)) {
                modifiers.append(modifier)
            }
        }
        
        return ShortcutConfig(key: key, modifiers: modifiers)
    }
    
    // Execute the shortcut by simulating key events
    func execute() {
        guard let keyCode = self.keycodeForKey(key) else {
            print("Unable to execute shortcut: Unknown key '\(key)'")
            return
        }
        
        var flags: CGEventFlags = []
        
        // Convert modifiers to CGEventFlags
        for modifier in modifiers {
            switch modifier {
            case .command:
                flags.insert(.maskCommand)
            case .control:
                flags.insert(.maskControl)
            case .option:
                flags.insert(.maskAlternate)
            case .shift:
                flags.insert(.maskShift)
            }
        }
        
        // Create key down event
        guard let keyDownEvent = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true) else {
            print("Failed to create key down event")
            return
        }
        keyDownEvent.flags = flags
        
        // Create key up event
        guard let keyUpEvent = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else {
            print("Failed to create key up event")
            return
        }
        keyUpEvent.flags = flags
        
        // Post events
        keyDownEvent.post(tap: .cghidEventTap)
        keyUpEvent.post(tap: .cghidEventTap)
        
        print("Executed shortcut: \(displayString)")
    }
    
    // Map key string to virtual key code
    private func keycodeForKey(_ key: String) -> CGKeyCode? {
        let keyUpper = key.uppercased()
        
        // Letter keys
        if keyUpper.count == 1 {
            let char = keyUpper.first!
            switch char {
            case "A": return CGKeyCode(kVK_ANSI_A)
            case "B": return CGKeyCode(kVK_ANSI_B)
            case "C": return CGKeyCode(kVK_ANSI_C)
            case "D": return CGKeyCode(kVK_ANSI_D)
            case "E": return CGKeyCode(kVK_ANSI_E)
            case "F": return CGKeyCode(kVK_ANSI_F)
            case "G": return CGKeyCode(kVK_ANSI_G)
            case "H": return CGKeyCode(kVK_ANSI_H)
            case "I": return CGKeyCode(kVK_ANSI_I)
            case "J": return CGKeyCode(kVK_ANSI_J)
            case "K": return CGKeyCode(kVK_ANSI_K)
            case "L": return CGKeyCode(kVK_ANSI_L)
            case "M": return CGKeyCode(kVK_ANSI_M)
            case "N": return CGKeyCode(kVK_ANSI_N)
            case "O": return CGKeyCode(kVK_ANSI_O)
            case "P": return CGKeyCode(kVK_ANSI_P)
            case "Q": return CGKeyCode(kVK_ANSI_Q)
            case "R": return CGKeyCode(kVK_ANSI_R)
            case "S": return CGKeyCode(kVK_ANSI_S)
            case "T": return CGKeyCode(kVK_ANSI_T)
            case "U": return CGKeyCode(kVK_ANSI_U)
            case "V": return CGKeyCode(kVK_ANSI_V)
            case "W": return CGKeyCode(kVK_ANSI_W)
            case "X": return CGKeyCode(kVK_ANSI_X)
            case "Y": return CGKeyCode(kVK_ANSI_Y)
            case "Z": return CGKeyCode(kVK_ANSI_Z)
            case "0": return CGKeyCode(kVK_ANSI_0)
            case "1": return CGKeyCode(kVK_ANSI_1)
            case "2": return CGKeyCode(kVK_ANSI_2)
            case "3": return CGKeyCode(kVK_ANSI_3)
            case "4": return CGKeyCode(kVK_ANSI_4)
            case "5": return CGKeyCode(kVK_ANSI_5)
            case "6": return CGKeyCode(kVK_ANSI_6)
            case "7": return CGKeyCode(kVK_ANSI_7)
            case "8": return CGKeyCode(kVK_ANSI_8)
            case "9": return CGKeyCode(kVK_ANSI_9)
            default: return nil
            }
        }
        
        // Special keys
        switch keyUpper {
        case "SPACE": return CGKeyCode(kVK_Space)
        case "RETURN", "ENTER": return CGKeyCode(kVK_Return)
        case "TAB": return CGKeyCode(kVK_Tab)
        case "DELETE", "BACKSPACE": return CGKeyCode(kVK_Delete)
        case "ESCAPE", "ESC": return CGKeyCode(kVK_Escape)
        case "FORWARDDELETE": return CGKeyCode(kVK_ForwardDelete)
        case "HOME": return CGKeyCode(kVK_Home)
        case "END": return CGKeyCode(kVK_End)
        case "PAGEUP": return CGKeyCode(kVK_PageUp)
        case "PAGEDOWN": return CGKeyCode(kVK_PageDown)
        case "ARROWLEFT", "LEFT": return CGKeyCode(kVK_LeftArrow)
        case "ARROWRIGHT", "RIGHT": return CGKeyCode(kVK_RightArrow)
        case "ARROWUP", "UP": return CGKeyCode(kVK_UpArrow)
        case "ARROWDOWN", "DOWN": return CGKeyCode(kVK_DownArrow)
        // Function keys
        case "F1": return CGKeyCode(kVK_F1)
        case "F2": return CGKeyCode(kVK_F2)
        case "F3": return CGKeyCode(kVK_F3)
        case "F4": return CGKeyCode(kVK_F4)
        case "F5": return CGKeyCode(kVK_F5)
        case "F6": return CGKeyCode(kVK_F6)
        case "F7": return CGKeyCode(kVK_F7)
        case "F8": return CGKeyCode(kVK_F8)
        case "F9": return CGKeyCode(kVK_F9)
        case "F10": return CGKeyCode(kVK_F10)
        case "F11": return CGKeyCode(kVK_F11)
        case "F12": return CGKeyCode(kVK_F12)
        default: return nil
        }
    }
}

// MARK: - Key Modifier
enum KeyModifier: String, Codable, CaseIterable {
    case command
    case control
    case option
    case shift
    
    var symbol: String {
        switch self {
        case .command: return "⌘"
        case .control: return "⌃"
        case .option: return "⌥"
        case .shift: return "⇧"
        }
    }
    
    var displayName: String {
        switch self {
        case .command: return "Cmd"
        case .control: return "Ctrl"
        case .option: return "Opt"
        case .shift: return "Shift"
        }
    }
    
    static func from(string: String) -> KeyModifier? {
        let lowercased = string.lowercased()
        switch lowercased {
        case "cmd", "command", "⌘": return .command
        case "ctrl", "control", "⌃": return .control
        case "opt", "option", "alt", "⌥": return .option
        case "shift", "⇧": return .shift
        default: return nil
        }
    }
}

// MARK: - Configuration Manager
class ConfigurationManager: ObservableObject {
    static let shared = ConfigurationManager()

    /// Global menu items (for backward compatibility and quick access)
    @Published var menuItems: [MenuItemConfig] = []

    /// Complete configuration with global and per-app menus
    @Published var completeConfiguration: CompleteMenuConfiguration = CompleteMenuConfiguration()

    /// Currently resolved menu items based on app context
    @Published var resolvedMenuItems: [MenuItemConfig] = []

    /// Current resolution source description
    @Published var resolutionSource: String = "Global"

    let configFileURL: URL
    private let appContextDetector = AppContextDetector.shared
    
    init() {
        // Store configuration in Application Support directory with fallback to temp
        // (a throwaway folder in a test run, so tests never touch the user's own menu).
        let baseDir: URL
        if TestEnvironment.isRunningTests {
            baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("wheelcmd-tests-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        } else if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            baseDir = appSupport
        } else {
            // Fallback to temporary directory if Application Support is not available
            baseDir = FileManager.default.temporaryDirectory
        }
        
        // Legacy "SmartWheel" folder name is kept so existing installs' saved config survives the wheelcmd rename. Do not change.
        let appFolder = baseDir.appendingPathComponent("SmartWheel", isDirectory: true)
        
        // Create directory if needed
        try? FileManager.default.createDirectory(at: appFolder, withIntermediateDirectories: true)
        
        configFileURL = appFolder.appendingPathComponent("menu-config.json")
        
        NSLog("📂 Config file location: \(configFileURL.path)")
        
        // Load existing configuration or create default
        // In UI testing mode, load from environment variable if provided
        let isUITesting = CommandLine.arguments.contains("--uitesting")
        if isUITesting {
            NSLog("🧪 UI testing mode detected")
            
            // Try to load test config from environment variable
            if let testConfigJSON = ProcessInfo.processInfo.environment["TEST_CONFIG_JSON"] {
                NSLog("🧪 Found TEST_CONFIG_JSON in environment (\(testConfigJSON.count) chars)")
                do {
                    let jsonData = Data(testConfigJSON.utf8)
                    let decoder = JSONDecoder()
                    decoder.dateDecodingStrategy = .iso8601
                    let config = try decoder.decode(CompleteMenuConfiguration.self, from: jsonData)
                    
                    self.completeConfiguration = config
                    self.menuItems = config.globalMenuItems
                    self.resolvedMenuItems = config.globalMenuItems
                    
                    NSLog("✅ Loaded test configuration from environment in init()")
                    NSLog("   Menu items loaded: \(self.menuItems.count)")
                    for (index, item) in self.menuItems.enumerated() {
                        NSLog("   [\(index)] \(item.label)")
                    }
                } catch {
                    NSLog("❌ Failed to parse test configuration JSON: \(error)")
                    // Initialize with empty configuration
                    completeConfiguration = CompleteMenuConfiguration(
                        version: 2,
                        globalMenuItems: [],
                        appConfigurations: [],
                        lastModified: Date()
                    )
                    menuItems = []
                    resolvedMenuItems = []
                }
            } else {
                NSLog("🧪 No TEST_CONFIG_JSON in environment, using empty config")
                // Initialize with empty configuration
                completeConfiguration = CompleteMenuConfiguration(
                    version: 2,
                    globalMenuItems: [],
                    appConfigurations: [],
                    lastModified: Date()
                )
                menuItems = []
                resolvedMenuItems = []
            }
        } else {
            // Normal mode: load from file
            loadConfiguration()
        }
    }
    
    // MARK: - Load Configuration
    func loadConfiguration() {
        if FileManager.default.fileExists(atPath: configFileURL.path) {
            do {
                let data = try Data(contentsOf: configFileURL)
                
                // Try to load with migration support
                completeConfiguration = try ConfigurationMigrator.loadConfiguration(from: data)
                menuItems = completeConfiguration.globalMenuItems

                // Resolve menus for current context
                resolveMenusForCurrentContext()
                
            } catch {
                print("Failed to load configuration: \(error)")
                DispatchQueue.main.async {
                    ToastManager.shared.show(
                        "Could not load saved configuration. Starting with defaults.",
                        type: .error,
                        duration: 5.0
                    )
                }
                createDefaultConfiguration()
            }
        } else {
            createDefaultConfiguration()
        }
    }
    
    // MARK: - Save Configuration
    func saveConfiguration() throws {
        // Skip disk writes in test mode
        guard !isTestMode else { return }

        // Update global items in complete configuration
        completeConfiguration.globalMenuItems = menuItems
        completeConfiguration.lastModified = Date()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(completeConfiguration)
        try data.write(to: configFileURL)

        // Re-resolve menus after save (issue #4: keep resolved items in sync)
        resolveMenusForCurrentContext()

        // Show toast notification
        ToastManager.shared.show("Changes saved successfully")
    }

    // MARK: - Save Complete Configuration
    func saveCompleteConfiguration() throws {
        // Skip disk writes in test mode
        guard !isTestMode else { return }

        // Sync menuItems with global items
        menuItems = completeConfiguration.globalMenuItems

        completeConfiguration.lastModified = Date()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(completeConfiguration)
        try data.write(to: configFileURL)

        // Re-resolve menus after save
        resolveMenusForCurrentContext()

        // Show toast notification
        ToastManager.shared.show("Changes saved successfully")
    }
    
    // MARK: - Menu Resolution
    
    /// Resolves menus for the current app context
    func resolveMenusForCurrentContext() {
        let context = appContextDetector.getCurrentContext()
        resolveMenus(for: context)
    }
    
    /// Resolves menus for a specific app context
    func resolveMenus(for context: AppContext) {
        let resolver = MenuResolver(configuration: completeConfiguration)
        let resolved = resolver.resolve(for: context)

        resolvedMenuItems = resolved.menuItems
        resolutionSource = resolved.sourceDescription
    }
    
    /// Gets the resolved menu items for the current frontmost app
    func getResolvedMenuItems() -> [MenuItemConfig] {
        resolveMenusForCurrentContext()
        return resolvedMenuItems
    }
    
    // MARK: - Per-App Configuration Management
    
    /// Gets the configuration for a specific app
    func getAppConfiguration(bundleIdentifier: String) -> AppMenuConfig? {
        return completeConfiguration.getAppConfig(for: bundleIdentifier)
    }
    
    /// Creates or updates configuration for a specific app
    func setAppConfiguration(_ config: AppMenuConfig) throws {
        completeConfiguration.setAppConfig(config)
        try saveCompleteConfiguration()
    }
    
    /// Removes the configuration for a specific app (falls back to global)
    func removeAppConfiguration(bundleIdentifier: String) throws {
        completeConfiguration.removeAppConfig(for: bundleIdentifier)
        try saveCompleteConfiguration()
    }
    
    /// Gets list of apps that have custom configurations
    func getConfiguredApps() -> [AppMenuConfig] {
        return completeConfiguration.appConfigurations
    }
    
    // MARK: - Default Configuration
    private func createDefaultConfiguration() {
        // Start with 3 items showcasing different action types
        // Including a menu with sub-items to demonstrate the feature
        menuItems = [
            MenuItemConfig(
                label: "Shortcuts",
                icon: "command",
                actionType: .custom(""),
                subItems: [
                    MenuItemConfig(
                        label: "Reopen Closed Tab",
                        icon: "arrow.uturn.backward",
                        actionType: .custom(""),
                        shortcut: ShortcutConfig(key: "T", modifiers: [.command, .shift])
                    ),
                    MenuItemConfig(
                        label: "Close Current Tab",
                        icon: "xmark",
                        actionType: .custom(""),
                        shortcut: ShortcutConfig(key: "W", modifiers: [.command])
                    )
                ],
                order: 0
            ),
            MenuItemConfig(
                label: "Safari",
                icon: "safari",
                actionType: .openApp(OpenAppConfig(applicationPath: "/Applications/Safari.app")),
                order: 1
            ),
            MenuItemConfig(
                label: "Google",
                icon: "globe",
                actionType: .openURL("https://www.google.com"),
                order: 2
            )
        ]
        
        // Create complete configuration with these as global items
        completeConfiguration = CompleteMenuConfiguration(
            version: 2,
            globalMenuItems: menuItems,
            appConfigurations: [],
            lastModified: Date()
        )
        
        // Sync resolved items
        resolvedMenuItems = menuItems
        resolutionSource = "Global"
        
        // Save default configuration
        try? saveConfiguration()
    }
    
    // MARK: - Import/Export
    
    /// Exports global menu items as JSON (for backward compatibility)
    func exportConfiguration() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(menuItems),
              let jsonString = String(data: data, encoding: .utf8) else {
            return nil
        }
        return jsonString
    }
    
    /// Exports the complete configuration including per-app settings
    func exportCompleteConfiguration() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(completeConfiguration),
              let jsonString = String(data: data, encoding: .utf8) else {
            return nil
        }
        return jsonString
    }
    
    /// Imports configuration from JSON (supports both legacy and new format)
    func importConfiguration(from jsonString: String) throws {
        guard let data = jsonString.data(using: .utf8) else {
            throw NSError(domain: "ConfigurationManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON string"])
        }
        
        // Try to detect and load with migration support
        let importedConfig = try ConfigurationMigrator.loadConfiguration(from: data)
        
        // Validate global items
        try validateConfiguration(importedConfig.globalMenuItems)
        
        // Apply imported configuration
        completeConfiguration = importedConfig
        menuItems = completeConfiguration.globalMenuItems
        
        try saveCompleteConfiguration()
    }
    
    /// Imports legacy format (array of MenuItemConfig) as global items
    func importLegacyConfiguration(from jsonString: String) throws {
        guard let data = jsonString.data(using: .utf8) else {
            throw NSError(domain: "ConfigurationManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON string"])
        }
        
        let decoder = JSONDecoder()
        let importedItems = try decoder.decode([MenuItemConfig].self, from: data)
        
        // Validate configuration
        try validateConfiguration(importedItems)
        
        // Apply imported configuration as global items
        menuItems = importedItems
        completeConfiguration.globalMenuItems = importedItems
        
        try saveCompleteConfiguration()
    }
    
    // MARK: - Validation
    func validateConfiguration(_ items: [MenuItemConfig]) throws {
        var shortcuts: Set<ShortcutConfig> = []
        
        func validateItem(_ item: MenuItemConfig) throws {
            // Check for duplicate shortcuts
            if let shortcut = item.shortcut {
                if shortcuts.contains(shortcut) {
                    throw NSError(domain: "ConfigurationManager", code: 2, userInfo: [NSLocalizedDescriptionKey: "Duplicate shortcut: \(shortcut.displayString)"])
                }
                shortcuts.insert(shortcut)
            }
            
            // Recursively validate sub-items
            for subItem in item.subItems {
                try validateItem(subItem)
            }
        }
        
        for item in items {
            try validateItem(item)
        }
    }
    
    func hasShortcutConflict(_ shortcut: ShortcutConfig, excluding itemId: UUID? = nil) -> Bool {
        func checkItem(_ item: MenuItemConfig) -> Bool {
            if item.id != itemId, item.shortcut == shortcut {
                return true
            }
            return item.subItems.contains { checkItem($0) }
        }
        
        return menuItems.contains { checkItem($0) }
    }
    
    // MARK: - Item Movement Operations

    /// Delete a main menu item by ID
    func deleteItem(id: UUID) {
        MenuItemOperations.deleteItem(id: id, from: &menuItems)
        try? saveConfiguration()
    }

    /// Delete a sub-item from a parent menu item
    func deleteSubItem(parentId: UUID, subItemId: UUID) {
        MenuItemOperations.deleteSubItem(parentId: parentId, subItemId: subItemId, from: &menuItems)
        try? saveConfiguration()
    }

    /// Move a main menu item up one position
    func moveItemUp(id: UUID) {
        MenuItemOperations.moveItemUp(id: id, in: &menuItems)
        try? saveConfiguration()
    }

    /// Move a main menu item down one position
    func moveItemDown(id: UUID) {
        MenuItemOperations.moveItemDown(id: id, in: &menuItems)
        try? saveConfiguration()
    }

    /// Reorder items via drag-and-drop
    func reorderItems(from source: IndexSet, to destination: Int) {
        MenuItemOperations.reorderItems(from: source, to: destination, in: &menuItems)
        try? saveConfiguration()
    }

    /// Move a sub-item up or down within its parent
    func moveSubItem(parentId: UUID, subItemId: UUID, moveUp: Bool) {
        MenuItemOperations.moveSubItem(parentId: parentId, subItemId: subItemId, moveUp: moveUp, in: &menuItems)
        try? saveConfiguration()
    }

    /// Move a main item to become a sub-item of another main item
    func moveItemToSubMenu(itemId: UUID, parentId: UUID) {
        // Store parent label before modifying array
        guard let parentIndex = menuItems.firstIndex(where: { $0.id == parentId }) else { return }
        let parentLabel = menuItems[parentIndex].label

        // Perform the operation using MenuItemOperations
        let success = MenuItemOperations.moveItemToSubMenu(itemId: itemId, parentId: parentId, in: &menuItems)

        if success {
            // Save changes
            try? saveConfiguration()
            ToastManager.shared.show("Item moved to \(parentLabel) sub-menu")
        } else {
            ToastManager.shared.show("Couldn't move this item")
        }
    }
    
    /// Promote a sub-item to become a main item
    func promoteSubItemToMain(subItemId: UUID, fromParentId: UUID) {
        // Perform the operation using MenuItemOperations
        let success = MenuItemOperations.promoteSubItemToMain(subItemId: subItemId, fromParentId: fromParentId, in: &menuItems)

        if success {
            // Save changes
            try? saveConfiguration()
            ToastManager.shared.show("Item promoted to main menu")
        } else {
            ToastManager.shared.show("Couldn't promote this item")
        }
    }
    
    /// Move a sub-item from one parent to another parent
    func moveSubItemToOtherParent(subItemId: UUID, fromParentId: UUID, toParentId: UUID) {
        guard let fromParentIndex = menuItems.firstIndex(where: { $0.id == fromParentId }),
              let toParentIndex = menuItems.firstIndex(where: { $0.id == toParentId }),
              let subItemIndex = menuItems[fromParentIndex].subItems.firstIndex(where: { $0.id == subItemId }),
              fromParentId != toParentId else { return }

        // Remove from current parent
        let subItem = menuItems[fromParentIndex].subItems.remove(at: subItemIndex)
        
        // Add to new parent
        menuItems[toParentIndex].subItems.append(subItem)
        
        // Save changes
        try? saveConfiguration()
        
        ToastManager.shared.show("Item moved to \(menuItems[toParentIndex].label) sub-menu")
    }
    
    /// Get available parent items for moving (excludes the item itself and items that already have it as a parent)
    func getAvailableParents(excluding itemId: UUID) -> [MenuItemConfig] {
        return MenuItemOperations.getAvailableParents(excluding: itemId, from: menuItems)
    }
    
    /// Reorder main items to ensure consecutive order values
    private func reorderMainItems() {
        let sortedItems = menuItems.sorted(by: { $0.order < $1.order })
        for (index, item) in sortedItems.enumerated() {
            if let itemIndex = menuItems.firstIndex(where: { $0.id == item.id }) {
                menuItems[itemIndex].order = index
            }
        }
    }
}
