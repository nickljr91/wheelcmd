//
//  ConfigurationPersistenceTests.swift
//  wheelcmdTests
//
//  Tests for JSON serialization, migration, and validation
//

import XCTest
@testable import wheelcmd

final class ConfigurationPersistenceTests: XCTestCase {

    override func setUp() {
        super.setUp()
        isTestMode = true
    }

    override func tearDown() {
        isTestMode = false
        super.tearDown()
    }

    // MARK: - MenuItemConfig JSON Round-Trip Tests

    func testMenuItemConfig_JSONRoundTrip_OpenURL() throws {
        let originalItem = MenuItemConfig(
            label: "Google",
            icon: "globe",
            actionType: .openURL("https://www.google.com"),
            order: 0
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(originalItem)

        let decoder = JSONDecoder()
        let decodedItem = try decoder.decode(MenuItemConfig.self, from: data)

        XCTAssertEqual(decodedItem.label, originalItem.label)
        XCTAssertEqual(decodedItem.actionType, originalItem.actionType)
    }

    func testMenuItemConfig_JSONRoundTrip_ScriptAction() throws {
        let scriptConfig = ScriptConfig(
            scriptPath: "/tmp/test.sh",
            arguments: ["--flag", "value"],
            runInTerminal: true,
            workingDirectory: "/tmp",
            enableDynamicArguments: true
        )
        let originalItem = MenuItemConfig(
            label: "Run Script",
            icon: "terminal",
            actionType: .scriptAction(scriptConfig),
            order: 0
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(originalItem)

        let decoder = JSONDecoder()
        let decodedItem = try decoder.decode(MenuItemConfig.self, from: data)

        XCTAssertEqual(decodedItem.label, originalItem.label)
        XCTAssertEqual(decodedItem.actionType, originalItem.actionType)

        // Verify script config details
        if case let .scriptAction(config) = decodedItem.actionType {
            XCTAssertEqual(config.scriptPath, "/tmp/test.sh")
            XCTAssertEqual(config.arguments, ["--flag", "value"])
            XCTAssertTrue(config.runInTerminal)
            XCTAssertEqual(config.workingDirectory, "/tmp")
            XCTAssertTrue(config.enableDynamicArguments)
        } else {
            XCTFail("Action type should be scriptAction")
        }
    }

    func testMenuItemConfig_JSONRoundTrip_OpenFile() throws {
        let fileConfig = OpenFileConfig(
            filePath: "/tmp/test.txt",
            applicationPath: "/System/Applications/TextEdit.app"
        )
        let originalItem = MenuItemConfig(
            label: "Open File",
            icon: "doc",
            actionType: .openFile(fileConfig),
            order: 0
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(originalItem)

        let decoder = JSONDecoder()
        let decodedItem = try decoder.decode(MenuItemConfig.self, from: data)

        XCTAssertEqual(decodedItem.label, originalItem.label)
        XCTAssertEqual(decodedItem.actionType, originalItem.actionType)
    }

    func testMenuItemConfig_JSONRoundTrip_OpenApp() throws {
        let appConfig = OpenAppConfig(
            applicationPath: "/Applications/Safari.app",
            applicationBundleId: "com.apple.Safari"
        )
        let originalItem = MenuItemConfig(
            label: "Safari",
            icon: "safari",
            actionType: .openApp(appConfig),
            order: 0
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(originalItem)

        let decoder = JSONDecoder()
        let decodedItem = try decoder.decode(MenuItemConfig.self, from: data)

        XCTAssertEqual(decodedItem.label, originalItem.label)
        XCTAssertEqual(decodedItem.actionType, originalItem.actionType)
    }

    func testMenuItemConfig_JSONRoundTrip_CaptureScreenshot() throws {
        let screenshotConfig = ScreenshotConfig(
            captureMode: .frontWindow,
            saveToFolder: "~/Desktop",
            fileNameTemplate: "Screenshot_{timestamp}",
            openAfterCapture: true
        )
        let originalItem = MenuItemConfig(
            label: "Screenshot",
            icon: "camera.viewfinder",
            actionType: .captureScreenshot(screenshotConfig),
            order: 0
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(originalItem)

        let decoder = JSONDecoder()
        let decodedItem = try decoder.decode(MenuItemConfig.self, from: data)

        XCTAssertEqual(decodedItem.label, originalItem.label)
        XCTAssertEqual(decodedItem.actionType, originalItem.actionType)
    }

    // MARK: - CompleteMenuConfiguration Round-Trip Tests

    func testCompleteMenuConfiguration_JSONRoundTrip() throws {
        let item1 = MenuItemConfig(label: "Item 1", icon: "star", order: 0)
        let item2 = MenuItemConfig(label: "Item 2", icon: "circle", order: 1)

        let appConfig = AppMenuConfig(
            bundleIdentifier: "com.example.app",
            appName: "Example App",
            menuItems: [item2]
        )

        let originalConfig = CompleteMenuConfiguration(
            version: 2,
            globalMenuItems: [item1],
            appConfigurations: [appConfig],
            lastModified: Date()
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(originalConfig)

        let decoder = JSONDecoder()
        let decodedConfig = try decoder.decode(CompleteMenuConfiguration.self, from: data)

        XCTAssertEqual(decodedConfig.version, 2)
        XCTAssertEqual(decodedConfig.globalMenuItems.count, 1)
        XCTAssertEqual(decodedConfig.globalMenuItems[0].label, "Item 1")
        XCTAssertEqual(decodedConfig.appConfigurations.count, 1)
        XCTAssertEqual(decodedConfig.appConfigurations[0].bundleIdentifier, "com.example.app")
    }

    func testAppMenuConfig_BackwardCompatibility_LegacyInheritanceFields() throws {
        let jsonString = """
        {
            "bundleIdentifier": "com.example.legacy",
            "appName": "Legacy App",
            "inheritFromGlobal": true,
            "menuItems": [],
            "overrides": {},
            "excludedItemIds": ["some-uuid"],
            "additionalItems": []
        }
        """
        let data = jsonString.data(using: .utf8)!
        let config = try JSONDecoder().decode(AppMenuConfig.self, from: data)

        XCTAssertEqual(config.bundleIdentifier, "com.example.legacy")
        XCTAssertEqual(config.appName, "Legacy App")
        XCTAssertTrue(config.menuItems.isEmpty)
    }

    // MARK: - ScriptConfig Backward Compatibility Tests

    func testScriptConfig_BackwardCompatibility_MissingDynamicArgumentsField() throws {
        // Create JSON without enableDynamicArguments field
        let jsonString = """
        {
            "scriptPath": "/tmp/test.sh",
            "arguments": ["arg1"],
            "runInTerminal": false
        }
        """

        let decoder = JSONDecoder()
        let data = jsonString.data(using: .utf8)!
        let config = try decoder.decode(ScriptConfig.self, from: data)

        XCTAssertEqual(config.scriptPath, "/tmp/test.sh")
        XCTAssertEqual(config.arguments, ["arg1"])
        XCTAssertFalse(config.runInTerminal)
        XCTAssertFalse(config.enableDynamicArguments, "Should default to false when field is missing")
    }

    // MARK: - ConfigurationMigrator Tests

    func testConfigurationMigrator_IsLegacyFormat_Array() throws {
        // Create JSON array (legacy format)
        let legacyJSON = """
        [
            {
                "id": "12345678-1234-1234-1234-123456789012",
                "label": "Test",
                "icon": "star",
                "actionType": { "custom": "" },
                "subItems": [],
                "order": 0
            }
        ]
        """

        let data = legacyJSON.data(using: .utf8)!
        let isLegacy = ConfigurationMigrator.isLegacyFormat(data: data)

        XCTAssertTrue(isLegacy, "Should detect JSON array as legacy format")
    }

    func testConfigurationMigrator_IsLegacyFormat_NewFormat() throws {
        // Create JSON object with version key (new format)
        let newJSON = """
        {
            "version": 2,
            "globalMenuItems": [],
            "appConfigurations": [],
            "lastModified": "2024-01-01T00:00:00Z"
        }
        """

        let data = newJSON.data(using: .utf8)!
        let isLegacy = ConfigurationMigrator.isLegacyFormat(data: data)

        XCTAssertFalse(isLegacy, "Should detect new format with version key")
    }

    func testConfigurationMigrator_MigrateLegacyConfig() throws {
        let item1 = MenuItemConfig(label: "Legacy Item 1", icon: "star", order: 0)
        let item2 = MenuItemConfig(label: "Legacy Item 2", icon: "circle", order: 1)

        // Encode legacy format (array of items)
        let encoder = JSONEncoder()
        let legacyData = try encoder.encode([item1, item2])

        // Migrate
        let migratedConfig = try ConfigurationMigrator.migrateLegacyConfig(data: legacyData)

        XCTAssertEqual(migratedConfig.version, 2, "Migrated config should have version 2")
        XCTAssertEqual(migratedConfig.globalMenuItems.count, 2, "Should migrate all items to global menu")
        XCTAssertEqual(migratedConfig.globalMenuItems[0].label, "Legacy Item 1")
        XCTAssertEqual(migratedConfig.globalMenuItems[1].label, "Legacy Item 2")
        XCTAssertTrue(migratedConfig.appConfigurations.isEmpty, "Should have no app configs")
    }

    func testConfigurationMigrator_LoadConfiguration_NewFormat() throws {
        let newConfig = CompleteMenuConfiguration(
            version: 2,
            globalMenuItems: [MenuItemConfig(label: "Test", icon: "star", order: 0)],
            appConfigurations: [],
            lastModified: Date()
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(newConfig)

        // Load configuration (should detect new format)
        let loadedConfig = try ConfigurationMigrator.loadConfiguration(from: data)

        XCTAssertEqual(loadedConfig.version, 2)
        XCTAssertEqual(loadedConfig.globalMenuItems.count, 1)
        XCTAssertEqual(loadedConfig.globalMenuItems[0].label, "Test")
    }

    func testConfigurationMigrator_LoadConfiguration_LegacyFallback() throws {
        let legacyItems = [
            MenuItemConfig(label: "Legacy 1", icon: "star", order: 0),
            MenuItemConfig(label: "Legacy 2", icon: "circle", order: 1)
        ]

        let encoder = JSONEncoder()
        let data = try encoder.encode(legacyItems)

        // Load configuration (should detect legacy format and migrate)
        let loadedConfig = try ConfigurationMigrator.loadConfiguration(from: data)

        XCTAssertEqual(loadedConfig.version, 2, "Should migrate to version 2")
        XCTAssertEqual(loadedConfig.globalMenuItems.count, 2)
        XCTAssertEqual(loadedConfig.globalMenuItems[0].label, "Legacy 1")
        XCTAssertEqual(loadedConfig.globalMenuItems[1].label, "Legacy 2")
    }

    // MARK: - Validation Tests

    func testValidateConfiguration_NoDuplicateShortcuts() throws {
        let item1 = MenuItemConfig(
            label: "Item 1",
            icon: "star",
            shortcut: ShortcutConfig(key: "A", modifiers: [.command]),
            order: 0
        )
        let item2 = MenuItemConfig(
            label: "Item 2",
            icon: "circle",
            shortcut: ShortcutConfig(key: "B", modifiers: [.command]),
            order: 1
        )

        let configManager = ConfigurationManager.shared
        configManager.menuItems = []

        // Should not throw
        XCTAssertNoThrow(try configManager.validateConfiguration([item1, item2]))
    }

    func testValidateConfiguration_DuplicateShortcuts_Throws() throws {
        let duplicateShortcut = ShortcutConfig(key: "A", modifiers: [.command])
        let item1 = MenuItemConfig(
            label: "Item 1",
            icon: "star",
            shortcut: duplicateShortcut,
            order: 0
        )
        let item2 = MenuItemConfig(
            label: "Item 2",
            icon: "circle",
            shortcut: duplicateShortcut,
            order: 1
        )

        let configManager = ConfigurationManager.shared
        configManager.menuItems = []

        // Should throw an error containing "Duplicate shortcut"
        XCTAssertThrowsError(try configManager.validateConfiguration([item1, item2])) { error in
            let nsError = error as NSError
            XCTAssertTrue(nsError.localizedDescription.contains("Duplicate shortcut"))
        }
    }

    func testHasShortcutConflict_DetectsConflict() {
        let shortcut = ShortcutConfig(key: "A", modifiers: [.command])
        let item1 = MenuItemConfig(
            label: "Item 1",
            icon: "star",
            shortcut: shortcut,
            order: 0
        )

        let configManager = ConfigurationManager.shared
        configManager.menuItems = [item1]

        // Check for conflict with a different item ID
        let hasConflict = configManager.hasShortcutConflict(shortcut, excluding: UUID())

        XCTAssertTrue(hasConflict, "Should detect shortcut conflict")
    }

    func testHasShortcutConflict_IgnoresExcludedItem() {
        let shortcut = ShortcutConfig(key: "A", modifiers: [.command])
        let itemId = UUID()
        let item1 = MenuItemConfig(
            id: itemId,
            label: "Item 1",
            icon: "star",
            shortcut: shortcut,
            order: 0
        )

        let configManager = ConfigurationManager.shared
        configManager.menuItems = [item1]

        // Check for conflict with the same item ID (should be excluded)
        let hasConflict = configManager.hasShortcutConflict(shortcut, excluding: itemId)

        XCTAssertFalse(hasConflict, "Should not detect conflict when item is excluded")
    }
}
