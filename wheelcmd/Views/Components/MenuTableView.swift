//
//  MenuTableView.swift
//  wheelcmd
//
//  Reusable table editor component for menu items
//

import SwiftUI

struct MenuTableView: View {
    @Binding var menuItems: [MenuItemConfig]
    @Binding var selectedItemId: UUID?

    let onEdit: (MenuItemConfig) -> Void
    let onDelete: (UUID) -> Void
    let onDeleteSubItem: (UUID, UUID) -> Void // (parentId, subItemId)
    let onMoveSubItem: (UUID, MenuItemConfig, Bool) -> Void // (parentId, subItem, moveUp)
    let onMove: (IndexSet, Int) -> Void
    let onMoveToSubMenu: (UUID, UUID) -> Void // (itemId, parentId)
    let onPromoteToMain: (UUID, UUID) -> Void // (subItemId, fromParentId)
    let getAvailableParents: (UUID) -> [MenuItemConfig]

    var body: some View {
        VStack(spacing: 0) {
            // Table header
            HStack(spacing: 0) {
                Text("Item")
                    .frame(width: MenuItemRowView.itemColumnWidth, alignment: .leading)
                Text("Action Type")
                    .frame(width: 130, alignment: .leading)
                Text("Configuration")
                    .frame(width: 120, alignment: .leading)
                Text("Actions")
                    .frame(width: 100, alignment: .leading)
                Spacer()
            }
            .font(.headline)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.1))

            Divider()

            // Table rows with drag-and-drop support
            List {
                ForEach(menuItems.sorted(by: { $0.order < $1.order })) { item in
                    MenuItemRowView(
                        item: item,
                        level: 0,
                        isSelected: selectedItemId == item.id,
                        onSelect: { selectedItemId = item.id },
                        onEdit: { onEdit(item) },
                        onDelete: { onDelete(item.id) },
                        onEditSubItem: { subItem in
                            onEdit(subItem)
                        },
                        onDeleteSubItem: { subItem in
                            onDeleteSubItem(item.id, subItem.id)
                        },
                        onMoveSubItem: { subItem, moveUp in
                            onMoveSubItem(item.id, subItem, moveUp)
                        },
                        onMoveToSubMenu: { itemId, parentId in
                            onMoveToSubMenu(itemId, parentId)
                        },
                        onPromoteToMain: { subItemId, fromParentId in
                            onPromoteToMain(subItemId, fromParentId)
                        },
                        availableParents: getAvailableParents(item.id)
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
                .onMove(perform: onMove)
            }
            .listStyle(.plain)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
    }
}
