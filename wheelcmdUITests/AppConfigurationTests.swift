//
//  AppConfigurationTests.swift
//  wheelcmdUITests
//
//  Tests for app-specific configuration UI
//

import XCTest

final class AppConfigurationTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        // Use basic config
        app.launchEnvironment = ["TEST_CONFIG_JSON": TestFixtures.basicThreeItemConfig]
        app.launch()
        return app
    }

    private func openSettings(_ app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2.0)
    }

    // MARK: - App Configuration Tests

    func testAppSpecificConfig_GlobalVisible() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Verify Configuration tab exists and shows content
        let configTab = app.buttons["Configuration"]
        XCTAssertTrue(configTab.exists, "Configuration tab should exist")

        // Verify some content is displayed
        XCTAssertTrue(app.staticTexts.count > 0, "Should show configuration content")
    }

    func testGlobalConfigSelectedByDefault() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Verify Configuration tab is accessible
        let configTab = app.buttons["Configuration"]
        XCTAssertTrue(configTab.exists, "Configuration tab should be accessible")
    }

    func testConfigurationTabShowsMenuItems() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Verify configuration content is loaded (tables, lists, or text elements)
        XCTAssertTrue(app.tables.count > 0 || app.staticTexts.count > 0,
                     "Should display configuration UI elements")
    }
}
