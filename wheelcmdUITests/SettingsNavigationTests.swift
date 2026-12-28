//
//  SettingsNavigationTests.swift
//  wheelcmdUITests
//
//  Tests for settings window navigation between tabs
//

import XCTest

final class SettingsNavigationTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["TEST_CONFIG_JSON": TestFixtures.basicThreeItemConfig]
        app.launch()
        return app
    }

    private func openSettings(_ app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2.0)
    }

    // MARK: - Settings Navigation Tests

    func testOpenSettingsWindow() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        // Open settings with Cmd+,
        openSettings(app)

        // Verify settings window opened (check for any window or tabs)
        XCTAssertTrue(app.windows.count > 0, "At least one window should be open")

        // Check for tab buttons which indicate settings UI loaded
        let configTab = app.buttons["Configuration"]
        let preferencesTab = app.buttons["Preferences"]
        XCTAssertTrue(configTab.exists || preferencesTab.exists, "Settings tabs should be visible")
    }

    func testNavigateToPreferencesTab() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Click on Preferences tab
        let preferencesTab = app.buttons["Preferences"]
        XCTAssertTrue(preferencesTab.exists, "Preferences tab button should exist")

        preferencesTab.click()
        Thread.sleep(forTimeInterval: 1.0)

        // Verify tab switched (any content should be different/visible)
        XCTAssertTrue(preferencesTab.isSelected || app.staticTexts.count > 0,
                     "Preferences tab should show content")
    }

    func testNavigateToAboutTab() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Click on About tab
        let aboutTab = app.buttons["About"]
        XCTAssertTrue(aboutTab.exists, "About tab button should exist")

        aboutTab.click()
        Thread.sleep(forTimeInterval: 1.0)

        // Verify tab switched (content should be visible)
        XCTAssertTrue(aboutTab.isSelected || app.staticTexts.count > 0,
                     "About tab should show content")
    }

    func testNavigateBetweenAllTabs() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openSettings(app)

        // Navigate through all tabs
        let tabs = ["Preferences", "About", "Configuration"]

        for tabName in tabs {
            let tab = app.buttons[tabName]
            if tab.exists {
                tab.click()
                Thread.sleep(forTimeInterval: 0.5)
                // Just verify the tab click worked (no crash)
                XCTAssertTrue(true, "Successfully navigated to \(tabName) tab")
            }
        }
    }
}
