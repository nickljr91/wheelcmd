/// Example test cases demonstrating TestFixtures usage patterns
/// These serve as templates for writing new UI tests

import XCTest

final class ExampleTestCases: XCTestCase {
    
    // MARK: - Example 1: Using Pre-defined Fixtures
    
    func testExample_BasicThreeItems() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = [
            "TEST_CONFIG_JSON": TestFixtures.basicThreeItemConfig
        ]
        app.launch()
        
        // Your test logic here...
        // This config has: Shortcuts, Safari, viatick
    }
    
    func testExample_EmptyConfiguration() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = [
            "TEST_CONFIG_JSON": TestFixtures.emptyConfig
        ]
        app.launch()
        
        // Test behavior with no menu items
        app.typeKey(",", modifierFlags: .command)
        
        let table = app.tables.firstMatch
        XCTAssertTrue(table.exists)
        // Should show empty state or placeholder
    }
    
    // MARK: - Example 2: Using Common Items Builder
    
    func testExample_CustomCommonItems() throws {
        // Build custom config from common items
        let config = TestFixtures.customConfig(items: [
            TestFixtures.CommonItems.shortcuts,
            TestFixtures.CommonItems.safari,
            TestFixtures.CommonItems.customShortcut(label: "My Custom Item", icon: "star")
        ])
        
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["TEST_CONFIG_JSON": config]
        app.launch()
        
        // Test with custom configuration
    }
    
    // MARK: - Example 3: Testing Different Action Types
    
    func testExample_MixedActionTypes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = [
            "TEST_CONFIG_JSON": TestFixtures.mixedActionTypesConfig
        ]
        app.launch()
        
        app.typeKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2.0)
        
        let table = app.tables.firstMatch
        
        // Verify different action types are displayed
        XCTAssertTrue(table.staticTexts["Xcode"].exists)  // openApp
        XCTAssertTrue(table.staticTexts["Documents"].exists)  // openFolder
        XCTAssertTrue(table.staticTexts["GitHub"].exists)  // openURL
        XCTAssertTrue(table.staticTexts["Custom Action"].exists)  // custom
    }
    
    // MARK: - Example 4: Testing Nested Menus
    
    func testExample_NestedMenus() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = [
            "TEST_CONFIG_JSON": TestFixtures.nestedMenuConfig
        ]
        app.launch()
        
        app.typeKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2.0)
        
        // Verify parent menu items exist
        let table = app.tables.firstMatch
        XCTAssertTrue(table.staticTexts["Development"].exists)
        XCTAssertTrue(table.staticTexts["Browsers"].exists)
        
        // Could expand to test disclosure triangles and submenu visibility
    }
    
    // MARK: - Example 5: Creating Test-Specific Configuration
    
    func testExample_SpecificScenario() throws {
        // Build a custom configuration for this specific test
        let config = TestFixtures.customConfig(items: [
            .customShortcut(label: "Item to Move", icon: "arrow.up.arrow.down"),
            .customShortcut(label: "Target Position", icon: "target"),
            .customShortcut(label: "Another Item", icon: "star")
        ])
        
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["TEST_CONFIG_JSON": config]
        app.launch()
        
        app.typeKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2.0)
        
        // Test drag-and-drop or move functionality
        let table = app.tables.firstMatch
        let itemToMove = table.staticTexts["Item to Move"]
        
        XCTAssertTrue(itemToMove.exists)
        // ... test move logic
    }
    
    // MARK: - Example 6: App-Specific Configuration
    
    func testExample_AppSpecificMenus() throws {
        let config = TestFixtures.configWithApps(
            globalItems: [
                .shortcutsMenuItem,
                .safariMenuItem
            ],
            appConfigs: [
                AppTestConfig(
                    appName: "Xcode",
                    bundleIdentifier: "com.apple.dt.Xcode",
                    menuItems: [
                        .customShortcut(label: "Build Project", icon: "hammer"),
                        .customShortcut(label: "Run Tests", icon: "checkmark.circle"),
                        .customShortcut(label: "Clean Build", icon: "trash")
                    ]
                ),
                AppTestConfig(
                    appName: "Safari",
                    bundleIdentifier: "com.apple.Safari",
                    menuItems: [
                        .openURLItem(label: "Google", url: "https://google.com"),
                        .openURLItem(label: "GitHub", url: "https://github.com")
                    ]
                )
            ]
        )
        
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["TEST_CONFIG_JSON": config]
        app.launch()
        
        // Test app-specific menu behavior
    }
    
    // MARK: - Example 7: Inline Custom Builder
    
    func testExample_InlineBuilder() throws {
        // For truly unique scenarios, build inline
        let customConfig = TestFixtures.customConfig(items: [
            .openAppItem(label: "Terminal", path: "/System/Applications/Utilities/Terminal.app"),
            .openFolderItem(label: "Downloads", path: "~/Downloads"),
            .menuWithSubItems(
                label: "Quick Actions",
                icon: "bolt",
                subItems: [
                    .customShortcut(label: "Screenshot", icon: "camera"),
                    .customShortcut(label: "Lock Screen", icon: "lock"),
                    .customShortcut(label: "Sleep", icon: "moon")
                ]
            )
        ])
        
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["TEST_CONFIG_JSON": customConfig]
        app.launch()
        
        // Test custom scenario
    }
    
    // MARK: - Example 8: Data-Driven Testing
    
    func testExample_MultipleConfigurations() throws {
        let testCases: [(name: String, config: String, expectedCount: Int)] = [
            ("Empty", TestFixtures.emptyConfig, 0),
            ("Three Items", TestFixtures.basicThreeItemConfig, 3),
            ("Custom Shortcuts", TestFixtures.customShortcutsConfig, 3),
            ("Mixed Types", TestFixtures.mixedActionTypesConfig, 4)
        ]
        
        for testCase in testCases {
            print("Testing configuration: \(testCase.name)")
            
            let app = XCUIApplication()
            app.launchArguments = ["--uitesting"]
            app.launchEnvironment = ["TEST_CONFIG_JSON": testCase.config]
            app.launch()
            
            app.typeKey(",", modifierFlags: .command)
            Thread.sleep(forTimeInterval: 2.0)
            
            let table = app.tables.firstMatch
            XCTAssertTrue(table.exists, "Table should exist for \(testCase.name)")
            
            // Validate expected count
            // (actual validation logic depends on your needs)
            
            app.terminate()
        }
    }
    
    // MARK: - Example 9: Reusable Helper Pattern
    
    private func launchWithConfig(_ config: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["TEST_CONFIG_JSON": config]
        app.launch()
        return app
    }
    
    private func openPreferences(_ app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2.0)
    }
    
    func testExample_UsingHelpers() throws {
        let app = launchWithConfig(TestFixtures.basicThreeItemConfig)
        openPreferences(app)
        
        let table = app.tables.firstMatch
        XCTAssertTrue(table.exists)
        
        // Your test logic...
    }
}

// MARK: - Additional Fixture Examples

extension TestFixtures {
    
    /// Example: Stress test with many items
    static var largeMenuConfig: String {
        var items: [TestMenuItem] = []
        for i in 1...20 {
            items.append(.customShortcut(label: "Item \(i)", icon: "star"))
        }
        return customConfig(items: items)
    }
    
    /// Example: Configuration for testing reordering
    static var reorderingTestConfig: String {
        customConfig(items: [
            .customShortcut(label: "First", icon: "1.circle"),
            .customShortcut(label: "Second", icon: "2.circle"),
            .customShortcut(label: "Third", icon: "3.circle"),
            .customShortcut(label: "Fourth", icon: "4.circle")
        ])
    }
    
    /// Example: Configuration with edge cases
    static var edgeCaseConfig: String {
        customConfig(items: [
            .customShortcut(label: "", icon: "questionmark"),  // Empty label
            .customShortcut(label: "Very Long Label That Should Wrap or Truncate Properly in the UI", icon: "text.alignleft"),
            .customShortcut(label: "Special Ch@r$", icon: "exclamationmark.triangle"),
            .openAppItem(label: "NonExistent", path: "/Applications/DoesNotExist.app")  // Invalid path
        ])
    }
}
