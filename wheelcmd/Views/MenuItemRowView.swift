//
//  MenuItemRowView.swift
//  wheelcmd
//
//  Unified menu item row component used across all configuration tables
//

import SwiftUI

/// Reusable row component for displaying menu items in configuration tables
/// Used in Global Config, App-specific Config, and Menu Table Editor
struct MenuItemRowView: View {
    let item: MenuItemConfig
    let level: Int
    let parentItemId: UUID? // Optional - only used in some contexts
    let isSelected: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onEditSubItem: (MenuItemConfig) -> Void
    let onDeleteSubItem: (MenuItemConfig) -> Void
    let onMoveSubItem: ((MenuItemConfig, Bool) -> Void)? // (subItem, moveUp)
    let onMoveToSubMenu: ((UUID, UUID) -> Void)? // (itemId, parentId) 
    let onPromoteToMain: ((UUID, UUID) -> Void)? // (subItemId, fromParentId)
    let onMoveUp: (() -> Void)?
    let onMoveDown: (() -> Void)?
    let canMoveUp: Bool
    let canMoveDown: Bool
    let availableParents: [MenuItemConfig] // For move popover
    
    // Convenience initializer without parentItemId
    init(
        item: MenuItemConfig,
        level: Int,
        isSelected: Bool,
        onSelect: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onEditSubItem: @escaping (MenuItemConfig) -> Void,
        onDeleteSubItem: @escaping (MenuItemConfig) -> Void,
        onMoveSubItem: ((MenuItemConfig, Bool) -> Void)? = nil,
        onMoveToSubMenu: ((UUID, UUID) -> Void)? = nil,
        onPromoteToMain: ((UUID, UUID) -> Void)? = nil,
        onMoveUp: (() -> Void)? = nil,
        onMoveDown: (() -> Void)? = nil,
        canMoveUp: Bool = false,
        canMoveDown: Bool = false,
        availableParents: [MenuItemConfig] = []
    ) {
        self.item = item
        self.level = level
        self.parentItemId = nil
        self.isSelected = isSelected
        self.onSelect = onSelect
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.onEditSubItem = onEditSubItem
        self.onDeleteSubItem = onDeleteSubItem
        self.onMoveSubItem = onMoveSubItem
        self.onMoveToSubMenu = onMoveToSubMenu
        self.onPromoteToMain = onPromoteToMain
        self.onMoveUp = onMoveUp
        self.onMoveDown = onMoveDown
        self.canMoveUp = canMoveUp
        self.canMoveDown = canMoveDown
        self.availableParents = availableParents
    }
    
    // Full initializer with parentItemId
    init(
        item: MenuItemConfig,
        level: Int,
        parentItemId: UUID?,
        isSelected: Bool,
        onSelect: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onEditSubItem: @escaping (MenuItemConfig) -> Void,
        onDeleteSubItem: @escaping (MenuItemConfig) -> Void,
        onMoveSubItem: ((MenuItemConfig, Bool) -> Void)? = nil,
        onMoveToSubMenu: ((UUID, UUID) -> Void)? = nil,
        onPromoteToMain: ((UUID, UUID) -> Void)? = nil,
        onMoveUp: (() -> Void)? = nil,
        onMoveDown: (() -> Void)? = nil,
        canMoveUp: Bool = false,
        canMoveDown: Bool = false,
        availableParents: [MenuItemConfig] = []
    ) {
        self.item = item
        self.level = level
        self.parentItemId = parentItemId
        self.isSelected = isSelected
        self.onSelect = onSelect
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.onEditSubItem = onEditSubItem
        self.onDeleteSubItem = onDeleteSubItem
        self.onMoveSubItem = onMoveSubItem
        self.onMoveToSubMenu = onMoveToSubMenu
        self.onPromoteToMain = onPromoteToMain
        self.onMoveUp = onMoveUp
        self.onMoveDown = onMoveDown
        self.canMoveUp = canMoveUp
        self.canMoveDown = canMoveDown
        self.availableParents = availableParents
    }
    
    @State private var showingMovePopover = false

    /// Width of the "Item" column. Shared with the table header so they line up.
    static let itemColumnWidth: CGFloat = 280
    
    /// Returns a display string for the action type
    private var actionTypeDisplayString: String {
        if !item.subItems.isEmpty {
            return "Menu"
        }
        return item.actionType.typeIdentifier.displayName
    }
    
    /// Returns configuration data display string based on action type
    private var configurationDisplayString: String {
        // For submenu items, show submenu indicator
        if !item.subItems.isEmpty {
            return "(\(item.subItems.count) items)"
        }
        
        // Show action-specific configuration
        switch item.actionType {
        case .custom, .sendKeys:
            // For shortcut commands, show the keyboard shortcut itself
            return item.shortcut?.displayString ?? "—" 
        case .scriptAction(let config):
            return config.scriptPath.isEmpty ? "—" : (config.scriptPath as NSString).lastPathComponent
        case .openFolder(let path):
            return path.isEmpty ? "—" : (path as NSString).lastPathComponent
        case .openFile(let config):
            return config.filePath.isEmpty ? "—" : (config.filePath as NSString).lastPathComponent
        case .openApp(let config):
            return config.applicationPath.isEmpty ? "—" : (config.applicationPath as NSString).lastPathComponent
        case .openURL(let url):
            return url.isEmpty ? "—" : url
        case .runScript(let script):
            return script.isEmpty ? "—" : (script as NSString).lastPathComponent
        case .captureScreenshot(let config):
            return config.captureMode.displayName
        case .runAutomation(let config):
            guard let id = config.automationID else { return "—" }
            return MainActor.assumeIsolated { AutomationStore.shared.automation(id: id)?.name } ?? "(deleted)"
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // Selection button
                Button(action: onSelect) {
                    HStack(spacing: 0) {
                        HStack {
                            if level > 0 {
                                Text(String(repeating: "  ", count: level))
                                    .font(.caption)
                                Text("└─")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.label)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .foregroundColor(.primary)
                                if item.hasNotes {
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        Image(systemName: "note.text")
                                            .font(.caption2)
                                        Text(item.trimmedNotes)
                                            .font(.caption)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .help(item.trimmedNotes)
                                }
                            }
                        }
                        // Fixed (not minWidth) so note/label length can never widen the
                        // Item column and push the rest of the row to the right.
                        .frame(width: Self.itemColumnWidth, alignment: .leading)
                        
                        // Display action type with icon
                        HStack(spacing: 4) {
                            Image(systemName: item.subItems.isEmpty ? item.actionType.typeIdentifier.icon : "list.bullet")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(actionTypeDisplayString)
                                .font(.caption)
                                .foregroundColor(.primary)
                        }
                        .frame(width: 130, alignment: .leading)
                        
                        Text(configurationDisplayString)
                            .font(.caption)
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(width: 120, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
                .background(isSelected ? Color.accentColor.opacity(0.2) : Color.clear)
                
                // Action buttons outside the selection button
                HStack(spacing: 6) {
                    Button(action: onEdit) {
                        Image(systemName: "pencil.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.blue)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("Edit")
                    .accessibilityLabel("Edit \(item.label)")
                    
                    Button(action: onDelete) {
                        Image(systemName: "trash.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.red)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("Delete")
                    
                    // Move button
                    Button(action: { showingMovePopover = true }) {
                        Image(systemName: level == 0 ? "arrow.turn.down.right" : "arrow.turn.up.left")
                            .font(.system(size: 16))
                            .foregroundColor(.blue)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help(level == 0 ? "Move to sub-menu" : "Move item")
                    .popover(isPresented: $showingMovePopover) {
                        MoveItemPopover(
                            item: item,
                            level: level,
                            parentItemId: parentItemId,
                            availableParents: availableParents,
                            onMoveToSubMenu: onMoveToSubMenu,
                            onPromoteToMain: onPromoteToMain,
                            onDismiss: { showingMovePopover = false }
                        )
                        .presentationCornerRadius(0)
                        .onAppear {
                            // Access the popover window and remove corner radius
                            DispatchQueue.main.async {
                                if let window = NSApplication.shared.windows.first(where: { $0.className.contains("Popover") }) {
                                    window.backgroundColor = .controlBackgroundColor
                                    window.contentView?.superview?.layer?.cornerRadius = 0
                                    window.contentView?.layer?.cornerRadius = 0
                                    
                                    // Find the background view and set its corner radius to 0
                                    if let frameView = window.contentView?.superview {
                                        frameView.wantsLayer = true
                                        frameView.layer?.cornerRadius = 0
                                        frameView.layer?.masksToBounds = true
                                    }
                                }
                            }
                        }
                    }
                    
                    // Move up/down buttons for sub-items (at the end)
                    if level > 0 {
                        Button(action: { onMoveUp?() }) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 16))
                                .foregroundColor(canMoveUp ? .blue : .gray)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canMoveUp)
                        .help("Move Up")
                        
                        Button(action: { onMoveDown?() }) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 16))
                                .foregroundColor(canMoveDown ? .blue : .gray)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canMoveDown)
                        .help("Move Down")
                    }
                    
                    // Drag handle for main items (level 0) at the end
                    if level == 0 {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .frame(width: 24, height: 24)
                            .help("Drag to reorder")
                    }
                }
                .frame(width: level > 0 ? 132 : 102, alignment: .leading)
                .allowsHitTesting(true)
                
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            
            Divider()
            
            // Render sub-items - fully editable
            ForEach(Array(item.subItems.enumerated()), id: \.element.id) { index, subItem in
                MenuItemRowView(
                    item: subItem,
                    level: level + 1,
                    parentItemId: item.id,
                    isSelected: false,
                    onSelect: {},
                    onEdit: {
                        onEditSubItem(subItem)
                    },
                    onDelete: {
                        onDeleteSubItem(subItem)
                    },
                    onEditSubItem: onEditSubItem,
                    onDeleteSubItem: onDeleteSubItem,
                    onMoveSubItem: onMoveSubItem,
                    onMoveToSubMenu: onMoveToSubMenu,
                    onPromoteToMain: onPromoteToMain,
                    onMoveUp: {
                        onMoveSubItem?(subItem, true)
                    },
                    onMoveDown: {
                        onMoveSubItem?(subItem, false)
                    },
                    canMoveUp: index > 0,
                    canMoveDown: index < item.subItems.count - 1,
                    availableParents: availableParents
                )
                .allowsHitTesting(true)
            }
        }
    }
}

// MARK: - Move Item Popover
struct MoveItemPopover: View {
    let item: MenuItemConfig
    let level: Int
    let parentItemId: UUID?
    let availableParents: [MenuItemConfig]
    let onMoveToSubMenu: ((UUID, UUID) -> Void)?
    let onPromoteToMain: ((UUID, UUID) -> Void)?
    let onDismiss: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Move Item")
                .font(.headline)
                .padding(.horizontal)
                .padding(.top, 8)
            
            Divider()
            
            VStack(alignment: .leading, spacing: 8) {
                // For sub-items: show promote option
                if level > 0, let parentId = parentItemId {
                    Button(action: {
                        onPromoteToMain?(item.id, parentId)
                        onDismiss()
                    }) {
                        HStack {
                            Image(systemName: "arrow.up.circle.fill")
                                .foregroundColor(.green)
                                .font(.system(size: 14, weight: .medium))
                            Text("Promote to Main Menu")
                                .foregroundColor(.primary)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.green.opacity(0.1))
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)
                    
                    if !availableParents.isEmpty {
                        Divider()
                            .padding(.horizontal)
                    }
                }
                
                // Show available parents to move to
                if !availableParents.isEmpty {
                    if level > 0 {
                        Text("Move to sub-menu of:")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.horizontal)
                    } else {
                        Text("Move to sub-menu of:")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.horizontal)
                    }
                    
                    ForEach(availableParents, id: \.id) { parent in
                        Button(action: {
                            onMoveToSubMenu?(item.id, parent.id)
                            onDismiss()
                        }) {
                            HStack {
                                Image(systemName: "folder.fill")
                                    .foregroundColor(.orange)
                                Text(parent.label)
                                Spacer()
                                Text("(\(parent.subItems.count) items)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.clear)
                        .onHover { hovering in
                            // Add hover effect if needed
                        }
                    }
                } else {
                    Text("No available parent items")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                }
            }
            .padding(.bottom)
        }
        .frame(minWidth: 200, maxWidth: 250)
        .background(Color(NSColor.controlBackgroundColor))
        .overlay(
            Rectangle()
                .stroke(Color.gray.opacity(0.2), lineWidth: 1)
        )
    }
}
