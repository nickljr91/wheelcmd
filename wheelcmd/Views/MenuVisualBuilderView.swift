//
//  MenuVisualBuilderView.swift
//  wheelcmd
//
//  Visual Builder for menu configuration with drag & drop
//  Supports both global and per-app configurations
//

import SwiftUI
import AppKit

struct MenuVisualBuilderView: View {
    @ObservedObject var configManager = ConfigurationManager.shared
    @ObservedObject var appContextDetector = AppContextDetector.shared
    @State private var selectedItemId: UUID?
    @State private var expandedItems: Set<UUID> = []
    @State private var editingItem: MenuItemConfig?
    @State private var showingAddItem = false
    @State private var showingAddApp = false
    @State private var errorMessage: String?
    @State private var selectedBundleId: String? // nil means global
    
    /// Current menu items based on selected configuration (global or per-app)
    var currentMenuItems: [MenuItemConfig] {
        if let bundleId = selectedBundleId,
           let appConfig = configManager.getAppConfiguration(bundleIdentifier: bundleId) {
            return appConfig.menuItems.sorted { $0.order < $1.order }
        }
        return configManager.menuItems.sorted { $0.order < $1.order }
    }
    
    /// Whether we're editing global configuration
    var isGlobalSelected: Bool {
        return selectedBundleId == nil
    }
    
    var selectedItem: MenuItemConfig? {
        // First check main items
        if let item = currentMenuItems.first(where: { $0.id == selectedItemId }) {
            return item
        }
        // Then check sub-items
        for mainItem in currentMenuItems {
            if let subItem = mainItem.subItems.first(where: { $0.id == selectedItemId }) {
                return subItem
            }
        }
        return nil
    }
    
    var body: some View {
        HStack(spacing: 0) {
            // Left panel: App selector and Menu Tree
            VStack(alignment: .leading, spacing: 0) {
                // App/Config selector
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Configuration")
                            .font(.headline)
                        Spacer()
                        Button(action: { showingAddApp = true }) {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(.plain)
                        .help("Add app-specific configuration")
                    }
                    
                    // Config selector menu
                    Menu {
                        Button(action: { selectedBundleId = nil }) {
                            HStack {
                                Image(systemName: "globe")
                                Text("Global")
                                if isGlobalSelected {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        
                        Divider()
                        
                        ForEach(configManager.getConfiguredApps()) { appConfig in
                            Button(action: { selectedBundleId = appConfig.bundleIdentifier }) {
                                HStack {
                                    Image(systemName: "app.fill")
                                    Text(appConfig.appName)
                                    if selectedBundleId == appConfig.bundleIdentifier {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack {
                            if isGlobalSelected {
                                Image(systemName: "globe")
                                    .foregroundColor(.accentColor)
                                Text("Global")
                            } else if let bundleId = selectedBundleId,
                                      let appConfig = configManager.getAppConfiguration(bundleIdentifier: bundleId) {
                                AppIconView(AppContext(bundleIdentifier: bundleId, appName: appConfig.appName), size: 16)
                                Text(appConfig.appName)
                            }
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.secondary.opacity(0.1))
                        )
                    }
                    .menuStyle(.borderlessButton)
                }
                .padding()
                
                Divider()
                
                // Menu Tree Header
                Text("Menu Tree")
                    .font(.headline)
                    .padding(.horizontal)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(currentMenuItems) { item in
                            MenuTreeItemView(
                                item: item,
                                level: 0,
                                selectedId: $selectedItemId,
                                expandedItems: $expandedItems,
                                onSelect: { selectedItemId = item.id }
                            )
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                
                Divider()
                
                HStack {
                    Button(action: { showingAddItem = true }) {
                        Label("Add", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                    
                    Button(action: deleteSelectedItem) {
                        Label("Delete", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .disabled(selectedItemId == nil)
                }
                .padding()
            }
            .frame(width: 280)
            .background(Color(.windowBackgroundColor).opacity(0.5))
            
            Divider()
            
            // Right panel: Item Editor
            if let item = selectedItem {
                MenuItemDetailEditor(
                    item: item,
                    onSave: { updatedItem in
                        saveUpdatedItem(updatedItem)
                    }
                )
            } else {
                VStack {
                    Spacer()
                    Image(systemName: "arrow.left")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("Select an item to edit")
                        .font(.title3)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 800, minHeight: 500)
        .sheet(isPresented: $showingAddItem) {
            MenuItemEditorSheet(
                item: MenuItemConfig(label: "New Item", icon: "star.fill", order: currentMenuItems.count),
                onSave: { newItem in
                    addNewItem(newItem)
                    showingAddItem = false
                }
            )
        }
        .sheet(isPresented: $showingAddApp) {
            AddAppConfigSheet(
                onAdd: { context in
                    let newConfig = AppMenuConfig(
                        bundleIdentifier: context.bundleIdentifier,
                        appName: context.appName
                    )
                    do {
                        try configManager.setAppConfiguration(newConfig)
                        // Only switch to the new configuration if save succeeded
                        selectedBundleId = context.bundleIdentifier
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                    showingAddApp = false
                },
                onCancel: {
                    showingAddApp = false
                }
            )
        }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let error = errorMessage {
                Text(error)
            }
        }
    }
    
    private func addNewItem(_ newItem: MenuItemConfig) {
        if isGlobalSelected {
            configManager.menuItems.append(newItem)
            saveGlobalConfiguration()
        } else if let bundleId = selectedBundleId,
                  var appConfig = configManager.getAppConfiguration(bundleIdentifier: bundleId) {
            appConfig.menuItems.append(newItem)
            do {
                try configManager.setAppConfiguration(appConfig)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
    
    private func deleteSelectedItem() {
        guard let selectedId = selectedItemId else { return }

        if isGlobalSelected {
            configManager.menuItems.removeAll { $0.id == selectedId }
            saveGlobalConfiguration()
        } else if let bundleId = selectedBundleId,
                  var appConfig = configManager.getAppConfiguration(bundleIdentifier: bundleId) {
            appConfig.menuItems.removeAll { $0.id == selectedId }
            do {
                try configManager.setAppConfiguration(appConfig)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        selectedItemId = nil
    }
    
    private func saveUpdatedItem(_ updatedItem: MenuItemConfig) {
        if isGlobalSelected {
            // First check if it's a main item
            if let index = configManager.menuItems.firstIndex(where: { $0.id == updatedItem.id }) {
                configManager.menuItems[index] = updatedItem
                saveGlobalConfiguration()
            } else {
                // Check if it's a sub-item
                for (mainIndex, mainItem) in configManager.menuItems.enumerated() {
                    if let subIndex = mainItem.subItems.firstIndex(where: { $0.id == updatedItem.id }) {
                        configManager.menuItems[mainIndex].subItems[subIndex] = updatedItem
                        saveGlobalConfiguration()
                        break
                    }
                }
            }
        } else if let bundleId = selectedBundleId,
                  var appConfig = configManager.getAppConfiguration(bundleIdentifier: bundleId) {
            if let index = appConfig.menuItems.firstIndex(where: { $0.id == updatedItem.id }) {
                appConfig.menuItems[index] = updatedItem
            } else {
                // Check sub-items
                for (mainIndex, mainItem) in appConfig.menuItems.enumerated() {
                    if let subIndex = mainItem.subItems.firstIndex(where: { $0.id == updatedItem.id }) {
                        appConfig.menuItems[mainIndex].subItems[subIndex] = updatedItem
                        break
                    }
                }
            }
            do {
                try configManager.setAppConfiguration(appConfig)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
    
    private func saveGlobalConfiguration() {
        do {
            try configManager.saveConfiguration()
            ToastManager.shared.show("Changes saved successfully")
        } catch {
            errorMessage = "Failed to save: \(error.localizedDescription)"
            ToastManager.shared.show("Failed to save changes", type: .error)
        }
    }
}

// MARK: - Menu Tree Item View
struct MenuTreeItemView: View {
    let item: MenuItemConfig
    let level: Int
    @Binding var selectedId: UUID?
    @Binding var expandedItems: Set<UUID>
    let onSelect: () -> Void
    
    private var isExpanded: Bool {
        expandedItems.contains(item.id)
    }
    
    private var isSelected: Bool {
        selectedId == item.id
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Item row - entire row is clickable
            Button(action: {
                onSelect()
                // Toggle expansion when clicking if item has sub-items
                if !item.subItems.isEmpty {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if isExpanded {
                            expandedItems.remove(item.id)
                        } else {
                            expandedItems.insert(item.id)
                        }
                    }
                }
            }) {
                HStack(spacing: 4) {
                    // Indent
                    if level > 0 {
                        Spacer()
                            .frame(width: CGFloat(level * 20))
                    }
                    
                    // Expand/collapse indicator for items with sub-items
                    if !item.subItems.isEmpty {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(width: 16)
                    } else {
                        Spacer()
                            .frame(width: 16)
                    }
                    
                    // Icon - temporarily hidden per user feedback
                    // Image(systemName: item.icon)
                    //     .font(.system(size: 14))
                    //     .foregroundColor(isSelected ? .white : .primary)
                    //     .frame(width: 20)
                    
                    // Label
                    Text(item.label)
                        .font(.system(size: 13))
                        .foregroundColor(isSelected ? .white : .primary)
                        .lineLimit(1)
                    
                    Spacer()
                    
                    // Indicator for menu items with sub-items
                    if !item.subItems.isEmpty {
                        Text("\(item.subItems.count)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 4)
                            .background(Capsule().fill(Color.secondary.opacity(0.2)))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(isSelected ? Color.accentColor : Color.clear)
                )
            }
            .buttonStyle(.plain)
            
            // Sub-items (expanded)
            if isExpanded {
                ForEach(item.subItems) { subItem in
                    MenuTreeItemView(
                        item: subItem,
                        level: level + 1,
                        selectedId: $selectedId,
                        expandedItems: $expandedItems,
                        onSelect: { selectedId = subItem.id }
                    )
                }
            }
        }
    }
}

// MARK: - Menu Item Detail Editor
struct MenuItemDetailEditor: View {
    let item: MenuItemConfig
    let onSave: (MenuItemConfig) -> Void
    
    @State private var editedItem: MenuItemConfig
    @State private var shortcutText = ""
    @State private var isRecordingShortcut = false
    @State private var hasConflict = false
    @State private var conflictMessage = ""
    @State private var eventMonitor: Any?
    @State private var selectedActionType: ActionTypeIdentifier = .shortcutCommand
    
    init(item: MenuItemConfig, onSave: @escaping (MenuItemConfig) -> Void) {
        self.item = item
        self.onSave = onSave
        self._editedItem = State(initialValue: item)
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack {
                    Text("Item Editor")
                        .font(.title2)
                        .fontWeight(.bold)
                    
                    Spacer()
                    
                    Button("Save Changes") {
                        onSave(editedItem)
                    }
                    .buttonStyle(.borderedProminent)
                }
                
                Divider()
                
                // Selected item preview
                HStack {
                    Image(systemName: editedItem.icon)
                        .font(.system(size: 32))
                        .foregroundColor(.accentColor)
                        .frame(width: 50, height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.accentColor.opacity(0.1))
                        )
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text(editedItem.label)
                            .font(.headline)
                        if editedItem.subItems.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: selectedActionType.icon)
                                    .font(.caption)
                                Text(selectedActionType.displayName)
                                    .font(.caption)
                            }
                            .foregroundColor(.secondary)
                        } else {
                            Text("Menu with \(editedItem.subItems.count) items")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    Spacer()
                }
                
                Divider()
                
                // Label
                VStack(alignment: .leading, spacing: 8) {
                    Text("Label")
                        .font(.headline)
                    TextField("Item label", text: $editedItem.label)
                        .textFieldStyle(.roundedBorder)
                }
                
                // Icon
                VStack(alignment: .leading, spacing: 8) {
                    // Icon field temporarily hidden per user feedback
                    // Text("Icon")
                    //     .font(.headline)
                    // HStack {
                    //     TextField("SF Symbol name", text: $editedItem.icon)
                    //         .textFieldStyle(.roundedBorder)
                    //     
                    //     Image(systemName: editedItem.icon)
                    //         .font(.system(size: 24))
                    //         .foregroundColor(.accentColor)
                    //         .frame(width: 40, height: 40)
                    //         .background(
                    //             RoundedRectangle(cornerRadius: 6)
                    //                 .fill(Color.accentColor.opacity(0.1))
                    //         )
                    // }
                    
                    Text("Note: Icons temporarily hidden in display")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    if let sfSymbolsURL = URL(string: "https://developer.apple.com/sf-symbols/") {
                        Link("Browse SF Symbols", destination: sfSymbolsURL)
                            .font(.caption)
                    } else {
                        Text("SF Symbols: developer.apple.com/sf-symbols")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                // Action Type section - only for non-menu items
                if editedItem.subItems.isEmpty {
                    Divider()
                    
                    // Action Type Picker
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Action Type")
                            .font(.headline)
                        
                        Picker("Action", selection: $selectedActionType) {
                            ForEach(ActionTypeIdentifier.pickerCases(current: selectedActionType), id: \.self) { type in
                                Label(type.displayName, systemImage: type.icon).tag(type)
                            }
                        }
                        .pickerStyle(.menu)
                        .onChange(of: selectedActionType) { _, newType in
                            // Update action type when selection changes
                            editedItem.actionType = MenuActionType.defaultAction(for: newType)
                        }
                        
                        Text(selectedActionType.helpText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    Divider()
                    
                    // Action-specific editor
                    ActionConfigEditorView(
                        actionType: $editedItem.actionType,
                        selectedTypeIdentifier: $selectedActionType,
                        shortcutText: $shortcutText,
                        hasConflict: $hasConflict,
                        isRecordingShortcut: $isRecordingShortcut,
                        shortcut: $editedItem.shortcut,
                        itemId: editedItem.id
                    )
                }
                
                // Sub-items section
                if !editedItem.subItems.isEmpty {
                    Divider()
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sub-items (\(editedItem.subItems.count))")
                            .font(.headline)
                        
                        ForEach(editedItem.subItems) { subItem in
                            HStack {
                                Image(systemName: subItem.icon)
                                    .foregroundColor(.secondary)
                                Text(subItem.label)
                                    .font(.caption)
                                Spacer()
                                if let shortcut = subItem.shortcut {
                                    Text(shortcut.displayString)
                                        .font(.caption.monospaced())
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(8)
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(6)
                        }
                        
                        Text("Use the full editor sheet to modify sub-items")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                Spacer()
            }
            .padding()
        }
        .frame(maxWidth: .infinity)
        .onChange(of: item.id) { _, _ in
            // Update editedItem when parent item changes
            editedItem = item
            shortcutText = item.shortcut?.displayString ?? ""
            selectedActionType = item.actionType.typeIdentifier
            hasConflict = false
            conflictMessage = ""
        }
        .onAppear {
            shortcutText = item.shortcut?.displayString ?? ""
            selectedActionType = item.actionType.typeIdentifier
        }
        .onDisappear {
            stopRecording()
        }
    }
    
    private func startRecording() {
        // Recording is now handled by ActionConfigEditorView
    }
    
    private func stopRecording() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
        isRecordingShortcut = false
    }
    
    private func updateShortcut(from text: String) {
        // Shortcut updates are now handled by ActionConfigEditorView
    }
}

#Preview {
    MenuVisualBuilderView()
}
