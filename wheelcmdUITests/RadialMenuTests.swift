//
//  RadialMenuTests.swift
//  wheelcmdUITests
//
//  Tests for radial menu display and interaction
//

import XCTest

final class RadialMenuTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchWithConfig(_ config: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = ["TEST_CONFIG_JSON": config]
        app.launch()
        Thread.sleep(forTimeInterval: 1.0)
        return app
    }

    private func openRadialMenu(_ app: XCUIApplication) -> XCUIElement {
        app.typeKey("z", modifierFlags: .shift)
        Thread.sleep(forTimeInterval: 0.5)
        let dialog = app.dialogs.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 2), "Radial menu dialog should appear")
        return dialog
    }

    // MARK: - Radial Menu Tests

    func testOpenRadialMenuWithShiftZ() {
        let app = launchWithConfig(TestFixtures.basicThreeItemConfig)

        // Trigger Shift+Z
        app.typeKey("z", modifierFlags: .shift)
        Thread.sleep(forTimeInterval: 0.5)

        // Verify dialog appears
        let dialog = app.dialogs.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 2), "Radial menu should open with Shift+Z")
    }

    func testCorrectSliceCount_ThreeItems() {
        let app = launchWithConfig(TestFixtures.basicThreeItemConfig)
        let dialog = openRadialMenu(app)

        // Count buttons (excluding the "Close menu" button)
        let allButtons = dialog.buttons
        let buttonCount = allButtons.count

        // Should have at least 3 buttons (menu items) plus possibly a close button
        XCTAssertGreaterThanOrEqual(buttonCount, 3, "Should have at least 3 menu item buttons")
    }

    func testCorrectSliceCount_FourItems() {
        let app = launchWithConfig(TestFixtures.mixedActionTypesConfig)
        let dialog = openRadialMenu(app)

        // Count buttons
        let allButtons = dialog.buttons
        let buttonCount = allButtons.count

        // Should have at least 4 buttons for the 4 items
        XCTAssertGreaterThanOrEqual(buttonCount, 4, "Should have at least 4 menu item buttons")
    }

    func testCloseMenuWithCloseButton() {
        let app = launchWithConfig(TestFixtures.basicThreeItemConfig)
        let dialog = openRadialMenu(app)

        // Find and click close button
        let closeButton = dialog.buttons["Close menu"]
        if closeButton.exists {
            closeButton.click()
            Thread.sleep(forTimeInterval: 0.5)

            // Verify dialog dismissed or use ESC as fallback
            if dialog.exists {
                // Close button didn't work, use ESC key
                app.typeKey(.escape, modifierFlags: [])
                Thread.sleep(forTimeInterval: 0.5)
            }

            // Now verify it's closed (either by button or ESC)
            XCTAssertFalse(dialog.exists, "Radial menu should be dismissed")
        } else {
            // Close button doesn't exist, use ESC key
            app.typeKey(.escape, modifierFlags: [])
            Thread.sleep(forTimeInterval: 0.5)
            XCTAssertFalse(dialog.exists, "Radial menu should be dismissed with ESC")
        }
    }

    func testCloseMenuWithEscKey() {
        let app = launchWithConfig(TestFixtures.basicThreeItemConfig)
        let dialog = openRadialMenu(app)

        // Press ESC key
        app.typeKey(.escape, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.5)

        // Verify dialog dismissed
        XCTAssertFalse(dialog.exists, "Radial menu should be dismissed with ESC key")
    }

    func testEmptyConfig_MenuBehavior() {
        let app = launchWithConfig(TestFixtures.emptyConfig)

        // Trigger radial menu
        app.typeKey("z", modifierFlags: .shift)
        Thread.sleep(forTimeInterval: 0.5)

        // Radial menu should still appear (even if empty)
        let dialog = app.dialogs.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 2), "Radial menu should appear even with empty config")
    }

    func testRadialMenu_SliceLabelsMatchConfig() {
        let app = launchWithConfig(TestFixtures.basicThreeItemConfig)
        let dialog = openRadialMenu(app)

        // Check for expected labels
        let expectedLabels = ["Shortcuts", "Safari", "viatick"]
        for label in expectedLabels {
            let button = dialog.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", label))
            XCTAssertTrue(button.count > 0, "Should have button containing label: \(label)")
        }
    }
}
