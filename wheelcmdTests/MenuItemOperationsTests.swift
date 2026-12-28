//
//  MenuItemOperationsTests.swift
//  wheelcmdTests
//
//  Tests for pure array operations on menu items
//

import XCTest
@testable import wheelcmd

final class MenuItemOperationsTests: XCTestCase {

    // Helper to create test menu items
    func createTestItems() -> [MenuItemConfig] {
        let item1 = MenuItemConfig(id: UUID(), label: "Item 1", icon: "icon1", actionType: .custom(""), order: 0)
        let item2 = MenuItemConfig(id: UUID(), label: "Item 2", icon: "icon2", actionType: .custom(""), order: 1)
        let item3 = MenuItemConfig(id: UUID(), label: "Item 3", icon: "icon3", actionType: .custom(""), order: 2)
        return [item1, item2, item3]
    }

    func createItemWithSubItems() -> MenuItemConfig {
        let subItem1 = MenuItemConfig(label: "Sub 1", icon: "sub1", actionType: .custom("action1"))
        let subItem2 = MenuItemConfig(label: "Sub 2", icon: "sub2", actionType: .custom("action2"))
        return MenuItemConfig(label: "Parent", icon: "folder", actionType: .custom(""), subItems: [subItem1, subItem2], order: 0)
    }

    override func setUp() {
        super.setUp()
        isTestMode = true
    }

    override func tearDown() {
        isTestMode = false
        super.tearDown()
    }

    // MARK: - Delete Operations

    func testDeleteItem() {
        var items = createTestItems()
        let idToDelete = items[1].id

        MenuItemOperations.deleteItem(id: idToDelete, from: &items)

        XCTAssertEqual(items.count, 2, "Should have 2 items after deletion")
        XCTAssertFalse(items.contains { $0.id == idToDelete }, "Deleted item should not exist")
    }

    func testDeleteSubItem() {
        let parentItem = createItemWithSubItems()
        var items = [parentItem]
        let subItemId = parentItem.subItems[0].id

        MenuItemOperations.deleteSubItem(parentId: parentItem.id, subItemId: subItemId, from: &items)

        XCTAssertEqual(items[0].subItems.count, 1, "Should have 1 sub-item after deletion")
        XCTAssertFalse(items[0].subItems.contains { $0.id == subItemId }, "Deleted sub-item should not exist")
    }

    // MARK: - Move Operations

    func testMoveItemUp() {
        var items = createTestItems()
        let item2Id = items[1].id
        let originalOrder1 = items[0].order
        let originalOrder2 = items[1].order

        MenuItemOperations.moveItemUp(id: item2Id, in: &items)

        let item2 = items.first { $0.id == item2Id }!
        XCTAssertEqual(item2.order, originalOrder1, "Item 2 should now have Item 1's original order")
        XCTAssertEqual(items[0].order, originalOrder2, "Item 1 should now have Item 2's original order")
    }

    func testMoveItemDown() {
        var items = createTestItems()
        let item2Id = items[1].id
        let originalOrder2 = items[1].order
        let originalOrder3 = items[2].order

        MenuItemOperations.moveItemDown(id: item2Id, in: &items)

        let item2 = items.first { $0.id == item2Id }!
        XCTAssertEqual(item2.order, originalOrder3, "Item 2 should now have Item 3's original order")
        XCTAssertEqual(items[2].order, originalOrder2, "Item 3 should now have Item 2's original order")
    }

    func testReorderItems() {
        var items = createTestItems()
        let sourceIndexSet = IndexSet(integer: 0)
        let destination = 2

        MenuItemOperations.reorderItems(from: sourceIndexSet, to: destination, in: &items)

        // After moving item at index 0 to index 2, the order values should be updated
        // The original item 1 should now be at the end
        let sortedItems = items.sorted(by: { $0.order < $1.order })
        XCTAssertEqual(sortedItems.count, 3, "Should still have 3 items")
        // Verify order sequence is correct
        XCTAssertEqual(sortedItems[0].order, 0, "First item should have order 0")
        XCTAssertEqual(sortedItems[1].order, 1, "Second item should have order 1")
        XCTAssertEqual(sortedItems[2].order, 2, "Third item should have order 2")
    }

    func testMoveSubItemUp() {
        let parentItem = createItemWithSubItems()
        var items = [parentItem]
        let subItem2Id = parentItem.subItems[1].id

        MenuItemOperations.moveSubItem(parentId: parentItem.id, subItemId: subItem2Id, moveUp: true, in: &items)

        XCTAssertEqual(items[0].subItems[0].id, subItem2Id, "Sub item 2 should now be first")
    }

    func testMoveSubItemDown() {
        let parentItem = createItemWithSubItems()
        var items = [parentItem]
        let subItem1Id = parentItem.subItems[0].id

        MenuItemOperations.moveSubItem(parentId: parentItem.id, subItemId: subItem1Id, moveUp: false, in: &items)

        XCTAssertEqual(items[0].subItems[1].id, subItem1Id, "Sub item 1 should now be second")
    }

    // MARK: - Move to/from Sub-Menu Operations

    func testMoveItemToSubMenu_EmptyParent() {
        var items = createTestItems()
        let parentId = items[0].id
        let itemId = items[2].id

        let success = MenuItemOperations.moveItemToSubMenu(itemId: itemId, parentId: parentId, in: &items)

        XCTAssertTrue(success, "Should succeed")
        XCTAssertFalse(items.contains { $0.id == itemId }, "Item should no longer be a main item")
        XCTAssertTrue(items[0].subItems.contains { $0.id == itemId }, "Item should be in parent's sub-items")
    }

    func testMoveItemToSubMenu_ParentWithManySubItems() {
        var items = createTestItems()
        let parentId = items[0].id
        let itemId = items[2].id

        // Add 3 sub-items to parent
        items[0].subItems = [
            MenuItemConfig(label: "Sub 1", icon: "sub1"),
            MenuItemConfig(label: "Sub 2", icon: "sub2"),
            MenuItemConfig(label: "Sub 3", icon: "sub3")
        ]

        let success = MenuItemOperations.moveItemToSubMenu(itemId: itemId, parentId: parentId, in: &items)

        XCTAssertTrue(success, "There is no item limit")
        XCTAssertFalse(items.contains { $0.id == itemId }, "Item should no longer be a main item")
        XCTAssertEqual(items[0].subItems.count, 4, "Parent should now have 4 sub-items")
    }

    func testPromoteSubItemToMain_FewItems() {
        let parentItem = createItemWithSubItems()
        // Create 2 main items
        var items = [
            parentItem,
            MenuItemConfig(label: "Item 2", icon: "icon2", order: 1)
        ]

        let subItemId = parentItem.subItems[0].id

        let success = MenuItemOperations.promoteSubItemToMain(subItemId: subItemId, fromParentId: parentItem.id, in: &items)

        XCTAssertTrue(success, "Should succeed")
        XCTAssertEqual(items.count, 3, "Should now have 3 main items")
        XCTAssertTrue(items.contains { $0.id == subItemId }, "Sub-item should now be a main item")
        XCTAssertEqual(items[0].subItems.count, 1, "Parent should now have 1 sub-item")
    }

    func testPromoteSubItemToMain_ManyItems() {
        let parentItem = createItemWithSubItems()
        // Create 5 main items
        var items = [
            parentItem,
            MenuItemConfig(label: "Item 2", icon: "icon2", order: 1),
            MenuItemConfig(label: "Item 3", icon: "icon3", order: 2),
            MenuItemConfig(label: "Item 4", icon: "icon4", order: 3),
            MenuItemConfig(label: "Item 5", icon: "icon5", order: 4)
        ]

        let subItemId = parentItem.subItems[0].id

        let success = MenuItemOperations.promoteSubItemToMain(subItemId: subItemId, fromParentId: parentItem.id, in: &items)

        XCTAssertTrue(success, "There is no item limit")
        XCTAssertEqual(items.count, 6, "Should now have 6 main items")
        XCTAssertTrue(items.contains { $0.id == subItemId }, "Sub-item should now be a main item")
    }

    // MARK: - Helper Methods

    func testGetAvailableParents_IncludesParentsWithManySubItems() {
        var items = createTestItems()
        // Item 1 has 3 sub-items
        items[0].subItems = [
            MenuItemConfig(label: "Sub 1", icon: "sub1"),
            MenuItemConfig(label: "Sub 2", icon: "sub2"),
            MenuItemConfig(label: "Sub 3", icon: "sub3")
        ]
        // Item 2 has 1 sub-item
        items[1].subItems = [
            MenuItemConfig(label: "Sub A", icon: "subA")
        ]

        let itemId = items[2].id
        let availableParents = MenuItemOperations.getAvailableParents(excluding: itemId, from: items)

        XCTAssertTrue(availableParents.contains { $0.id == items[0].id }, "Item 1 should be included")
        XCTAssertTrue(availableParents.contains { $0.id == items[1].id }, "Item 2 should be included")
        XCTAssertFalse(availableParents.contains { $0.id == itemId }, "Item itself should still be excluded")
    }

    func testGetAvailableParents_ExcludesSelf() {
        let items = createTestItems()
        let itemId = items[1].id

        let availableParents = MenuItemOperations.getAvailableParents(excluding: itemId, from: items)

        XCTAssertFalse(availableParents.contains { $0.id == itemId }, "Item should not include itself as available parent")
    }
}
