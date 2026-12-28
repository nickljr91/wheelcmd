/// Copyright (c) 2026 wheelcmd Development Team
///
/// Test fixtures for UI testing
/// Provides reusable test configuration data

import Foundation

/// Test configuration fixtures for wheelcmd UI tests
enum TestFixtures {
    
    // MARK: - Complete Configurations
    
    /// Basic configuration with 3 items (Shortcuts, Safari, viatick)
    static var basicThreeItemConfig: String {
        let config = CompleteTestConfig(
            globalMenuItems: [
                .shortcutsMenuItem,
                .safariMenuItem,
                .viatickMenuItem
            ]
        )
        return config.toJSON()
    }
    
    /// Configuration with only custom shortcuts
    static var customShortcutsConfig: String {
        let config = CompleteTestConfig(
            globalMenuItems: [
                .customShortcut(label: "Open Terminal", icon: "terminal"),
                .customShortcut(label: "Take Screenshot", icon: "camera"),
                .customShortcut(label: "Lock Screen", icon: "lock")
            ]
        )
        return config.toJSON()
    }
    
    /// Configuration with various action types
    static var mixedActionTypesConfig: String {
        let config = CompleteTestConfig(
            globalMenuItems: [
                .openAppItem(label: "Xcode", path: "/Applications/Xcode.app"),
                .openFolderItem(label: "Documents", path: "~/Documents"),
                .openURLItem(label: "GitHub", url: "https://github.com"),
                .customShortcut(label: "Custom Action", icon: "star")
            ]
        )
        return config.toJSON()
    }
    
    /// Empty configuration (no menu items)
    static var emptyConfig: String {
        let config = CompleteTestConfig(globalMenuItems: [])
        return config.toJSON()
    }
    
    /// Configuration with nested submenu items
    static var nestedMenuConfig: String {
        let config = CompleteTestConfig(
            globalMenuItems: [
                .menuWithSubItems(
                    label: "Development",
                    icon: "hammer",
                    subItems: [
                        .openAppItem(label: "Xcode", path: "/Applications/Xcode.app"),
                        .openAppItem(label: "VS Code", path: "/Applications/Visual Studio Code.app")
                    ]
                ),
                .menuWithSubItems(
                    label: "Browsers",
                    icon: "globe",
                    subItems: [
                        .safariMenuItem,
                        .openAppItem(label: "Chrome", path: "/Applications/Google Chrome.app")
                    ]
                )
            ]
        )
        return config.toJSON()
    }
    
    // MARK: - Common Menu Items
    
    /// Pre-defined common menu items for reuse
    enum CommonItems {
        static let shortcuts = TestMenuItem.shortcutsMenuItem
        static let safari = TestMenuItem.safariMenuItem
        static let viatick = TestMenuItem.viatickMenuItem
        
        static func customShortcut(label: String, icon: String = "star") -> TestMenuItem {
            .customShortcut(label: label, icon: icon)
        }
        
        static func openApp(label: String, path: String) -> TestMenuItem {
            .openAppItem(label: label, path: path)
        }
    }
    
    // MARK: - Custom Configuration Builder
    
    /// Build a custom configuration with specific items
    /// - Parameter items: Array of menu items
    /// - Returns: JSON string for test configuration
    static func customConfig(items: [TestMenuItem]) -> String {
        let config = CompleteTestConfig(globalMenuItems: items)
        return config.toJSON()
    }
    
    /// Build configuration with app-specific overrides
    /// - Parameters:
    ///   - globalItems: Global menu items
    ///   - appConfigs: Per-app configurations
    /// - Returns: JSON string for test configuration
    static func configWithApps(
        globalItems: [TestMenuItem],
        appConfigs: [AppTestConfig] = []
    ) -> String {
        let config = CompleteTestConfig(
            globalMenuItems: globalItems,
            appConfigurations: appConfigs
        )
        return config.toJSON()
    }
}

// MARK: - Test Data Models

/// Test menu item builder
enum TestMenuItem {
    case custom(label: String, icon: String)
    case openApp(label: String, path: String)
    case openFolder(label: String, path: String)
    case openURL(label: String, url: String)
    case withSubItems(label: String, icon: String, subItems: [TestMenuItem])
    
    // Pre-defined items
    static let shortcutsMenuItem = TestMenuItem.custom(label: "Shortcuts", icon: "command")
    static let safariMenuItem = TestMenuItem.openApp(label: "Safari", path: "/Applications/Safari.app")
    static let viatickMenuItem = TestMenuItem.openApp(label: "Open viatick", path: "/Applications/viatick.app")
    
    static func customShortcut(label: String, icon: String) -> TestMenuItem {
        .custom(label: label, icon: icon)
    }
    
    static func openAppItem(label: String, path: String) -> TestMenuItem {
        .openApp(label: label, path: path)
    }
    
    static func openFolderItem(label: String, path: String) -> TestMenuItem {
        .openFolder(label: label, path: path)
    }
    
    static func openURLItem(label: String, url: String) -> TestMenuItem {
        .openURL(label: label, url: url)
    }
    
    static func menuWithSubItems(label: String, icon: String, subItems: [TestMenuItem]) -> TestMenuItem {
        .withSubItems(label: label, icon: icon, subItems: subItems)
    }
    
    /// Convert to JSON dictionary
    func toDict() -> [String: Any] {
        let id = UUID().uuidString
        
        var dict: [String: Any] = [
            "id": id,
            "order": 0,
            "subItems": []
        ]
        
        switch self {
        case .custom(let label, let icon):
            dict["label"] = label
            dict["icon"] = icon
            dict["actionType"] = ["custom": ["_0": ""]]
            
        case .openApp(let label, let path):
            dict["label"] = label
            dict["icon"] = "app.badge"
            dict["actionType"] = [
                "openApp": [
                    "_0": [
                        "applicationPath": path
                    ]
                ]
            ]
            
        case .openFolder(let label, let path):
            dict["label"] = label
            dict["icon"] = "folder"
            dict["actionType"] = ["openFolder": ["_0": path]]
            
        case .openURL(let label, let url):
            dict["label"] = label
            dict["icon"] = "link"
            dict["actionType"] = ["openURL": ["_0": url]]
            
        case .withSubItems(let label, let icon, let subItems):
            dict["label"] = label
            dict["icon"] = icon
            dict["actionType"] = ["custom": ["_0": ""]]
            dict["subItems"] = subItems.map { $0.toDict() }
        }
        
        return dict
    }
}

/// Complete test configuration
struct CompleteTestConfig {
    let version: Int = 2
    let globalMenuItems: [TestMenuItem]
    let appConfigurations: [AppTestConfig]
    let lastModified: String
    
    init(globalMenuItems: [TestMenuItem], appConfigurations: [AppTestConfig] = []) {
        self.globalMenuItems = globalMenuItems
        self.appConfigurations = appConfigurations
        
        let formatter = ISO8601DateFormatter()
        self.lastModified = formatter.string(from: Date())
    }
    
    /// Convert to JSON string
    func toJSON() -> String {
        let dict: [String: Any] = [
            "version": version,
            "globalMenuItems": globalMenuItems.map { $0.toDict() },
            "appConfigurations": appConfigurations.map { $0.toDict() },
            "lastModified": lastModified
        ]
        
        guard let jsonData = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted]),
              let jsonString = String(data: jsonData, encoding: .utf8) else {
            fatalError("Failed to serialize test configuration to JSON")
        }
        
        return jsonString
    }
}

/// App-specific test configuration
struct AppTestConfig {
    let appName: String
    let bundleIdentifier: String
    let menuItems: [TestMenuItem]
    
    func toDict() -> [String: Any] {
        return [
            "appName": appName,
            "bundleIdentifier": bundleIdentifier,
            "menuItems": menuItems.map { $0.toDict() }
        ]
    }
}

// MARK: - Usage Examples

extension TestFixtures {
    /// Example: Custom configuration for specific test scenario
    static var exampleMoveItemTest: String {
        customConfig(items: [
            .shortcutsMenuItem,
            .safariMenuItem,
            .customShortcut(label: "Test Item", icon: "star")
        ])
    }
    
    /// Example: Configuration with app-specific overrides
    static var exampleAppSpecificConfig: String {
        configWithApps(
            globalItems: [
                .shortcutsMenuItem,
                .safariMenuItem
            ],
            appConfigs: [
                AppTestConfig(
                    appName: "Xcode",
                    bundleIdentifier: "com.apple.dt.Xcode",
                    menuItems: [
                        .customShortcut(label: "Build", icon: "hammer"),
                        .customShortcut(label: "Run Tests", icon: "checkmark")
                    ]
                )
            ]
        )
    }
}
