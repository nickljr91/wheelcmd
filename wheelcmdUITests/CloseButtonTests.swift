//
//  CloseButtonTests.swift
//  wheelcmdUITests
//
//  Created by Long nguyen on 21/1/26.
//

import XCTest

final class CloseButtonTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
    }

    @MainActor
    func testCloseButtonDismissesMenu() throws {
        // Launch the application with clean state
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        
        // Wait a moment for the app to fully launch
        Thread.sleep(forTimeInterval: 1.0)
        
        // Trigger the wheelcmd menu with keyboard shortcut: Shift + Z
        app.typeKey("z", modifierFlags: .shift)
        
        // Wait for the menu to appear
        Thread.sleep(forTimeInterval: 0.5)
        
        // The radial menu appears as a dialog
        let dialog = app.dialogs.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 2), "wheelcmd radial menu dialog should appear")
        
        // Find the close button in the center
        let closeButton = dialog.buttons["Close menu"]
        XCTAssertTrue(closeButton.exists, "Close button should exist in the center of the menu")
        
        print("About to click close button...")
        
        // Click the close button
        closeButton.click()
        
        print("Clicked close button, waiting for dismissal...")
        
        // Wait for the menu to dismiss (animation takes 0.2s)
        Thread.sleep(forTimeInterval: 1.0)
        
        // Check if menu buttons are no longer visible - better indicator than dialog existence
        // The close button itself and menu slice buttons should disappear
        let remainingButtons = dialog.buttons.count
        print("Remaining buttons after close: \(remainingButtons)")
        
        // Get first menu slice to check if it's gone
        let firstSliceAfterClose = dialog.buttons.matching(NSPredicate(format: "label != 'Close menu'")).element(boundBy: 0)
        let firstSliceExists = firstSliceAfterClose.exists
        print("First menu slice still exists: \(firstSliceExists)")
        
        XCTAssertEqual(remainingButtons, 0, "All buttons should be gone after clicking close")
        XCTAssertFalse(firstSliceExists, "Menu slices should not exist after close")
        
        print("\n✓ Successfully verified close button dismisses the menu!")
    }
}
