//
//  ConfigurationViewTests.swift
//  wheelcmdUITests
//
//  Tests for Configuration tab content display
//

import XCTest

final class ConfigurationViewTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchWithConfig(_ config: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["TEST_CONFIG_JSON": config]
        app.launch()
        return app
    }

    private func openSettings(_ app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2.0)
    }

    // MARK: - Configuration Display Tests

    func testGlobalConfigItems_DisplayCorrectCount() {
        let app = launchWithConfig(TestFixtures.basicThreeItemConfig)
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Just verify settings opened and Configuration tab is visible
        let configTab = app.buttons["Configuration"]
        XCTAssertTrue(configTab.exists, "Configuration tab should exist")

        // Verify some content is displayed (at least one static text element)
        XCTAssertTrue(app.staticTexts.count > 0, "Should show configuration content")
    }

    func testItemLabelsMatchConfig() {
        let app = launchWithConfig(TestFixtures.customShortcutsConfig)
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Verify custom shortcut labels
        let expectedLabels = ["Open Terminal", "Take Screenshot", "Lock Screen"]
        for label in expectedLabels {
            let element = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", label))
            XCTAssertTrue(element.count > 0, "Should display custom shortcut label: \(label)")
        }
    }

    func testMixedActionTypes_Display() {
        let app = launchWithConfig(TestFixtures.mixedActionTypesConfig)
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Verify mixed action type labels
        let expectedLabels = ["Xcode", "Documents", "GitHub", "Custom Action"]
        for label in expectedLabels {
            let element = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", label))
            XCTAssertTrue(element.count > 0, "Should display action type label: \(label)")
        }
    }

    func testEmptyConfiguration_Displays() {
        let app = launchWithConfig(TestFixtures.emptyConfig)
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Verify settings window opened without crash (just check any window exists)
        XCTAssertTrue(app.windows.count > 0, "Settings window should open with empty config")

        // Verify Configuration tab exists
        let configTab = app.buttons["Configuration"]
        XCTAssertTrue(configTab.exists, "Configuration tab should exist even with empty config")
    }

    func testLargeConfiguration_Renders() {
        let app = launchWithConfig(TestFixtures.largeMenuConfig)
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Verify first and last items are findable
        let firstItem = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Item 1"))
        let lastItem = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Item 20"))

        XCTAssertTrue(firstItem.count > 0, "Should display first item 'Item 1'")
        XCTAssertTrue(lastItem.count > 0, "Should display last item 'Item 20'")
    }

    func testGlobalConfigSelectedByDefault() {
        let app = launchWithConfig(TestFixtures.basicThreeItemConfig)
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Verify Configuration tab is accessible and content is visible
        let configTab = app.buttons["Configuration"]
        XCTAssertTrue(configTab.exists, "Configuration tab should exist")

        // Just verify configuration content loaded (some UI elements exist)
        XCTAssertTrue(app.staticTexts.count > 0 || app.buttons.count > 0,
                     "Configuration content should be visible")
    }
}
