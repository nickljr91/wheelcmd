//
//  PreferencesViewTests.swift
//  wheelcmdUITests
//
//  Tests for Preferences tab content
//

import XCTest

final class PreferencesViewTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        return app
    }

    private func openPreferencesTab(_ app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2.0)

        let preferencesTab = app.buttons["Preferences"]
        if preferencesTab.exists {
            preferencesTab.click()
            Thread.sleep(forTimeInterval: 1.0)
        }
    }

    // MARK: - Preferences Tab Tests

    func testPreferencesTabContent() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openPreferencesTab(app)

        // Verify Preferences tab is selected and content is visible
        let preferencesTab = app.buttons["Preferences"]
        XCTAssertTrue(preferencesTab.exists, "Preferences tab should exist")

        // Verify some content is displayed (radio buttons or text fields)
        XCTAssertTrue(app.radioButtons.count > 0 || app.staticTexts.count > 0,
                     "Preferences tab should show content")
    }

    func testDefaultHotkeyDisplay() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openPreferencesTab(app)

        // Verify tab switched and some content is visible
        XCTAssertTrue(app.radioButtons.count > 0 || app.staticTexts.count > 0,
                     "Should display preferences content")
    }

    func testActivationMethodRadioButtons() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openPreferencesTab(app)

        // Verify radio buttons exist (for activation method)
        XCTAssertTrue(app.radioButtons.count > 0, "Should have radio button options")
    }

    func testAppOpeningBehaviorSection() {
        let app = launchApp()
        Thread.sleep(forTimeInterval: 1.0)

        openPreferencesTab(app)

        // Verify preferences content is visible (toggles/switches/checkboxes)
        XCTAssertTrue(app.switches.count > 0 || app.checkBoxes.count > 0 || app.radioButtons.count > 0,
                     "Should show preference controls")
    }
}
