//
//  MoveItemTests.swift
//  wheelcmdTests
//
//  Tests for moving menu items between menus
//

import XCTest
@testable import wheelcmd

final class MoveItemTests: XCTestCase {

    var configManager: ConfigurationManager!

    // Fixed UUIDs for predictable test items
    let parentAId = UUID()
    let parentBId = UUID()
    let itemCId = UUID()
    let subA1Id = UUID()
    let subA2Id = UUID()
    let subB1Id = UUID()

    override func setUp() {
        super.setUp()

        // Enable test mode to prevent disk writes
        isTestMode = true

        configManager = ConfigurationManager.shared

        // Build test menu items:
        //   Parent A (menu container, 2 sub-items)
        //   Parent B (menu container, 1 sub-item)
        //   Item C   (standalone, no sub-items)
        let subA1 = MenuItemConfig(id: subA1Id, label: "Sub A1", icon: "circle.fill", actionType: .custom("action1"))
        let subA2 = MenuItemConfig(id: subA2Id, label: "Sub A2", icon: "circle.fill", actionType: .custom("action2"))
        let subB1 = MenuItemConfig(id: subB1Id, label: "Sub B1", icon: "circle.fill", actionType: .custom("action3"))

        let parentA = MenuItemConfig(id: parentAId, label: "Parent A", icon: "folder.fill", actionType: .custom(""), subItems: [subA1, subA2], order: 0)
        let parentB = MenuItemConfig(id: parentBId, label: "Parent B", icon: "folder.fill", actionType: .custom(""), subItems: [subB1], order: 1)
        let itemC = MenuItemConfig(id: itemCId, label: "Item C", icon: "star.fill", actionType: .custom(""), order: 2)

        configManager.menuItems = [parentA, parentB, itemC]
    }

    override func tearDown() {
        // Disable test mode
        isTestMode = false
        super.tearDown()
    }

    // MARK: - Group A: moveItemToSubMenu

    func test_moveItemToSubMenu_parentWithOneSubItem() {
        // Parent B has 1 sub-item
        configManager.moveItemToSubMenu(itemId: itemCId, parentId: parentBId)

        // Item C should no longer be a main item
        XCTAssertFalse(configManager.menuItems.contains { $0.id == itemCId },
                        "Item C should have been moved out of main menu")
        // Parent B should now have 2 sub-items
        let parentB = configManager.menuItems.first { $0.id == parentBId }
        XCTAssertEqual(parentB?.subItems.count, 2, "Parent B should now have 2 sub-items")
    }

    func test_moveItemToSubMenu_parentWithTwoSubItems() {
        // Parent A has 2 sub-items
        configManager.moveItemToSubMenu(itemId: itemCId, parentId: parentAId)

        // Item C should have been moved
        XCTAssertFalse(configManager.menuItems.contains { $0.id == itemCId },
                        "Item C should have been moved into Parent A")
        let parentA = configManager.menuItems.first { $0.id == parentAId }
        XCTAssertEqual(parentA?.subItems.count, 3, "Parent A should now have 3 sub-items")
    }

    // MARK: - Group B: moveSubItemToOtherParent

    func test_moveSubItemToOtherParent_destWithOneSubItem() {
        // Move Sub A1 from Parent A to Parent B (which has 1 sub-item)
        configManager.moveSubItemToOtherParent(subItemId: subA1Id, fromParentId: parentAId, toParentId: parentBId)

        // Sub A1 should now be under Parent B
        let parentB = configManager.menuItems.first { $0.id == parentBId }
        XCTAssertTrue(parentB?.subItems.contains { $0.id == subA1Id } == true,
                       "Sub A1 should have been moved to Parent B")
        XCTAssertEqual(parentB?.subItems.count, 2, "Parent B should now have 2 sub-items")
        // Parent A should now have 1 sub-item
        let parentA = configManager.menuItems.first { $0.id == parentAId }
        XCTAssertEqual(parentA?.subItems.count, 1, "Parent A should now have 1 sub-item")
    }

    func test_moveSubItemToOtherParent_destWithTwoSubItems() {
        // Move Sub B1 from Parent B to Parent A
        configManager.moveSubItemToOtherParent(subItemId: subB1Id, fromParentId: parentBId, toParentId: parentAId)

        let parentA = configManager.menuItems.first { $0.id == parentAId }
        XCTAssertEqual(parentA?.subItems.count, 3, "Parent A should now have 3 sub-items")
        let parentB = configManager.menuItems.first { $0.id == parentBId }
        XCTAssertEqual(parentB?.subItems.count, 0, "Parent B should now have 0 sub-items")
    }

    // MARK: - Group C: getAvailableParents

    func test_getAvailableParents_includesAllParents() {
        let parents = configManager.getAvailableParents(excluding: itemCId)

        XCTAssertTrue(parents.contains { $0.id == parentAId },
                       "Parent A should be included")
        XCTAssertTrue(parents.contains { $0.id == parentBId },
                       "Parent B should be included")
    }

}
