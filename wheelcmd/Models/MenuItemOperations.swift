//
//  MenuItemOperations.swift
//  wheelcmd
//
//  Centralized pure array operations for menu items.
//  No persistence, no toasts, no side effects - just array manipulation.
//

import Foundation
import SwiftUI

/// Pure static methods for manipulating menu item arrays
/// These functions operate on `inout [MenuItemConfig]` to perform array operations
/// without any persistence, toast notifications, or singleton dependencies
struct MenuItemOperations {

    // MARK: - Delete Operations

    /// Deletes a main menu item by ID
    /// - Parameters:
    ///   - id: The ID of the item to delete
    ///   - items: The menu items array to modify
    static func deleteItem(id: UUID, from items: inout [MenuItemConfig]) {
        items.removeAll { $0.id == id }
    }

    /// Deletes a sub-item from a parent menu item
    /// - Parameters:
    ///   - parentId: The ID of the parent item
    ///   - subItemId: The ID of the sub-item to delete
    ///   - items: The menu items array to modify
    static func deleteSubItem(parentId: UUID, subItemId: UUID, from items: inout [MenuItemConfig]) {
        guard let parentIndex = items.firstIndex(where: { $0.id == parentId }) else { return }
        items[parentIndex].subItems.removeAll { $0.id == subItemId }
    }

    // MARK: - Move Operations (Up/Down)

    /// Moves a main menu item up one position
    /// - Parameters:
    ///   - id: The ID of the item to move
    ///   - items: The menu items array to modify
    static func moveItemUp(id: UUID, in items: inout [MenuItemConfig]) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              index > 0 else { return }

        // Swap order values
        let temp = items[index].order
        items[index].order = items[index - 1].order
        items[index - 1].order = temp
    }

    /// Moves a main menu item down one position
    /// - Parameters:
    ///   - id: The ID of the item to move
    ///   - items: The menu items array to modify
    static func moveItemDown(id: UUID, in items: inout [MenuItemConfig]) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              index < items.count - 1 else { return }

        // Swap order values
        let temp = items[index].order
        items[index].order = items[index + 1].order
        items[index + 1].order = temp
    }

    /// Reorders items via drag-and-drop (using IndexSet)
    /// - Parameters:
    ///   - source: The source indices being moved
    ///   - destination: The destination index
    ///   - items: The menu items array to modify
    static func reorderItems(from source: IndexSet, to destination: Int, in items: inout [MenuItemConfig]) {
        // Get sorted items to work with the correct indices
        var sortedItems = items.sorted(by: { $0.order < $1.order })

        // Perform the move
        sortedItems.move(fromOffsets: source, toOffset: destination)

        // Update order property for all items based on new positions
        for (index, item) in sortedItems.enumerated() {
            if let itemIndex = items.firstIndex(where: { $0.id == item.id }) {
                items[itemIndex].order = index
            }
        }
    }

    /// Moves a sub-item up or down within its parent
    /// - Parameters:
    ///   - parentId: The ID of the parent item
    ///   - subItemId: The ID of the sub-item to move
    ///   - moveUp: True to move up, false to move down
    ///   - items: The menu items array to modify
    static func moveSubItem(parentId: UUID, subItemId: UUID, moveUp: Bool, in items: inout [MenuItemConfig]) {
        guard let parentIndex = items.firstIndex(where: { $0.id == parentId }),
              let subItemIndex = items[parentIndex].subItems.firstIndex(where: { $0.id == subItemId }) else { return }

        let targetIndex = moveUp ? subItemIndex - 1 : subItemIndex + 1

        if targetIndex >= 0 && targetIndex < items[parentIndex].subItems.count {
            items[parentIndex].subItems.swapAt(subItemIndex, targetIndex)
        }
    }

    // MARK: - Move to/from Sub-Menu Operations

    /// Moves a main menu item to become a sub-item of another main item
    /// - Parameters:
    ///   - itemId: The ID of the item to move
    ///   - parentId: The ID of the parent item to move it under
    ///   - items: The menu items array to modify
    /// - Returns: True if successful, false if the operation is invalid
    static func moveItemToSubMenu(itemId: UUID, parentId: UUID, in items: inout [MenuItemConfig]) -> Bool {
        guard let itemIndex = items.firstIndex(where: { $0.id == itemId }),
              items.contains(where: { $0.id == parentId }),
              itemId != parentId else { return false }

        // Remove item from main menu
        let item = items.remove(at: itemIndex)

        // Re-find parent index after removal (it may have shifted)
        guard let newParentIndex = items.firstIndex(where: { $0.id == parentId }) else { return false }

        // Add to parent's sub-items
        items[newParentIndex].subItems.append(item)

        // Re-index orders
        reorderMainItems(items: &items)

        return true
    }

    /// Promotes a sub-item to become a main menu item
    /// - Parameters:
    ///   - subItemId: The ID of the sub-item to promote
    ///   - fromParentId: The ID of the parent item
    ///   - items: The menu items array to modify
    /// - Returns: True if successful, false if the operation is invalid
    static func promoteSubItemToMain(subItemId: UUID, fromParentId: UUID, in items: inout [MenuItemConfig]) -> Bool {
        guard let parentIndex = items.firstIndex(where: { $0.id == fromParentId }),
              let subItemIndex = items[parentIndex].subItems.firstIndex(where: { $0.id == subItemId }) else { return false }

        // Remove from parent's sub-items
        let subItem = items[parentIndex].subItems.remove(at: subItemIndex)

        // Add as main item
        let newOrder = (items.map { $0.order }.max() ?? -1) + 1
        var promotedItem = subItem
        promotedItem.order = newOrder
        items.append(promotedItem)

        return true
    }

    // MARK: - Helper Methods

    /// Gets available parent items for moving (excludes the item itself and items that can't accept sub-items)
    /// - Parameters:
    ///   - excluding: The ID of the item to exclude (usually the item being moved)
    ///   - items: The menu items array to search
    /// - Returns: Array of items that can accept the excluded item as a sub-item
    static func getAvailableParents(excluding itemId: UUID, from items: [MenuItemConfig]) -> [MenuItemConfig] {
        return items.filter { parent in
            // Exclude the item itself
            parent.id != itemId &&
            // Exclude items that already have this as a sub-item
            !parent.subItems.contains { $0.id == itemId } &&
            // Only include items that can logically have sub-items
            parent.actionType.canHaveSubItems
        }
    }

    /// Reorders main items to ensure consecutive order values
    /// - Parameter items: The menu items array to reorder
    private static func reorderMainItems(items: inout [MenuItemConfig]) {
        let sortedItems = items.sorted(by: { $0.order < $1.order })
        for (index, item) in sortedItems.enumerated() {
            if let itemIndex = items.firstIndex(where: { $0.id == item.id }) {
                items[itemIndex].order = index
            }
        }
    }
}
