//
//  NestedMenuTests.swift
//  wheelcmdUITests
//
//  Tests for nested/sub-menu rendering
//

import XCTest

final class NestedMenuTests: XCTestCase {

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

    private func openSettings(_ app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2.0)
    }

    // MARK: - Nested Menu Tests

    func testNestedConfig_ParentItemsInConfigTable() {
        let app = launchWithConfig(TestFixtures.nestedMenuConfig)

        openSettings(app)

        // Verify parent item labels are visible
        let developmentLabel = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Development"))
        let browsersLabel = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Browsers"))

        XCTAssertTrue(developmentLabel.count > 0, "Should display 'Development' parent item")
        XCTAssertTrue(browsersLabel.count > 0, "Should display 'Browsers' parent item")
    }

    func testNestedConfig_SubItemsInConfigTable() {
        let app = launchWithConfig(TestFixtures.nestedMenuConfig)

        openSettings(app)

        // Verify sub-item labels are visible
        let subItemLabels = ["Xcode", "VS Code", "Safari", "Chrome"]
        var foundSubItems = 0

        for label in subItemLabels {
            let element = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", label))
            if element.count > 0 {
                foundSubItems += 1
            }
        }

        XCTAssertGreaterThanOrEqual(foundSubItems, 2, "Should display at least 2 sub-items")
    }

    func testNestedConfig_RadialMenuShowsParentItems() {
        let app = launchWithConfig(TestFixtures.nestedMenuConfig)

        // Open radial menu
        app.typeKey("z", modifierFlags: .shift)
        Thread.sleep(forTimeInterval: 0.5)

        let dialog = app.dialogs.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 2), "Radial menu should open")

        // Verify parent items appear as slices
        let developmentButton = dialog.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Development"))
        let browsersButton = dialog.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Browsers"))

        XCTAssertTrue(developmentButton.count > 0 || browsersButton.count > 0,
                     "Should display at least one parent item button in radial menu")
    }
}
