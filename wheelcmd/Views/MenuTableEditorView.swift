//
//  MenuTableEditorView.swift
//  wheelcmd
//
//  Approach 1: Settings Form/Table Editor for menu configuration
//

import SwiftUI
import UniformTypeIdentifiers

struct MenuTableEditorView: View {
    @ObservedObject var configManager = ConfigurationManager.shared
    @State private var selectedItemId: UUID?
    @State private var showingAddItem = false
    @State private var editingItem: MenuItemConfig?
    @State private var showingImport = false
    @State private var showingExport = false
    @State private var importText = ""
    @State private var exportText = ""
    @State private var errorMessage: String?
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Menu & Shortcuts Configuration")
                    .font(.title2)
                    .fontWeight(.bold)
                Spacer()
                
                Button(action: { showingImport = true }) {
                    Label("Import", systemImage: "square.and.arrow.down")
                }
                .help("Import configuration from file")

                Button(action: {
                    // Use globalMenuItems directly if menuItems is empty
                    let itemsToExport = configManager.menuItems.isEmpty
                        ? configManager.completeConfiguration.globalMenuItems
                        : configManager.menuItems

                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

                    do {
                        let data = try encoder.encode(itemsToExport)
                        if let jsonString = String(data: data, encoding: .utf8) {
                            exportText = jsonString
                            // Delay showing sheet to ensure state is updated
                            DispatchQueue.main.async {
                                showingExport = true
                            }
                        } else {
                            exportText = "[]"
                            showingExport = true
                        }
                    } catch {
                        exportText = "[]"
                        print("Failed to encode configuration: \(error)")
                        showingExport = true
                    }
                }) {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Export configuration to file")
            }
            .padding()
            
            Divider()
            
            // Error message
            if let error = errorMessage {
                ErrorBannerView(message: error, onDismiss: {
                    errorMessage = nil
                })
            }
            
            // Table view
            MenuTableView(
                menuItems: $configManager.menuItems,
                selectedItemId: $selectedItemId,
                onEdit: { item in editingItem = item },
                onDelete: { id in deleteItem(id) },
                onDeleteSubItem: { parentId, subItemId in deleteSubItem(parentId: parentId, subItemId: subItemId) },
                onMoveSubItem: { parentId, subItem, moveUp in moveSubItem(parentId: parentId, subItem: subItem, moveUp: moveUp) },
                onMove: moveItems,
                onMoveToSubMenu: { itemId, parentId in configManager.moveItemToSubMenu(itemId: itemId, parentId: parentId) },
                onPromoteToMain: { subItemId, fromParentId in configManager.promoteSubItemToMain(subItemId: subItemId, fromParentId: fromParentId) },
                getAvailableParents: { id in configManager.getAvailableParents(excluding: id) }
            )
            
            Divider()
            
            // Action buttons
            HStack {
                Button(action: { showingAddItem = true }) {
                    Label("Add Item", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .help("Add a new menu item")
                
                Button(action: {
                    if let selectedId = selectedItemId {
                        deleteItem(selectedId)
                    }
                }) {
                    Label("Remove", systemImage: "minus.circle.fill")
                }
                .disabled(selectedItemId == nil)
                
                Spacer()
                
                Button(action: moveItemUp) {
                    Image(systemName: "arrow.up.circle")
                }
                .disabled(selectedItemId == nil)
                
                Button(action: moveItemDown) {
                    Image(systemName: "arrow.down.circle")
                }
                .disabled(selectedItemId == nil)
                
                Spacer()
                
                Button("Save Changes") {
                    saveConfiguration()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .frame(minWidth: 800, minHeight: 500)
        .sheet(isPresented: $showingAddItem) {
            MenuItemEditorSheet(
                item: MenuItemConfig(label: "New Item", icon: "star.fill", order: configManager.menuItems.count),
                onSave: { newItem in
                    configManager.menuItems.append(newItem)
                    showingAddItem = false
                }
            )
        }
        .sheet(item: $editingItem) { item in
            MenuItemEditorSheet(
                item: item,
                onSave: { updatedItem in
                    if let mainIndex = configManager.menuItems.firstIndex(where: { $0.id == updatedItem.id }) {
                        configManager.menuItems[mainIndex] = updatedItem
                    } else {
                        var newItems = configManager.menuItems
                        for parentIndex in newItems.indices {
                            if let subIndex = newItems[parentIndex].subItems.firstIndex(where: { $0.id == updatedItem.id }) {
                                newItems[parentIndex].subItems[subIndex] = updatedItem
                                break
                            }
                        }
                        configManager.menuItems = newItems
                    }
                    try? configManager.saveConfiguration()
                    configManager.resolveMenusForCurrentContext()
                    editingItem = nil
                }
            )
        }
        .sheet(isPresented: $showingImport) {
            ImportConfigSheet(
                importText: $importText,
                onImport: {
                    do {
                        try configManager.importConfiguration(from: importText)
                        showingImport = false
                        importText = ""
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                },
                onCancel: {
                    showingImport = false
                    importText = ""
                }
            )
        }
        .sheet(isPresented: $showingExport) {
            ExportConfigSheet(
                exportText: $exportText,
                onClose: { showingExport = false }
            )
        }
    }
    
    private func deleteItem(_ id: UUID) {
        configManager.deleteItem(id: id)
        if selectedItemId == id {
            selectedItemId = nil
        }
    }

    private func deleteSubItem(parentId: UUID, subItemId: UUID) {
        configManager.deleteSubItem(parentId: parentId, subItemId: subItemId)
    }

    private func moveItemUp() {
        guard let selectedId = selectedItemId else { return }
        configManager.moveItemUp(id: selectedId)
    }

    private func moveItemDown() {
        guard let selectedId = selectedItemId else { return }
        configManager.moveItemDown(id: selectedId)
    }

    private func moveItems(from source: IndexSet, to destination: Int) {
        configManager.reorderItems(from: source, to: destination)
    }

    private func moveSubItem(parentId: UUID, subItem: MenuItemConfig, moveUp: Bool) {
        configManager.moveSubItem(parentId: parentId, subItemId: subItem.id, moveUp: moveUp)
    }
    
    private func saveConfiguration() {
        do {
            try configManager.saveConfiguration()
            errorMessage = nil
        } catch {
            errorMessage = "Failed to save: \(error.localizedDescription)"
        }
    }
}

// MARK: - Menu Item Row


// MARK: - Menu Item Editor Sheet
struct MenuItemEditorSheet: View {
    @State var item: MenuItemConfig
    let onSave: (MenuItemConfig) -> Void
    
    @State private var shortcutText = ""
    @State private var hasConflict = false
    @State private var itemType: ItemType = .command
    @State private var showingIconPicker = false
    @State private var editingSubItemIconIndex: Int? = nil
    @State private var isRecordingShortcut = false
    @State private var selectedActionType: ActionTypeIdentifier = .shortcutCommand
    @Environment(\.dismiss) var dismiss
    
    enum ItemType: String, CaseIterable {
        case command = "Command"
        case menu = "Menu (with sub-items)"
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Edit Menu Item")
                    .font(.title2)
                    .fontWeight(.bold)
                
                TextField("Label", text: $item.label)
                    .textFieldStyle(.roundedBorder)

                // Notes — a reminder of what this item is for, shown under it in the table
                MenuItemNotesField(notes: $item.notes)
                
                // Item Type Picker
                Picker("Type", selection: $itemType) {
                    ForEach(ItemType.allCases, id: \.self) { type in
                        Text(type.rawValue).tag(type)
                    }
                }
                .onChange(of: itemType) { _, newValue in
                    if newValue == .menu && item.subItems.isEmpty {
                        // Add a default sub-item when switching to menu type
                        item.subItems = [MenuItemConfig(label: "Sub Item", icon: "circle.fill")]
                        // Clear shortcut for menu items
                        item.shortcut = nil
                        shortcutText = ""
                    }
                }
                
                // Icon picker - temporarily hidden per user feedback
                // HStack {
                //     TextField("Icon (SF Symbol name)", text: $item.icon)
                //     
                //     Image(systemName: item.icon)
                //         .font(.system(size: 20))
                //         .frame(width: 30, height: 30)
                //         .foregroundColor(.accentColor)
                //     
                //     Button("Pick Icon") {
                //         showingIconPicker = true
                //     }
                //     .buttonStyle(.bordered)
                // }
                
                Text("Icons are temporarily hidden in the wheel.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                // Action Type Picker - only for command items
                if itemType == .command {
                    Divider()
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Action Type")
                            .font(.headline)
                        
                        // Action type dropdown
                        Picker("Action", selection: $selectedActionType) {
                            ForEach(ActionTypeIdentifier.pickerCases(current: selectedActionType), id: \.self) { type in
                                Label(type.displayName, systemImage: type.icon).tag(type)
                            }
                        }
                        .pickerStyle(.menu)
                        .onChange(of: selectedActionType) { oldType, newType in
                            // Only update if actually changed and if current actionType doesn't match new type
                            if oldType != newType && item.actionType.typeIdentifier != newType {
                                item.actionType = MenuActionType.defaultAction(for: newType)
                                // Clear shortcut when switching to action types that don't use shortcuts
                                if newType != .shortcutCommand {
                                    item.shortcut = nil
                                    shortcutText = ""
                                }
                            }
                        }
                        
                        Text(selectedActionType.helpText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    Divider()
                    
                    // Action-specific editor
                    ActionConfigEditorView(
                        actionType: $item.actionType,
                        selectedTypeIdentifier: $selectedActionType,
                        shortcutText: $shortcutText,
                        hasConflict: $hasConflict,
                        isRecordingShortcut: $isRecordingShortcut,
                        shortcut: $item.shortcut,
                        itemId: item.id
                    )
                }
                
                // Sub-items management for menu type
                if itemType == .menu {
                    Divider()
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sub-items:")
                            .font(.headline)
                        
                        Text("Click on a sub-item in the table to configure its action and shortcut")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        ForEach(item.subItems.indices, id: \.self) { index in
                            HStack {
                                TextField("Label", text: $item.subItems[index].label)
                                    .textFieldStyle(.roundedBorder)
                                
                                Button(action: {
                                    item.subItems.remove(at: index)
                                }) {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundColor(.red)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 2)
                        }
                        
                        Button(action: {
                            item.subItems.append(MenuItemConfig(label: "New Sub Item", icon: "circle.fill"))
                        }) {
                            Label("Add Sub-item", systemImage: "plus.circle")
                        }
                        .buttonStyle(.bordered)
                        .help("Add a sub-item")
                    }
                }
                
                HStack {
                    Button("Cancel") {
                        dismiss()
                    }
                    
                    Spacer()
                    
                    Button("Save") {
                        onSave(item)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(item.label.isEmpty || hasConflict)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding()
        }
        .frame(width: 550, height: itemType == .menu ? 760 : 620)
        .onAppear {
            shortcutText = item.shortcut?.displayString ?? ""
            itemType = item.subItems.isEmpty ? .command : .menu
            selectedActionType = item.actionType.typeIdentifier
        }
        .sheet(isPresented: $showingIconPicker) {
            if let subItemIndex = editingSubItemIconIndex {
                IconPickerView(selectedIcon: $item.subItems[subItemIndex].icon)
                    .onDisappear {
                        editingSubItemIconIndex = nil
                    }
            } else {
                IconPickerView(selectedIcon: $item.icon)
            }
        }
    }
}

// MARK: - Notes Field
/// Multi-line "what is this for?" field used by `MenuItemEditorSheet`. Kept
/// deliberately quiet (caption header + secondary hint) so it reads as an aside
/// to the label rather than a required setting.
struct MenuItemNotesField: View {
    @Binding var notes: String

    private static let maxLength = 280

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "note.text")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("Notes")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
                Spacer()
                if !notes.isEmpty {
                    Text("\(notes.count)/\(Self.maxLength)")
                        .font(.caption2)
                        .foregroundColor(notes.count >= Self.maxLength ? .orange : .secondary)
                        .monospacedDigit()
                }
            }

            TextField(
                "What is this for? e.g. “Staging dashboard for the client demo”",
                text: $notes,
                axis: .vertical
            )
            .textFieldStyle(.roundedBorder)
            .lineLimit(2...4)
            .onChange(of: notes) { _, newValue in
                if newValue.count > Self.maxLength {
                    notes = String(newValue.prefix(Self.maxLength))
                }
            }

            Text("Optional. Shown under the item in the list so you remember why you added it.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - Action Config Editor View
/// Editor view for configuring different action types
struct ActionConfigEditorView: View {
    @Binding var actionType: MenuActionType
    @Binding var selectedTypeIdentifier: ActionTypeIdentifier
    @Binding var shortcutText: String
    @Binding var hasConflict: Bool
    @Binding var isRecordingShortcut: Bool
    @Binding var shortcut: ShortcutConfig?
    let itemId: UUID
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch selectedTypeIdentifier {
            case .shortcutCommand:
                ShortcutCommandEditor(
                    shortcutText: $shortcutText,
                    hasConflict: $hasConflict,
                    isRecordingShortcut: $isRecordingShortcut,
                    shortcut: $shortcut,
                    itemId: itemId
                )
                
            case .runScript:
                ScriptActionEditor(actionType: $actionType)
                
            case .openFolder:
                OpenFolderEditor(actionType: $actionType)
                
            case .openFile:
                OpenFileEditor(actionType: $actionType)
                
            case .openApp:
                OpenAppEditor(actionType: $actionType)
                
            case .openURL:
                OpenURLEditor(actionType: $actionType)
                
            case .captureScreenshot:
                ScreenshotActionEditor(actionType: $actionType)

            case .runAutomation:
                AutomationActionEditor(actionType: $actionType)
            }
        }
    }
}

// MARK: - Run Automation Editor
/// Picks one of the user's saved automations (Settings → Automations) for a wheel item.
struct AutomationActionEditor: View {
    @Binding var actionType: MenuActionType
    @ObservedObject private var store = AutomationStore.shared

    private var selectedID: UUID? {
        if case .runAutomation(let config) = actionType { return config.automationID }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Automation")
                .font(.subheadline)
                .fontWeight(.medium)

            if store.automations.isEmpty {
                Text("You haven't saved any automations yet. Ask for one in Ask AI (e.g. “clean my Downloads every night”) and save it, then pick it here.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Picker("Automation", selection: Binding<UUID?>(
                    get: { selectedID },
                    set: { actionType = .runAutomation(AutomationActionConfig(automationID: $0)) }
                )) {
                    Text("Choose…").tag(UUID?.none)
                    ForEach(store.automations) { automation in
                        Text(automation.name).tag(Optional(automation.id))
                    }
                }
                .labelsHidden()

                if let id = selectedID, let automation = store.automation(id: id) {
                    VStack(alignment: .leading, spacing: 2) {
                        if !automation.description.isEmpty {
                            Text(automation.description)
                        }
                        Text(automation.schedule.summary + (automation.schedule.isManual ? "" : " — this item also runs it on demand."))
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                } else if selectedID != nil {
                    Label("That automation was deleted. Pick another.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }

            Button("Manage Automations…") {
                NotificationCenter.default.post(name: .openAutomationsSettings, object: nil)
            }
            .controlSize(.small)
        }
    }
}

// MARK: - Shortcut Command Editor
struct ShortcutCommandEditor: View {
    @Binding var shortcutText: String
    @Binding var hasConflict: Bool
    @Binding var isRecordingShortcut: Bool
    @Binding var shortcut: ShortcutConfig?
    let itemId: UUID
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Shortcut")
                .font(.subheadline)
                .fontWeight(.medium)
            
            HStack {
                TextField("Shortcut (e.g., Ctrl+O)", text: $shortcutText)
                    .onChange(of: shortcutText) { _, newValue in
                        if let parsedShortcut = ShortcutConfig.parse(from: newValue) {
                            shortcut = parsedShortcut
                            hasConflict = ConfigurationManager.shared.hasShortcutConflict(parsedShortcut, excluding: itemId)
                        } else if newValue.isEmpty {
                            shortcut = nil
                            hasConflict = false
                        }
                    }
                    .disabled(isRecordingShortcut)
                
                Button(action: {
                    isRecordingShortcut.toggle()
                    if isRecordingShortcut {
                        shortcutText = ""
                    }
                }) {
                    Image(systemName: isRecordingShortcut ? "record.circle.fill" : "record.circle")
                        .foregroundColor(isRecordingShortcut ? .red : .accentColor)
                }
                .buttonStyle(.plain)
                .help("Click to start recording shortcut")
                .background(ShortcutRecorderView(isRecording: $isRecordingShortcut, recordedShortcut: $shortcutText))
                
                if hasConflict {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                }
            }
            
            if isRecordingShortcut {
                Text("Recording: Press keys to capture shortcut")
                    .font(.caption)
                    .foregroundColor(.red)
            }
            
            if hasConflict {
                Text("Warning: This shortcut is already in use")
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
    }
}

// MARK: - Script Action Editor
struct ScriptActionEditor: View {
    @Binding var actionType: MenuActionType
    @State private var scriptConfig: ScriptConfig = ScriptConfig()
    @State private var argumentsText: String = ""
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Script Configuration")
                .font(.subheadline)
                .fontWeight(.medium)
            
            // Script path
            HStack {
                TextField("Script Path", text: Binding(
                    get: { scriptConfig.scriptPath },
                    set: { newValue in
                        scriptConfig.scriptPath = newValue
                        updateActionType()
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .id(scriptConfig.scriptPath)
                Button("Browse...") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    panel.canChooseFiles = true
                    panel.allowedContentTypes = [UTType.shellScript, UTType.executable, UTType.unixExecutable]
                    
                    if panel.runModal() == .OK, let url = panel.url {
                        scriptConfig.scriptPath = url.path
                        updateActionType()
                    }
                }
                .buttonStyle(.bordered)
            }
            
            // Arguments
            VStack(alignment: .leading, spacing: 4) {
                Text("Arguments (space-separated)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextField("e.g., --verbose --output file.txt", text: $argumentsText)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: argumentsText) { _, newValue in
                        scriptConfig.arguments = newValue.split(separator: " ").map(String.init)
                        updateActionType()
                    }
                if scriptConfig.enableDynamicArguments {
                    Text("When dynamic arguments is enabled, these will be added before user input")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            
            // Working directory
            HStack {
                TextField("Working Directory (optional)", text: Binding(
                    get: { scriptConfig.workingDirectory ?? "" },
                    set: { scriptConfig.workingDirectory = $0.isEmpty ? nil : $0; updateActionType() }
                ))
                .textFieldStyle(.roundedBorder)
                
                Button("Browse...") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    
                    if panel.runModal() == .OK, let url = panel.url {
                        scriptConfig.workingDirectory = url.path
                        updateActionType()
                    }
                }
                .buttonStyle(.bordered)
            }
            
            // Dynamic arguments toggle
            HStack {
                Toggle("Enable Dynamic Arguments", isOn: Binding(
                    get: { scriptConfig.enableDynamicArguments },
                    set: { newValue in
                        scriptConfig.enableDynamicArguments = newValue
                        updateActionType()
                    }
                ))
                .help("Allow user to input additional arguments at runtime")
            }
            
            if scriptConfig.enableDynamicArguments {
                Text("When enabled, the user will be prompted for additional arguments before running the script")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .onAppear {
            loadFromActionType()
        }
        .onChange(of: actionType) { _, _ in
            loadFromActionType()
        }
    }
    
    private func loadFromActionType() {
        if case .scriptAction(let config) = actionType {
            scriptConfig = config
            argumentsText = config.arguments.joined(separator: " ")
        } else if case .runScript(let path) = actionType {
            scriptConfig = ScriptConfig(scriptPath: path)
        }
    }
    
    private func updateActionType() {
        actionType = .scriptAction(scriptConfig)
    }
}

// MARK: - Open Folder Editor
struct OpenFolderEditor: View {
    @Binding var actionType: MenuActionType
    @State private var folderPath: String = ""
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Folder Configuration")
                .font(.subheadline)
                .fontWeight(.medium)
            
            HStack {
                TextField("Folder Path", text: $folderPath)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: folderPath) { _, newValue in
                        actionType = .openFolder(newValue)
                    }
                
                Button("Browse...") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    
                    if panel.runModal() == .OK, let url = panel.url {
                        folderPath = url.path
                        actionType = .openFolder(url.path)
                    }
                }
                .buttonStyle(.bordered)
            }
            
            Text("The folder will be opened in Finder when this action is triggered.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .onAppear {
            if case .openFolder(let path) = actionType {
                folderPath = path
            }
        }
    }
}

// MARK: - Open File Editor
struct OpenFileEditor: View {
    @Binding var actionType: MenuActionType
    @State private var fileConfig: OpenFileConfig = OpenFileConfig()
    @State private var selectedAppName: String = "Default App"
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("File Configuration")
                .font(.subheadline)
                .fontWeight(.medium)
            
            // File path
            HStack {
                TextField("File Path", text: $fileConfig.filePath)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: fileConfig.filePath) { _, _ in
                        updateActionType()
                    }
                
                Button("Browse...") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    panel.canChooseFiles = true
                    
                    if panel.runModal() == .OK, let url = panel.url {
                        fileConfig.filePath = url.path
                        updateActionType()
                    }
                }
                .buttonStyle(.bordered)
            }
            
            // Application override
            VStack(alignment: .leading, spacing: 4) {
                Text("Open with Application (optional)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                HStack {
                    TextField("Application Path", text: Binding(
                        get: { fileConfig.applicationPath ?? "" },
                        set: { fileConfig.applicationPath = $0.isEmpty ? nil : $0; updateActionType() }
                    ))
                    .textFieldStyle(.roundedBorder)
                    
                    Button("Choose App...") {
                        let panel = NSOpenPanel()
                        panel.allowsMultipleSelection = false
                        panel.canChooseDirectories = false
                        panel.canChooseFiles = true
                        panel.directoryURL = URL(fileURLWithPath: "/Applications")
                        panel.allowedContentTypes = [UTType.application]
                        
                        if panel.runModal() == .OK, let url = panel.url {
                            fileConfig.applicationPath = url.path
                            // Extract bundle ID if possible
                            if let bundle = Bundle(url: url) {
                                fileConfig.applicationBundleId = bundle.bundleIdentifier
                                selectedAppName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                                    ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                                    ?? url.deletingPathExtension().lastPathComponent
                            }
                            updateActionType()
                        }
                    }
                    .buttonStyle(.bordered)
                }
                
                if let appPath = fileConfig.applicationPath, !appPath.isEmpty {
                    Text("Will open with: \(selectedAppName)")
                        .font(.caption)
                        .foregroundColor(.accentColor)
                } else {
                    Text("Will open with the default application for this file type.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .onAppear {
            if case .openFile(let config) = actionType {
                fileConfig = config
                if let appPath = config.applicationPath {
                    let url = URL(fileURLWithPath: appPath)
                    selectedAppName = url.deletingPathExtension().lastPathComponent
                }
            }
        }
    }
    
    private func updateActionType() {
        actionType = .openFile(fileConfig)
    }
}

// MARK: - Open App Editor
struct OpenAppEditor: View {
    @Binding var actionType: MenuActionType
    @State private var appConfig: OpenAppConfig = OpenAppConfig()
    @State private var selectedAppName: String = "Select Application"
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Application Configuration")
                .font(.subheadline)
                .fontWeight(.medium)
            
            // Application path
            HStack {
                TextField("Application Path", text: $appConfig.applicationPath)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: appConfig.applicationPath) { _, _ in
                        updateActionType()
                    }
                
                Button("Choose App...") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    panel.canChooseFiles = true
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    panel.allowedContentTypes = [UTType.application]
                    
                    if panel.runModal() == .OK, let url = panel.url {
                        appConfig.applicationPath = url.path
                        // Extract bundle ID if possible
                        if let bundle = Bundle(url: url) {
                            appConfig.applicationBundleId = bundle.bundleIdentifier
                            selectedAppName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                                ?? url.deletingPathExtension().lastPathComponent
                        }
                        updateActionType()
                    }
                }
                .buttonStyle(.bordered)
            }
            
            if !appConfig.applicationPath.isEmpty {
                Text("Will launch: \(selectedAppName)")
                    .font(.caption)
                    .foregroundColor(.accentColor)
            } else {
                Text("Choose an application to launch.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .onAppear {
            if case .openApp(let config) = actionType {
                appConfig = config
                if !config.applicationPath.isEmpty {
                    let url = URL(fileURLWithPath: config.applicationPath)
                    selectedAppName = url.deletingPathExtension().lastPathComponent
                }
            }
        }
    }
    
    private func updateActionType() {
        actionType = .openApp(appConfig)
    }
}

// MARK: - Open URL Editor
struct OpenURLEditor: View {
    @Binding var actionType: MenuActionType
    @State private var urlString: String = ""
    @State private var isValidURL: Bool = true
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("URL Configuration")
                .font(.subheadline)
                .fontWeight(.medium)
            
            TextField("URL (e.g., https://example.com)", text: $urlString)
                .textFieldStyle(.roundedBorder)
                .onChange(of: urlString) { _, newValue in
                    // Validate URL format with scheme check
                    if newValue.isEmpty {
                        isValidURL = true
                    } else if let url = URL(string: newValue) {
                        // Check for http/https scheme or other valid schemes
                        let validSchemes = ["http", "https", "file", "mailto", "tel"]
                        isValidURL = url.scheme != nil && validSchemes.contains(url.scheme!.lowercased())
                    } else {
                        isValidURL = false
                    }
                    actionType = .openURL(newValue)
                }
            
            if !isValidURL && !urlString.isEmpty {
                Text("Please enter a valid URL with scheme (e.g., https://)")
                    .font(.caption)
                    .foregroundColor(.red)
            } else {
                Text("The URL will be opened in the default browser.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .onAppear {
            if case .openURL(let url) = actionType {
                urlString = url
            }
        }
    }
}

// MARK: - Screenshot Action Editor
struct ScreenshotActionEditor: View {
    @Binding var actionType: MenuActionType
    @State private var screenshotConfig: ScreenshotConfig = ScreenshotConfig()
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Screenshot Configuration")
                .font(.subheadline)
                .fontWeight(.medium)
            
            // Capture mode
            VStack(alignment: .leading, spacing: 4) {
                Text("Capture Mode")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Picker("Mode", selection: $screenshotConfig.captureMode) {
                    ForEach(ScreenshotConfig.CaptureMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: screenshotConfig.captureMode) { _, _ in
                    updateActionType()
                }
            }
            
            // Save folder
            HStack {
                TextField("Save To Folder", text: $screenshotConfig.saveToFolder)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: screenshotConfig.saveToFolder) { _, _ in
                        updateActionType()
                    }
                
                Button("Browse...") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    
                    if panel.runModal() == .OK, let url = panel.url {
                        screenshotConfig.saveToFolder = url.path
                        updateActionType()
                    }
                }
                .buttonStyle(.bordered)
            }
            
            // File name template
            VStack(alignment: .leading, spacing: 4) {
                Text("File Name Template")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                TextField("e.g., Screenshot_{timestamp}", text: $screenshotConfig.fileNameTemplate)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: screenshotConfig.fileNameTemplate) { _, _ in
                        updateActionType()
                    }
                
                Text("Use {timestamp} for date/time, {random} for random string")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            // Open after capture toggle
            Toggle("Open after capture", isOn: $screenshotConfig.openAfterCapture)
                .onChange(of: screenshotConfig.openAfterCapture) { _, _ in
                    updateActionType()
                }
            
            // Permission note
            HStack {
                Image(systemName: "exclamationmark.circle")
                    .foregroundColor(.orange)
                Text("Screen Recording permission may be required.")
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
        .onAppear {
            if case .captureScreenshot(let config) = actionType {
                screenshotConfig = config
            }
        }
    }
    
    private func updateActionType() {
        actionType = .captureScreenshot(screenshotConfig)
    }
}

// MARK: - Icon Picker View
struct IconPickerView: View {
    @Binding var selectedIcon: String
    @Environment(\.dismiss) var dismiss
    
    let commonIcons = [
        "star.fill", "heart.fill", "circle.fill", "square.fill", "triangle.fill",
        "checkmark", "xmark", "plus", "minus", "multiply",
        "arrow.right", "arrow.left", "arrow.up", "arrow.down",
        "arrow.right.circle", "arrow.left.circle", "arrow.up.circle", "arrow.down.circle",
        "pencil", "trash", "folder", "doc", "book",
        "person", "person.fill", "figure.walk", "figure.run",
        "car.fill", "bus.fill", "bicycle", "airplane",
        "house.fill", "building", "mappin", "globe",
        "phone.fill", "envelope.fill", "message.fill", "bell.fill",
        "gear", "wrench", "hammer", "paintbrush",
        "timer", "clock", "calendar", "alarm",
        "shield.fill", "lock.fill", "key.fill", "eye.fill",
        "play.fill", "pause.fill", "stop.fill", "backward.fill", "forward.fill",
        "speaker.wave.3.fill", "mic.fill", "camera.fill", "video.fill"
    ]
    
    let columns = [
        GridItem(.adaptive(minimum: 60))
    ]
    
    var body: some View {
        VStack(spacing: 16) {
            Text("Pick an Icon")
                .font(.title2)
                .fontWeight(.bold)
            
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(commonIcons, id: \.self) { icon in
                        Button(action: {
                            selectedIcon = icon
                            dismiss()
                        }) {
                            VStack {
                                Image(systemName: icon)
                                    .font(.system(size: 24))
                                    .foregroundColor(selectedIcon == icon ? .white : .accentColor)
                                    .frame(width: 50, height: 50)
                                    .background(selectedIcon == icon ? Color.accentColor : Color.clear)
                                    .cornerRadius(8)
                                
                                Text(icon.split(separator: ".").first.map(String.init) ?? icon)
                                    .font(.caption2)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            
            Button("Close") {
                dismiss()
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .frame(width: 500, height: 500)
    }
}

// Helper extension for focus detection
extension View {
    func onFocusChange(perform action: @escaping (Bool) -> Void) -> some View {
        self.background(
            FocusDetector(isFocused: { action($0) })
        )
    }
}

struct FocusDetector: NSViewRepresentable {
    let isFocused: (Bool) -> Void
    
    func makeNSView(context: Context) -> NSView {
        let view = FocusDetectorView()
        view.onFocusChange = isFocused
        return view
    }
    
    func updateNSView(_ nsView: NSView, context: Context) {}
    
    class FocusDetectorView: NSView {
        var onFocusChange: ((Bool) -> Void)?
        
        override func becomeFirstResponder() -> Bool {
            onFocusChange?(true)
            return super.becomeFirstResponder()
        }
        
        override func resignFirstResponder() -> Bool {
            onFocusChange?(false)
            return super.resignFirstResponder()
        }
    }
}

// MARK: - Shortcut Recorder View
struct ShortcutRecorderView: NSViewRepresentable {
    @Binding var isRecording: Bool
    @Binding var recordedShortcut: String
    
    func makeNSView(context: Context) -> NSView {
        let view = ShortcutCaptureView()
        view.onShortcutCaptured = { shortcut in
            recordedShortcut = shortcut
            isRecording = false
        }
        return view
    }
    
    func updateNSView(_ nsView: NSView, context: Context) {
        if let captureView = nsView as? ShortcutCaptureView {
            captureView.isCapturing = isRecording
        }
    }
    
    class ShortcutCaptureView: NSView {
        var isCapturing: Bool = false
        var onShortcutCaptured: ((String) -> Void)?
        var localMonitor: Any?
        
        override var acceptsFirstResponder: Bool { true }
        
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            setupMonitor()
        }
        
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                removeMonitor()
            }
        }
        
        func setupMonitor() {
            removeMonitor()
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
                guard let self = self, self.isCapturing else { return event }
                
                if event.type == .keyDown {
                    let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                    var components: [String] = []
                    
                    if modifiers.contains(.command) { components.append("Command") }
                    if modifiers.contains(.option) { components.append("Option") }
                    if modifiers.contains(.control) { components.append("Ctrl") }
                    if modifiers.contains(.shift) { components.append("Shift") }
                    
                    // Handle special keys by key code
                    var keyString: String?
                    switch event.keyCode {
                    case 123: keyString = "ArrowLeft"
                    case 124: keyString = "ArrowRight"
                    case 125: keyString = "ArrowDown"
                    case 126: keyString = "ArrowUp"
                    case 36: keyString = "Enter"
                    case 48: keyString = "Tab"
                    case 51: keyString = "Delete"
                    case 53: keyString = "Escape"
                    case 117: keyString = "ForwardDelete"
                    case 115: keyString = "Home"
                    case 119: keyString = "End"
                    case 116: keyString = "PageUp"
                    case 121: keyString = "PageDown"
                    case 122: keyString = "F1"
                    case 120: keyString = "F2"
                    case 99: keyString = "F3"
                    case 118: keyString = "F4"
                    case 96: keyString = "F5"
                    case 97: keyString = "F6"
                    case 98: keyString = "F7"
                    case 100: keyString = "F8"
                    case 101: keyString = "F9"
                    case 109: keyString = "F10"
                    case 103: keyString = "F11"
                    case 111: keyString = "F12"
                    default:
                        // Use characters for regular keys
                        if let chars = event.charactersIgnoringModifiers?.uppercased(), !chars.isEmpty {
                            keyString = chars
                        }
                    }
                    
                    if let key = keyString {
                        components.append(key)
                        let shortcut = components.joined(separator: "+")
                        self.onShortcutCaptured?(shortcut)
                        return nil
                    }
                }
                
                return nil
            }
        }
        
        func removeMonitor() {
            if let monitor = localMonitor {
                NSEvent.removeMonitor(monitor)
                localMonitor = nil
            }
        }
        
        deinit {
            removeMonitor()
        }
    }
}

// MARK: - Sub Item Shortcut Field
struct SubItemShortcutField: View {
    @Binding var subItem: MenuItemConfig
    @State private var isRecording = false
    @State private var shortcutText: String = ""
    
    var body: some View {
        HStack {
            TextField("Shortcut", text: $shortcutText)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
                .disabled(isRecording)
                .onChange(of: shortcutText) { _, newValue in
                    if let parsedShortcut = ShortcutConfig.parse(from: newValue) {
                        subItem.shortcut = parsedShortcut
                    } else if newValue.isEmpty {
                        subItem.shortcut = nil
                    }
                }
            
            Button(action: {
                isRecording.toggle()
                if isRecording {
                    shortcutText = ""
                }
            }) {
                Image(systemName: isRecording ? "record.circle.fill" : "record.circle")
                    .font(.system(size: 12))
                    .foregroundColor(isRecording ? .red : .accentColor)
            }
            .buttonStyle(.plain)
            .help("Click to record shortcut")
            .background(ShortcutRecorderView(isRecording: $isRecording, recordedShortcut: $shortcutText))
        }
        .onAppear {
            shortcutText = subItem.shortcut?.displayString ?? ""
        }
    }
}

// MARK: - Import Config Sheet
struct ImportConfigSheet: View {
    @Binding var importText: String
    let onImport: () -> Void
    let onCancel: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Import Configuration")
                .font(.title2)
                .fontWeight(.bold)
            
            Text("Paste JSON configuration or load from file:")
                .font(.caption)
                .foregroundColor(.secondary)
            
            TextEditor(text: $importText)
                .font(.system(.body, design: .monospaced))
                .border(Color.gray.opacity(0.3))
                .frame(minHeight: 300)
            
            HStack {
                Button {
                    loadFromFile()
                } label: {
                    Label("Load from File", systemImage: "doc.badge.arrow.down")
                }
                
                Button("Cancel", action: onCancel)
                
                Spacer()
                
                Button("Import", action: onImport)
                    .buttonStyle(.borderedProminent)
                    .disabled(importText.isEmpty)
            }
        }
        .padding()
        .frame(width: 600, height: 500)
    }
    
    private func loadFromFile() {
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [.json]
        openPanel.allowsMultipleSelection = false
        openPanel.title = "Load Configuration"
        openPanel.message = "Choose a configuration file to import"
        
        openPanel.begin { response in
            if response == .OK, let url = openPanel.url {
                do {
                    let content = try String(contentsOf: url, encoding: .utf8)
                    importText = content
                } catch {
                    print("Failed to load file: \(error)")
                }
            }
        }
    }
}

// MARK: - Export Config Sheet
struct ExportConfigSheet: View {
    @Binding var exportText: String
    let onClose: () -> Void
    @State private var saved = false
    
    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "doc.badge.arrow.up")
                .font(.system(size: 64))
                .foregroundColor(.accentColor)
            
            Text("Export Configuration")
                .font(.title2)
                .fontWeight(.bold)
            
            if exportText.isEmpty || exportText == "[]" {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 48))
                        .foregroundColor(.orange)
                    Text("No menu items to export")
                        .font(.headline)
                    Text("Create some menu items first, then save and export.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            } else {
                VStack(spacing: 8) {
                    Text("Ready to export \(exportText.count) characters")
                        .font(.body)
                        .foregroundColor(.secondary)
                    
                    if saved {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("Configuration saved successfully!")
                                .foregroundColor(.green)
                        }
                        .padding()
                    }
                }
            }
            
            HStack(spacing: 16) {
                Button("Cancel") {
                    onClose()
                }
                .keyboardShortcut(.escape, modifiers: [])
                
                Button {
                    saveToFile()
                } label: {
                    Label("Save to File", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .disabled(exportText.isEmpty || exportText == "[]")
                .keyboardShortcut(.return, modifiers: [])
            }
        }
        .padding(32)
        .frame(width: 500, height: 350)
    }
    
    private func saveToFile() {
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.json]
        savePanel.nameFieldStringValue = "wheelcmd-config.json"
        savePanel.title = "Save Configuration"
        savePanel.message = "Choose where to save the configuration file"
        
        savePanel.begin { response in
            if response == .OK, let url = savePanel.url {
                do {
                    try exportText.write(to: url, atomically: true, encoding: .utf8)
                    saved = true
                    
                    // Auto-close after 1.5 seconds
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        onClose()
                    }
                } catch {
                    print("Failed to save file: \(error)")
                }
            }
        }
    }
}

#Preview {
    MenuTableEditorView()
}

