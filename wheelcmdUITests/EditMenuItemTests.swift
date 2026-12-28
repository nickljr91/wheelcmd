//
//  EditMenuItemTests.swift
//  wheelcmdUITests
//
//  UI tests for the Edit Menu Item sheet (rename/label change flow).
//  Verifies that saving a label change reflects immediately in the configuration table.
//

import XCTest

final class EditMenuItemTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Helpers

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

    /// Taps the edit button for a specific item label and waits for the sheet.
    private func tapEditButton(for itemLabel: String, in app: XCUIApplication) {
        let editButton = app.buttons["Edit \(itemLabel)"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 5),
                      "Edit button for '\(itemLabel)' should exist")
        editButton.click()
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// Clears a text field and types a replacement value.
    private func replaceText(in field: XCUIElement, with newText: String) {
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(newText)
    }

    // MARK: - Edit Main Item Label

    func testEditMainItem_NewLabelAppearsInTable() {
        let app = launchWithConfig(TestFixtures.customShortcutsConfig)
        Thread.sleep(forTimeInterval: 1.0)
        openSettings(app)

        // Open the Edit sheet for "Open Terminal"
        tapEditButton(for: "Open Terminal", in: app)

        // Verify the sheet opened
        let sheetTitle = app.staticTexts["Edit Menu Item"]
        XCTAssertTrue(sheetTitle.waitForExistence(timeout: 3),
                      "Edit Menu Item sheet should appear")

        // Replace the label
        let labelField = app.textFields["Label"]
        XCTAssertTrue(labelField.exists, "Label text field should exist in the edit sheet")
        replaceText(in: labelField, with: "Renamed Terminal")

        // Save
        let saveButton = app.buttons["Save"]
        XCTAssertTrue(saveButton.exists, "Save button should exist")
        XCTAssertTrue(saveButton.isEnabled, "Save button should be enabled with non-empty label")
        saveButton.click()
        Thread.sleep(forTimeInterval: 0.5)

        // Verify the new label appears in the table
        let updatedLabel = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Renamed Terminal"))
        XCTAssertTrue(updatedLabel.count > 0,
                      "New label 'Renamed Terminal' should be visible in the configuration table")
    }

    func testEditMainItem_OldLabelNoLongerAppearsInTable() {
        let app = launchWithConfig(TestFixtures.customShortcutsConfig)
        Thread.sleep(forTimeInterval: 1.0)
        openSettings(app)

        tapEditButton(for: "Open Terminal", in: app)

        let labelField = app.textFields["Label"]
        XCTAssertTrue(labelField.waitForExistence(timeout: 3))
        replaceText(in: labelField, with: "Renamed Terminal")
        app.buttons["Save"].click()
        Thread.sleep(forTimeInterval: 0.5)

        // Old label should be gone
        let oldLabel = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label ==[c] %@", "Open Terminal"))
        XCTAssertEqual(oldLabel.count, 0,
                       "Old label 'Open Terminal' should no longer appear after rename")
    }

    func testEditMainItem_OtherItemsUnaffected() {
        let app = launchWithConfig(TestFixtures.customShortcutsConfig)
        Thread.sleep(forTimeInterval: 1.0)
        openSettings(app)

        tapEditButton(for: "Open Terminal", in: app)

        let labelField = app.textFields["Label"]
        XCTAssertTrue(labelField.waitForExistence(timeout: 3))
        replaceText(in: labelField, with: "Renamed Terminal")
        app.buttons["Save"].click()
        Thread.sleep(forTimeInterval: 0.5)

        // The other two items should still be present
        let screenshotLabel = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Take Screenshot"))
        let lockLabel = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Lock Screen"))

        XCTAssertTrue(screenshotLabel.count > 0, "'Take Screenshot' should remain unchanged")
        XCTAssertTrue(lockLabel.count > 0, "'Lock Screen' should remain unchanged")
    }

    // MARK: - Cancel does not apply changes

    func testEditMainItem_CancelKeepsOriginalLabel() {
        let app = launchWithConfig(TestFixtures.customShortcutsConfig)
        Thread.sleep(forTimeInterval: 1.0)
        openSettings(app)

        tapEditButton(for: "Open Terminal", in: app)

        let labelField = app.textFields["Label"]
        XCTAssertTrue(labelField.waitForExistence(timeout: 3))
        replaceText(in: labelField, with: "Should Not Appear")

        // Cancel instead of Save
        let cancelButton = app.buttons["Cancel"]
        XCTAssertTrue(cancelButton.exists, "Cancel button should exist in the edit sheet")
        cancelButton.click()
        Thread.sleep(forTimeInterval: 0.5)

        // Original label should still be present
        let originalLabel = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Open Terminal"))
        XCTAssertTrue(originalLabel.count > 0,
                      "Original label should remain after Cancel")

        // Changed text must not appear
        let changedLabel = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Should Not Appear"))
        XCTAssertEqual(changedLabel.count, 0,
                       "Cancelled label change must not appear in the table")
    }

    // MARK: - Save disabled with empty label

    func testEditMainItem_SaveDisabledWhenLabelEmpty() {
        let app = launchWithConfig(TestFixtures.customShortcutsConfig)
        Thread.sleep(forTimeInterval: 1.0)
        openSettings(app)

        tapEditButton(for: "Open Terminal", in: app)

        let labelField = app.textFields["Label"]
        XCTAssertTrue(labelField.waitForExistence(timeout: 3))
        // Clear the label entirely
        replaceText(in: labelField, with: "")
        app.typeKey(.delete, modifierFlags: []) // ensure field is empty

        let saveButton = app.buttons["Save"]
        XCTAssertFalse(saveButton.isEnabled,
                       "Save should be disabled when the label field is empty")
    }

    // MARK: - Edit sub-item label

    func testEditSubItem_NewLabelAppearsInTable() {
        let app = launchWithConfig(TestFixtures.nestedMenuConfig)
        Thread.sleep(forTimeInterval: 1.0)
        openSettings(app)

        // "Xcode" is a sub-item of "Development"
        tapEditButton(for: "Xcode", in: app)

        let labelField = app.textFields["Label"]
        XCTAssertTrue(labelField.waitForExistence(timeout: 3),
                      "Label field should appear in sub-item edit sheet")
        replaceText(in: labelField, with: "Renamed Xcode")

        // Click Save directly (same pattern used by main-item tests)
        let saveButton = app.buttons["Save"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 3), "Save button should be present")
        XCTAssertTrue(saveButton.isEnabled, "Save button should be enabled")
        saveButton.click()

        // Wait for the edit sheet to fully dismiss
        XCTAssertTrue(saveButton.waitForNonExistence(timeout: 5), "Edit sheet should dismiss after save")
        Thread.sleep(forTimeInterval: 0.5)

        // macOS NSTableView-backed List may not immediately push accessibility notifications.
        // Close and reopen settings to force a fresh view render from the updated model.
        app.typeKey("w", modifierFlags: .command)  // close settings
        Thread.sleep(forTimeInterval: 0.5)
        openSettings(app)                           // reopen settings

        // Now check that the renamed sub-item label appears in the freshly rendered table
        let updatedLabel = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Renamed Xcode"))
            .firstMatch
        XCTAssertTrue(updatedLabel.waitForExistence(timeout: 5),
                      "Renamed sub-item label should appear in the table")
    }
}
