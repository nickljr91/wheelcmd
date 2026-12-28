//
//  AppConfigurationView.swift
//  wheelcmd
//
//  Unified view for managing global and per-app menu configurations
//

import SwiftUI

// MARK: - App Icon View
struct AppIconView: View {
    let appContext: AppContext?
    let size: CGFloat
    
    init(_ appContext: AppContext?, size: CGFloat = 20) {
        self.appContext = appContext
        self.size = size
    }
    
    var body: some View {
        if let context = appContext, let nsImage = context.getAppIcon() {
            Image(nsImage: nsImage)
                .resizable()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "app.fill")
                .resizable()
                .frame(width: size, height: size)
                .foregroundColor(.accentColor)
        }
    }
}

struct AppConfigurationView: View {
    @ObservedObject var configManager = ConfigurationManager.shared
    @ObservedObject var appContextDetector = AppContextDetector.shared
    @State private var selectedBundleId: String?
    @State private var showingAddApp = false
    @State private var showingRemoveConfirmation = false
    @State private var errorMessage: String?
    @State private var showPreview = true

    /// Sentinel tag for the "Global" sidebar row (selectedBundleId == nil).
    private let globalTag = "__wheelcmd_global__"

    /// Bridges the native `List` selection (non-optional tag) to `selectedBundleId`
    /// (nil == Global).
    private var sidebarSelection: Binding<String?> {
        Binding(
            get: { selectedBundleId ?? globalTag },
            set: { selectedBundleId = ($0 == globalTag) ? nil : $0 }
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left panel: App list
            VStack(alignment: .leading, spacing: 0) {
                // Header
                HStack {
                    Text("Apps")
                        .font(.headline)
                    Spacer()
                    Button(action: { showingAddApp = true }) {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.bordered)
                    .help("Add app-specific configuration")
                }
                .padding()

                Divider()

                // App list with native sidebar selection
                List(selection: sidebarSelection) {
                    Section {
                        AppListRow(
                            appContext: .global,
                            itemCount: configManager.completeConfiguration.globalMenuItems.count
                        )
                        .tag(globalTag)
                    }

                    Section("App-Specific") {
                        ForEach(configManager.getConfiguredApps()) { appConfig in
                            AppListRow(
                                appContext: AppContext(bundleIdentifier: appConfig.bundleIdentifier, appName: appConfig.appName),
                                itemCount: appConfig.menuItems.count
                            )
                            .tag(appConfig.bundleIdentifier)
                            .contextMenu {
                                Button("Remove", role: .destructive) {
                                    removeAppConfig(appConfig.bundleIdentifier)
                                }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)

                Divider()
                
                // Current app info
                VStack(alignment: .leading, spacing: 4) {
                    Text("Current Active App:")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    HStack {
                        AppIconView(appContextDetector.currentContext, size: 16)
                        Text(appContextDetector.currentContext.displayName)
                            .font(.caption)
                            .lineLimit(1)
                    }
                }
                .padding()
            }
            .frame(width: 250)
            .background(Color(.windowBackgroundColor).opacity(0.5))
            
            Divider()
            
            // Middle panel: Config editor
            if let bundleId = selectedBundleId,
               let appConfig = configManager.getAppConfiguration(bundleIdentifier: bundleId) {
                AppConfigEditorView(
                    appConfig: appConfig,
                    onSave: { updatedConfig in
                        do {
                            try configManager.setAppConfiguration(updatedConfig)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    },
                    onRemove: {
                        showingRemoveConfirmation = true
                    },
                    showPreview: $showPreview
                )
            } else {
                // Show global config editor (full table editor)
                GlobalConfigEditorView(showPreview: $showPreview)
            }
            
            // Right panel: Preview (if enabled)
            if showPreview {
                Divider()
                RadialMenuPreview(selectedBundleId: selectedBundleId)
                    .frame(width: 400)
                    .transition(.move(edge: .trailing))
            }
        }
        .frame(
            minWidth: showPreview ? 1400 : 800,
            idealWidth: showPreview ? 1400 : 800,
            minHeight: 700
        )
        .animation(.easeInOut(duration: 0.3), value: showPreview)
        .onAppear {
            // Set window size on initial appearance if preview is shown
            if showPreview {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    resizeWindow(width: 1400, animated: false)
                }
            }
        }
        .onChange(of: showPreview) { oldValue, newValue in
            // Resize window when preview toggles
            let targetWidth: CGFloat = newValue ? 1400 : 800
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                resizeWindow(width: targetWidth, animated: true)
            }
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
        .alert("Remove App Configuration", isPresented: $showingRemoveConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Remove", role: .destructive) {
                if let bundleId = selectedBundleId {
                    removeAppConfig(bundleId)
                    selectedBundleId = nil
                }
            }
        } message: {
            Text("Are you sure you want to remove this app-specific configuration? The app will use global menus instead.")
        }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            if let error = errorMessage {
                Text(error)
            }
        }
    }
    
    private func resizeWindow(width: CGFloat, animated: Bool) {
        if let window = NSApp.windows.first(where: { $0.isKeyWindow || $0.title.contains("Configuration") || $0.title.contains("Settings") }) {
            let currentFrame = window.frame
            let height = max(currentFrame.height, 700)
            let widthDifference = width - currentFrame.width
            
            var newFrame = currentFrame
            newFrame.size.width = width
            newFrame.size.height = height
            newFrame.origin.x -= widthDifference / 2 // Center the resize
            
            window.setFrame(newFrame, display: true, animate: animated)
        }
    }
    
    private func removeAppConfig(_ bundleId: String) {
        do {
            try configManager.removeAppConfiguration(bundleIdentifier: bundleId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - App List Row
struct AppListRow: View {
    let appContext: AppContext
    var itemCount: Int = 0

    var body: some View {
        HStack {
            AppIconView(appContext, size: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(appContext.appName)
                    .font(.system(size: 13))
                    .lineLimit(1)

                if !appContext.bundleIdentifier.isEmpty && !appContext.isGlobal {
                    Text(appContext.bundleIdentifier)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Text("\(itemCount)")
                .font(.caption2)
                .foregroundColor(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.secondary.opacity(0.2)))
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Global Config Editor View (Full Table Editor for Global Menus)
struct GlobalConfigEditorView: View {
    @ObservedObject var configManager = ConfigurationManager.shared
    @Binding var showPreview: Bool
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
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: "globe")
                            .foregroundColor(.accentColor)
                        Text("Global Configuration")
                            .font(.headline)
                    }
                    Text("These settings apply to all apps without app-specific configuration.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                
                Button(action: { showPreview.toggle() }) {
                    Label("Preview", systemImage: showPreview ? "sidebar.right" : "sidebar.right")
                }
                .buttonStyle(.bordered)
                .help(showPreview ? "Hide Preview" : "Show Preview")
                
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
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Dismiss") {
                        errorMessage = nil
                    }
                    .font(.caption)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.1))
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
        .frame(maxWidth: .infinity)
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
                    if let index = configManager.menuItems.firstIndex(where: { $0.id == updatedItem.id }) {
                        configManager.menuItems[index] = updatedItem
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
            ToastManager.shared.show("Changes saved successfully")
        } catch {
            errorMessage = "Failed to save: \(error.localizedDescription)"
            ToastManager.shared.show("Failed to save changes", type: .error)
        }
    }
}

// MARK: - App Config Editor View
struct AppConfigEditorView: View {
    @State var appConfig: AppMenuConfig
    let onSave: (AppMenuConfig) -> Void
    let onRemove: () -> Void
    @Binding var showPreview: Bool
    
    @ObservedObject var configManager = ConfigurationManager.shared
    @State private var showingAddItem = false
    @State private var editingItem: MenuItemConfig?
    @State private var selectedItemId: UUID?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        AppIconView(AppContext(bundleIdentifier: appConfig.bundleIdentifier, appName: appConfig.appName), size: 20)
                        Text(appConfig.appName)
                            .font(.headline)
                    }

                    Text(appConfig.bundleIdentifier)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Button(action: { showPreview.toggle() }) {
                    Label("Preview", systemImage: showPreview ? "sidebar.right" : "sidebar.right")
                }
                .buttonStyle(.bordered)
                .help(showPreview ? "Hide Preview" : "Show Preview")
                
                Button("Remove", role: .destructive) {
                    onRemove()
                }
                .buttonStyle(.bordered)
                
                Button("Save Changes") {
                    onSave(appConfig)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            
            Divider()

            // Custom menu editor
            customMenuTableEditorView
        }
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $showingAddItem) {
            MenuItemEditorSheet(
                item: MenuItemConfig(label: "New Item", icon: "star.fill", order: appConfig.menuItems.count),
                onSave: { newItem in
                    appConfig.menuItems.append(newItem)
                    showingAddItem = false
                }
            )
        }
        .sheet(item: $editingItem) { item in
            MenuItemEditorSheet(
                item: item,
                onSave: { updatedItem in
                    if let index = appConfig.menuItems.firstIndex(where: { $0.id == updatedItem.id }) {
                        appConfig.menuItems[index] = updatedItem
                    } else {
                        var newItems = appConfig.menuItems
                        for parentIndex in newItems.indices {
                            if let subIndex = newItems[parentIndex].subItems.firstIndex(where: { $0.id == updatedItem.id }) {
                                newItems[parentIndex].subItems[subIndex] = updatedItem
                                break
                            }
                        }
                        appConfig.menuItems = newItems
                    }
                    editingItem = nil
                }
            )
        }
    }

    // Custom menu table editor - same format as MenuTableEditorView
    @ViewBuilder
    private var customMenuTableEditorView: some View {
        if appConfig.menuItems.isEmpty {
            VStack(spacing: 12) {
                Text("No custom items configured")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .italic()

                Button("Copy from Global") {
                    appConfig.menuItems = configManager.completeConfiguration.globalMenuItems
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxHeight: .infinity)
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 0) {
                MenuTableView(
                    menuItems: $appConfig.menuItems,
                    selectedItemId: $selectedItemId,
                    onEdit: { item in editingItem = item },
                    onDelete: { id in deleteItem(id) },
                    onDeleteSubItem: { parentId, subItemId in deleteSubItem(parentId: parentId, subItemId: subItemId) },
                    onMoveSubItem: { parentId, subItem, moveUp in moveSubItem(parentId: parentId, subItem: subItem, moveUp: moveUp) },
                    onMove: moveItems,
                    onMoveToSubMenu: { itemId, parentId in
                        guard let parentIndex = appConfig.menuItems.firstIndex(where: { $0.id == parentId }) else { return }
                        let parentLabel = appConfig.menuItems[parentIndex].label
                        let success = MenuItemOperations.moveItemToSubMenu(itemId: itemId, parentId: parentId, in: &appConfig.menuItems)
                        if success {
                            ToastManager.shared.show("Item moved to \(parentLabel) sub-menu")
                        } else {
                            ToastManager.shared.show("Couldn't move this item")
                        }
                    },
                    onPromoteToMain: { subItemId, fromParentId in
                        let success = MenuItemOperations.promoteSubItemToMain(subItemId: subItemId, fromParentId: fromParentId, in: &appConfig.menuItems)
                        if success {
                            ToastManager.shared.show("Item promoted to main menu")
                        } else {
                            ToastManager.shared.show("Couldn't promote this item")
                        }
                    },
                    getAvailableParents: { id in MenuItemOperations.getAvailableParents(excluding: id, from: appConfig.menuItems) }
                )

                Divider()

                // Action buttons
                HStack {
                    Button(action: { showingAddItem = true }) {
                        Label("Add Item", systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)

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

                    Button(action: {
                        appConfig.menuItems = configManager.completeConfiguration.globalMenuItems
                    }) {
                        Label("Copy from Global", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
            }
        }
    }
    
    private func deleteItem(_ id: UUID) {
        MenuItemOperations.deleteItem(id: id, from: &appConfig.menuItems)
        if selectedItemId == id {
            selectedItemId = nil
        }
    }

    private func deleteSubItem(parentId: UUID, subItemId: UUID) {
        MenuItemOperations.deleteSubItem(parentId: parentId, subItemId: subItemId, from: &appConfig.menuItems)
    }

    private func moveItemUp() {
        guard let selectedId = selectedItemId else { return }
        MenuItemOperations.moveItemUp(id: selectedId, in: &appConfig.menuItems)
    }

    private func moveItemDown() {
        guard let selectedId = selectedItemId else { return }
        MenuItemOperations.moveItemDown(id: selectedId, in: &appConfig.menuItems)
    }

    private func moveItems(from source: IndexSet, to destination: Int) {
        MenuItemOperations.reorderItems(from: source, to: destination, in: &appConfig.menuItems)
    }

    private func moveSubItem(parentId: UUID, subItem: MenuItemConfig, moveUp: Bool) {
        MenuItemOperations.moveSubItem(parentId: parentId, subItemId: subItem.id, moveUp: moveUp, in: &appConfig.menuItems)
    }
}

// MARK: - Custom Menu Item Row (same as MenuItemRow)
// MARK: - Add App Config Sheet
struct AddAppConfigSheet: View {
    let onAdd: (AppContext) -> Void
    let onCancel: () -> Void
    
    @ObservedObject var appContextDetector = AppContextDetector.shared
    @State private var selectedApp: AppContext?
    @State private var customBundleId = ""
    @State private var customAppName = ""
    @State private var selectedTab = 0 // 0: Running, 1: All Apps, 2: Custom
    @State private var searchText = ""
    @State private var allApps: [AppContext] = []
    @State private var isLoadingApps = false
    
    var runningApps: [AppContext] {
        appContextDetector.getRecentApps()
    }
    
    var filteredAllApps: [AppContext] {
        if searchText.isEmpty {
            return allApps
        }
        return allApps.filter { 
            $0.appName.localizedCaseInsensitiveContains(searchText) ||
            $0.bundleIdentifier.localizedCaseInsensitiveContains(searchText)
        }
    }
    
    var body: some View {
        VStack(spacing: 16) {
            Text("Add App Configuration")
                .font(.title2)
                .fontWeight(.bold)
            
            Text("Select an app to create app-specific menu configuration:")
                .font(.body)
                .foregroundColor(.secondary)
            
            Picker("", selection: $selectedTab) {
                Text("Running Apps").tag(0)
                Text("All Apps").tag(1)
                Text("Custom").tag(2)
            }
            .pickerStyle(.segmented)
            .frame(width: 350)
            .onChange(of: selectedTab) { _, newValue in
                if newValue == 1 && allApps.isEmpty {
                    loadAllApps()
                }
            }
            
            if selectedTab == 2 {
                // Custom entry
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Bundle Identifier", text: $customBundleId)
                        .textFieldStyle(.roundedBorder)
                    
                    TextField("App Name", text: $customAppName)
                        .textFieldStyle(.roundedBorder)
                }
                .frame(width: 350)
            } else {
                // Search field for All Apps
                if selectedTab == 1 {
                    TextField("Search apps...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 350)
                }
                
                // App list
                if isLoadingApps && selectedTab == 1 {
                    ProgressView("Loading applications...")
                        .frame(height: 250)
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            let apps = selectedTab == 0 ? runningApps : filteredAllApps
                            ForEach(apps, id: \.bundleIdentifier) { app in
                                HStack {
                                    AppIconView(app, size: 24)
                                    
                                    VStack(alignment: .leading) {
                                        Text(app.appName)
                                            .foregroundColor(selectedApp?.bundleIdentifier == app.bundleIdentifier ? .white : .primary)
                                        Text(app.bundleIdentifier)
                                            .font(.caption)
                                            .foregroundColor(selectedApp?.bundleIdentifier == app.bundleIdentifier ? .white.opacity(0.8) : .secondary)
                                    }
                                    
                                    Spacer()
                                }
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: Theme.Radius.small)
                                        .fill(selectedApp?.bundleIdentifier == app.bundleIdentifier ? Color.accentColor : Color.clear)
                                )
                                .onTapGesture {
                                    selectedApp = app
                                }
                            }
                            
                            if apps.isEmpty {
                                Text(selectedTab == 0 ? "No running apps found" : "No apps found")
                                    .foregroundColor(.secondary)
                                    .padding()
                            }
                        }
                        .padding(.horizontal)
                    }
                    .frame(height: 250)
                    .border(Color.gray.opacity(0.3))
                }
            }
            
            HStack {
                Button("Cancel") {
                    onCancel()
                }
                
                Spacer()
                
                Button("Add") {
                    if selectedTab == 2 && !customBundleId.isEmpty && !customAppName.isEmpty {
                        let context = AppContext(bundleIdentifier: customBundleId, appName: customAppName)
                        onAdd(context)
                    } else if let app = selectedApp {
                        onAdd(app)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedTab == 2 ? (customBundleId.isEmpty || customAppName.isEmpty) : selectedApp == nil)
            }
        }
        .padding()
        .frame(width: 450, height: 500)
    }
    
    private func loadAllApps() {
        isLoadingApps = true
        DispatchQueue.global(qos: .userInitiated).async {
            let apps = appContextDetector.getAllInstalledApps()
            DispatchQueue.main.async {
                allApps = apps
                isLoadingApps = false
            }
        }
    }
}

#Preview {
    AppConfigurationView()
}
