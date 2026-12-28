//
//  wheelcmdUITests.swift
//  wheelcmdUITests
//
//  Created by Long nguyen on 21/1/26.
//

import XCTest

final class wheelcmdUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testExample() throws {
        // UI tests must launch the application that they test.
        let app = XCUIApplication()
        app.launch()

        // Use XCTAssert and related functions to verify your tests produce the correct results.
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
    
    @MainActor
    func testMoveItemPopoverCornerRadius() throws {
        // Test Case: Verify move item popover has minimal/no corner radius
        
        print("📝 Using test fixture: basicThreeItemConfig")
        
        // Step 1: Launch the application with test config in environment
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launchEnvironment = [
            "TEST_CONFIG_JSON": TestFixtures.basicThreeItemConfig
        ]
        app.launch()
        
        // Wait for app to fully launch
        Thread.sleep(forTimeInterval: 1.0)
        
        // Step 2: Open Configuration Panel using Command+, shortcut
        app.typeKey(",", modifierFlags: .command)
        
        // Wait for preferences window to open
        Thread.sleep(forTimeInterval: 2.0)
        
        let configWindow = app.windows.firstMatch
        XCTAssertTrue(configWindow.exists, "Configuration window should exist")
        
        // Step 3: Validate ONLY 3 items from test config
        print("📊 Validating test configuration...")
        
        Thread.sleep(forTimeInterval: 1.0)
        
        // First, let's count ALL items in the configuration window
        let allDescendants = configWindow.descendants(matching: .any)
        var allItemLabels: Set<String> = []
        
        for i in 0..<allDescendants.count {
            let element = allDescendants.element(boundBy: i)
            let label = element.label
            
            // Look for items that appear to be menu items (not UI chrome)
            if !label.isEmpty && 
               !label.contains("Action Type") && 
               !label.contains("Configuration") &&
               !label.contains("Item") &&
               !label.contains("Column") &&
               !label.contains("icon") &&
               label.count > 2 &&
               label != "Global" &&
               label != "Edit" &&
               label != "Add" &&
               label != "Remove" &&
               label != "Import" &&
               label != "Export" &&
               label != "Save Changes" &&
               label != "Drag" &&
               label != "Preview" {
                allItemLabels.insert(label)
            }
        }
        
        print("   📋 ALL items found in UI: \(allItemLabels.sorted())")
        print("   📊 Total items count: \(allItemLabels.count)")
        
        // Expected items from test config - EXACTLY 3 items
        let expectedItems = ["Shortcuts", "Safari", "viatick"]
        var validatedItems: [String] = []
        
        // Search for each expected item
        for expectedItem in expectedItems {
            if configWindow.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", expectedItem)).firstMatch.exists {
                validatedItems.append(expectedItem)
                print("   ✅ Found '\(expectedItem)'")
            } else {
                print("   ❌ NOT FOUND: '\(expectedItem)'")
            }
        }
        
        print("📊 Validation: Found \(validatedItems.count) out of \(expectedItems.count) expected items")
        
        XCTAssertEqual(validatedItems.count, expectedItems.count, 
                      "Should find all \(expectedItems.count) expected menu items")
        
        // Note: We find extra UI elements (arrows, icons, etc.) which is expected
        if allItemLabels.count > expectedItems.count {
            let extraItems = allItemLabels.subtracting(expectedItems.map { $0.lowercased() })
            print("ℹ️  Note: Found \(allItemLabels.count) total UI elements (includes arrows, icons, trash, etc.)")
            print("ℹ️  UI elements: \(extraItems)")
        }
        
        print("✅ Test configuration validated successfully - found all \(validatedItems.count) expected menu items")
        
        // Step 4: Test Move Item Popover Corner Radius
        print("\n🎯 Testing Move Item Popover...")
        
        // Debug: Check what UI elements are available
        print("   🔍 Debugging available UI elements...")
        let tables = configWindow.tables
        print("   📊 Tables count: \(tables.count)")
        
        let scrollViews = configWindow.scrollViews
        print("   📊 ScrollViews count: \(scrollViews.count)")
        
        let outlines = configWindow.outlines
        print("   📊 Outlines count: \(outlines.count)")
        
        // Try to find the table with menu items
        var table: XCUIElement?
        
        if outlines.count > 0 {
            // It's an outline view (hierarchical table)
            table = outlines.firstMatch
            print("   ✅ Found outline view (preferred)")
        } else if tables.count > 0 {
            table = tables.firstMatch
            print("   ✅ Found table")
        } else if scrollViews.count > 0 {
            // Table might be inside a scroll view
            let scrollView = scrollViews.firstMatch
            if scrollView.tables.count > 0 {
                table = scrollView.tables.firstMatch
                print("   ✅ Found table inside scroll view")
            } else if scrollView.outlines.count > 0 {
                table = scrollView.outlines.firstMatch
                print("   ✅ Found outline inside scroll view")
            }
        }
        
        guard let menuTable = table, menuTable.exists else {
            print("   ❌ Could not find menu table/outline")
            XCTFail("Menu items table/list should exist")
            return
        }
        
        print("   ✅ Menu table/outline exists")
        
        // Find a menu item row (let's use "Shortcuts")
        // The outline rows have complex labels like "Shortcuts, Shortcut Command, —"
        let allRows = menuTable.cells
        print("   📊 Outline rows count: \(allRows.count)")
        
        // Print all row labels for debugging
        for i in 0..<allRows.count {
            let row = allRows.element(boundBy: i)
            if row.exists {
                print("   🔍 Row \(i): '\(row.label)'")
            }
        }
        
        // The outline rows themselves may have empty labels
        // Find the staticText element in the entire window containing "Shortcuts"
        let shortcutsText = configWindow.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Shortcuts")).firstMatch
        
        guard shortcutsText.exists else {
            print("   ❌ Could not find Shortcuts element anywhere in window")
            
            // Debug: Print all elements that might match
            print("   🔍 Searching for any Shortcuts-related elements...")
            let allElements = configWindow.descendants(matching: .any)
            for i in 0..<min(allElements.count, 100) {
                let element = allElements.element(boundBy: i)
                if element.label.contains("Shortcuts") || element.value as? String == "Shortcuts" {
                    print("      Found: '\(element.label)' type=\(element.elementType.rawValue)")
                }
            }
            
            XCTFail("Shortcuts item should exist in window")
            return
        }
        
        print("   ✅ Found Shortcuts element: '\(shortcutsText.label)'")
        
        // Click on the element to select the row
        shortcutsText.click()
        Thread.sleep(forTimeInterval: 0.5)
        print("   ✅ Selected 'Shortcuts' item")
        
        // Now find the move button relative to this element
        // The button should be in the same row/area
        let shortcutsFrame = shortcutsText.frame
        print("   📊 Shortcuts position: y=\(shortcutsFrame.minY), x=\(shortcutsFrame.minX)")
        
        // Search for move button in the window (look for arrow.turn icon buttons)
        let allButtons = configWindow.buttons
        print("   📊 Total buttons in window: \(allButtons.count)")
        
        var moveButton: XCUIElement?
        for i in 0..<allButtons.count {
            let button = allButtons.element(boundBy: i)
            if button.exists {
                let buttonLabel = button.label
                let buttonFrame = button.frame
                
                // If button is on approximately same horizontal line as Shortcuts text
                let verticalDistance = abs(buttonFrame.minY - shortcutsFrame.minY)
                if verticalDistance < 30 {
                    print("   🔍 Button near Shortcuts (Δy=\(verticalDistance)): '\(buttonLabel)'")
                    
                    if buttonLabel.contains("arrow.turn") || buttonLabel == "arrow.turn.down.right" {
                        moveButton = button
                        print("   ✅ Found move button by position!")
                        break
                    }
                }
            }
        }
        
        guard let foundMoveButton = moveButton, foundMoveButton.exists else {
            print("   ❌ Could not find move button")
            XCTFail("Move button should exist near Shortcuts item")
            return
        }
        
        // Click the move button to show popover
        print("   🎯 Clicking move button...")
        foundMoveButton.click()
        Thread.sleep(forTimeInterval: 1.0)
        print("   ✅ Clicked move button")
        
        // Step 5: Verify popover appeared
        print("\n📋 Checking for popover...")
        
        // Popovers in macOS XCUITest can appear as:
        // 1. A sheet/dialog
        // 2. A window with specific characteristics
        // 3. Part of the main window hierarchy
        
        let popovers = app.popovers
        print("   📊 Popovers count: \(popovers.count)")
        
        let sheets = app.sheets
        print("   📊 Sheets count: \(sheets.count)")
        
        let dialogs = app.dialogs
        print("   📊 Dialogs count: \(dialogs.count)")
        
        // Check if popover content is visible
        let moveToSubmenuText = configWindow.staticTexts["Move to sub-menu of:"]
        let noParentsText = configWindow.staticTexts["No available parent items"]
        
        let popoverVisible = moveToSubmenuText.exists || noParentsText.exists
        
        if popoverVisible {
            print("   ✅ Popover content is visible")
            
            if moveToSubmenuText.exists {
                print("   📝 Popover shows: 'Move to sub-menu of:'")
            }
            if noParentsText.exists {
                print("   📝 Popover shows: 'No available parent items'")
            }
        } else {
            print("   ❌ Popover content not found")
            
            // Debug: Print all visible static texts
            print("\n   🔍 All static texts in window:")
            let allTexts = configWindow.staticTexts
            for i in 0..<min(allTexts.count, 30) {
                let text = allTexts.element(boundBy: i)
                if text.exists {
                    print("      - '\(text.label)'")
                }
            }
        }
        
        XCTAssertTrue(popoverVisible, "Popover should be visible after clicking move button")
        
        // Step 6: Capture screenshot with popover visible
        print("\n📸 Capturing popover screenshot...")
        
        // Take a screenshot of the entire app with popover
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "MoveItemPopover-CornerRadiusValidation"
        attachment.lifetime = .keepAlways
        add(attachment)
        
        print("   ✅ Screenshot attached to test results")
        print("   📊 Screenshot size: \(screenshot.image.size.width) x \(screenshot.image.size.height)")
        
        // Step 7: Verify popover appearance
        print("\n🔍 Verifying popover appearance...")
        
        // The popover should now be visible
        if popovers.count > 0 {
            let popover = popovers.firstMatch
            print("   📊 Popover frame: \(popover.frame)")
            print("   ✅ Popover element detected via XCUITest")
        }
        
        // Note: XCUITest cannot directly inspect NSView corner radius property
        // The corner radius must be verified by:
        // 1. Visual inspection of screenshots
        // 2. Comparing against the implementation (MoveItemPopover in MenuItemRowView.swift)
        // 3. Manual testing
        
        print("\n✅ Move Item Popover test completed")
        print("ℹ️  Visual corner radius verification:")
        print("   - Expected: Rectangle with minimal/no rounding (square corners)")
        print("   - Implemented: .clipShape(Rectangle()) in MoveItemPopover")
        print("   - Manual check: Inspect popover corners in screenshot or live app")
        print("\n📝 To verify corner radius fix:")
        print("   1. Run app manually: open -a wheelcmd")
        print("   2. Open preferences: Cmd+,")
        print("   3. Click move button on any menu item")
        print("   4. Verify popover has square corners (no rounding)")
    }
    
    @MainActor
    func testSliceMenuItemHoverEffect() throws {
        // Launch the application with clean state
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]  // Flag to indicate UI testing mode
        app.launch()
        
        // Wait a moment for the app to fully launch
        Thread.sleep(forTimeInterval: 1.0)
        
        // Trigger the wheelcmd menu with keyboard shortcut: Shift + Z
        app.typeKey("z", modifierFlags: .shift)
        
        // Wait for the menu to appear after the shortcut
        Thread.sleep(forTimeInterval: 0.5)
        
        // The radial menu appears as a dialog
        let dialog = app.dialogs.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 2), "wheelcmd radial menu dialog should appear")
        
        // Find all buttons within the dialog (these should be the menu slices)
        let menuButtons = dialog.buttons
        XCTAssertGreaterThan(menuButtons.count, 1, "Menu should contain at least two slice items for testing transitions")
        
        // Get the first menu slice button
        let firstMenuSlice = menuButtons.element(boundBy: 0)
        XCTAssertTrue(firstMenuSlice.exists, "First menu slice should exist")
        
        // Test 1: Hover over the first menu slice and verify hover effect is shown
        print("\n--- Test 1: Hover first slice ---")
        firstMenuSlice.hover()
        Thread.sleep(forTimeInterval: 0.4)
        
        let firstHoveredValue = firstMenuSlice.value as? String
        print("First slice (\(firstMenuSlice.label)) accessibility value: \(firstHoveredValue ?? "nil")")
        XCTAssertEqual(firstHoveredValue, "hovered", "First slice should show hover effect")
        
        // Test 2: Move to second slice and verify hover transitions correctly
        print("\n--- Test 2: Transition to second slice ---")
        let secondMenuSlice = menuButtons.element(boundBy: 1)
        XCTAssertTrue(secondMenuSlice.exists, "Second menu slice should exist")
        
        // Hover the second slice directly (simulating mouse movement between slices)
        secondMenuSlice.hover()
        Thread.sleep(forTimeInterval: 0.5) // Wait for transition
        
        // Verify second slice is now hovered
        let secondHoveredValue = secondMenuSlice.value as? String
        print("Second slice (\(secondMenuSlice.label)) accessibility value: \(secondHoveredValue ?? "nil")")
        XCTAssertEqual(secondHoveredValue, "hovered", "Second slice should show hover effect when hovered")
        
        // Wait for the first slice's unhover delay to complete
        Thread.sleep(forTimeInterval: 0.4)
        
        // Verify first slice is no longer hovered
        let firstAfterTransition = firstMenuSlice.value as? String
        print("First slice (\(firstMenuSlice.label)) after transition: \(firstAfterTransition ?? "nil")")
        XCTAssertEqual(firstAfterTransition, "not hovered", "First slice should not be hovered when second slice is hovered")
        
        print("\n✓ Successfully verified hover transitions work correctly between slices!")
    }
}
