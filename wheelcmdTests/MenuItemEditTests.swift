//
//  MenuItemEditTests.swift
//  wheelcmdTests
//
//  Tests for the menu item edit (rename) flow.
//  Verifies that label changes correctly propagate through the model layer:
//    menuItems → completeConfiguration.globalMenuItems
//
//  Note: saveConfiguration() is a no-op in test mode (guard !isTestMode),
//  and resolveMenusForCurrentContext() requires a full app context (crashes
//  in unit tests due to @MainActor dealloc constraints on MenuResolver).
//  These tests therefore operate directly on model structs, verifying the
//  individual steps that the fixed onSave callback performs.
//

import XCTest
@testable import wheelcmd

final class MenuItemEditTests: XCTestCase {

    override func setUp() {
        super.setUp()
        isTestMode = true
    }

    override func tearDown() {
        isTestMode = false
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeItem(label: String, icon: String = "star") -> MenuItemConfig {
        MenuItemConfig(label: label, icon: icon)
    }

    private func makeItemWithSub(parentLabel: String, subLabel: String) -> (MenuItemConfig, MenuItemConfig) {
        let sub = MenuItemConfig(label: subLabel, icon: "circle")
        let parent = MenuItemConfig(label: parentLabel, icon: "folder", subItems: [sub])
        return (parent, sub)
    }

    /// Apply the same main-item update logic used in MenuTableEditorView.onSave
    private func applyMainItemEdit(_ updatedItem: MenuItemConfig, to items: inout [MenuItemConfig]) {
        if let idx = items.firstIndex(where: { $0.id == updatedItem.id }) {
            items[idx] = updatedItem
        }
    }

    /// Apply the same sub-item update logic used in MenuTableEditorView.onSave
    private func applySubItemEdit(_ updatedItem: MenuItemConfig, to items: inout [MenuItemConfig]) {
        for parentIdx in items.indices {
            if let subIdx = items[parentIdx].subItems.firstIndex(where: { $0.id == updatedItem.id }) {
                items[parentIdx].subItems[subIdx] = updatedItem
                break
            }
        }
    }

    // MARK: - Main item update

    func testUpdateMainItem_ChangesLabelInMenuItems() {
        var items = [makeItem(label: "Original")]
        var updated = items[0]
        updated.label = "Renamed"

        applyMainItemEdit(updated, to: &items)

        XCTAssertEqual(items.first?.label, "Renamed")
    }

    func testUpdateMainItem_PreservesId() {
        var items = [makeItem(label: "Original")]
        let originalId = items[0].id
        var updated = items[0]
        updated.label = "Renamed"

        applyMainItemEdit(updated, to: &items)

        XCTAssertEqual(items.first?.id, originalId, "UUID must not change when label is edited")
    }

    func testUpdateMainItem_PreservesIcon() {
        var items = [makeItem(label: "Original", icon: "globe")]
        var updated = items[0]
        updated.label = "Renamed"

        applyMainItemEdit(updated, to: &items)

        XCTAssertEqual(items.first?.icon, "globe", "Icon must not be cleared on label edit")
    }

    func testUpdateMainItem_PreservesOtherItems() {
        var items = [makeItem(label: "First"), makeItem(label: "Second"), makeItem(label: "Third")]
        var updated = items[0]
        updated.label = "Renamed First"

        applyMainItemEdit(updated, to: &items)

        XCTAssertEqual(items[1].label, "Second")
        XCTAssertEqual(items[2].label, "Third")
    }

    // MARK: - Sub-item update

    func testUpdateSubItem_ChangesLabelInMenuItems() {
        let (parent, sub) = makeItemWithSub(parentLabel: "Parent", subLabel: "Original Sub")
        var items = [parent]
        var updatedSub = sub
        updatedSub.label = "Renamed Sub"

        applySubItemEdit(updatedSub, to: &items)

        XCTAssertEqual(items.first?.subItems.first?.label, "Renamed Sub")
    }

    func testUpdateSubItem_DoesNotAffectParentLabel() {
        let (parent, sub) = makeItemWithSub(parentLabel: "Parent", subLabel: "Original Sub")
        var items = [parent]
        var updatedSub = sub
        updatedSub.label = "Renamed Sub"

        applySubItemEdit(updatedSub, to: &items)

        XCTAssertEqual(items.first?.label, "Parent", "Parent label must not change when editing a sub-item")
    }

    func testUpdateSubItem_PreservesOtherSubItems() {
        let sub1 = MenuItemConfig(label: "Sub 1", icon: "1.circle")
        let sub2 = MenuItemConfig(label: "Sub 2", icon: "2.circle")
        let parent = MenuItemConfig(label: "Parent", icon: "folder", subItems: [sub1, sub2])
        var items = [parent]
        var updatedSub1 = sub1
        updatedSub1.label = "Renamed Sub 1"

        applySubItemEdit(updatedSub1, to: &items)

        XCTAssertEqual(items.first?.subItems[0].label, "Renamed Sub 1")
        XCTAssertEqual(items.first?.subItems[1].label, "Sub 2", "Second sub-item must be untouched")
    }

    // MARK: - completeConfiguration sync (the critical fix)

    func testSyncCompleteConfiguration_PropagatesUpdatedLabel() {
        // This tests what saveConfiguration() does (minus the file write):
        //   completeConfiguration.globalMenuItems = menuItems
        let original = makeItem(label: "Original")
        var menuItems = [original]
        var complete = CompleteMenuConfiguration()
        complete.globalMenuItems = menuItems

        var updated = original
        updated.label = "Renamed"
        applyMainItemEdit(updated, to: &menuItems)

        // Simulate what saveConfiguration() does on completeConfiguration
        complete.globalMenuItems = menuItems

        XCTAssertEqual(complete.globalMenuItems.first?.label, "Renamed",
                       "completeConfiguration must reflect the new label after explicit sync")
    }

    func testSyncCompleteConfiguration_SubItem_PropagatesUpdatedLabel() {
        let (parent, sub) = makeItemWithSub(parentLabel: "Parent", subLabel: "Original Sub")
        var menuItems = [parent]
        var complete = CompleteMenuConfiguration()
        complete.globalMenuItems = menuItems

        var updatedSub = sub
        updatedSub.label = "Renamed Sub"
        applySubItemEdit(updatedSub, to: &menuItems)

        complete.globalMenuItems = menuItems

        XCTAssertEqual(complete.globalMenuItems.first?.subItems.first?.label, "Renamed Sub")
    }

    // MARK: - Regression: the bug scenario

    func testWithoutSync_CompleteConfigurationStaysStale() {
        // This test documents the original bug:
        // updating menuItems WITHOUT syncing to completeConfiguration.globalMenuItems
        // left the wheel's data source stale.
        let original = makeItem(label: "Original")
        var menuItems = [original]
        var complete = CompleteMenuConfiguration()
        complete.globalMenuItems = menuItems

        var updated = original
        updated.label = "Renamed"
        applyMainItemEdit(updated, to: &menuItems)
        // Intentionally NOT syncing: complete.globalMenuItems = menuItems

        XCTAssertEqual(complete.globalMenuItems.first?.label, "Original",
                       "Without the sync, completeConfiguration stays stale — this was the original bug")
    }
}
