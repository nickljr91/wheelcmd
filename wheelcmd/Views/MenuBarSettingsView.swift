//
//  MenuBarSettingsView.swift
//  wheelcmd
//
//  Settings for the menu-bar collapse feature: the on/off switch, auto-collapse
//  delay, and the favourites picker (up to `AppSettings.menuBarFavouritesLimit`
//  apps that stay visible while everything else is tucked away).
//

import SwiftUI
import AppKit

struct MenuBarSettingsView: View {
    @ObservedObject var appSettings = AppSettings.shared
    @ObservedObject var manager = MenuBarCollapseManager.shared

    @State private var detectedApps: [MenuBarApp] = []
    @State private var accessibilityGranted = AXIsProcessTrusted()
    @State private var capHint = false

    private let limit = AppSettings.menuBarFavouritesLimit
    private let autoCollapseOptions: [(label: String, seconds: Int)] = [
        ("Never", 0), ("5 seconds", 5), ("10 seconds", 10), ("30 seconds", 30), ("1 minute", 60),
    ]

    var body: some View {
        Form {
            Section("Collapse") {
                Toggle("Collapse menu bar items", isOn: $appSettings.menuBarCollapseEnabled)
                    .toggleStyle(.switch)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Adds a thin divider and a ‹ chevron to the menu bar. Items to the left of the divider hide when collapsed; click the chevron to peek at them.")
                    Text("You can still ⌘-drag any item across the divider yourself.")
                }
                .font(.caption)
                .foregroundColor(.secondary)

                if appSettings.menuBarCollapseEnabled {
                    Picker("Clicking the chevron", selection: $appSettings.menuBarChevronShowsList) {
                        Text("Lists hidden items to pick from").tag(true)
                        Text("Expands the hidden section").tag(false)
                    }
                    .pickerStyle(.menu)
                    if appSettings.menuBarChevronShowsList {
                        Text("Recommended on MacBooks with a camera housing: picking an item from the list opens its menu directly, so the bar never overflows behind the notch.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Picker("Auto-collapse after", selection: $appSettings.menuBarAutoCollapseSeconds) {
                        ForEach(autoCollapseOptions, id: \.seconds) { option in
                            Text(option.label).tag(option.seconds)
                        }
                    }
                    .pickerStyle(.menu)

                    LabeledContent("Right now") {
                        HStack(spacing: Theme.Spacing.tight) {
                            Text(manager.isCollapsed ? "Collapsed" : "Expanded")
                                .foregroundColor(.secondary)
                            Button(manager.isCollapsed ? "Expand" : "Collapse") {
                                manager.toggle()
                            }
                        }
                    }
                }
            }

            Section {
                if !accessibilityGranted {
                    accessibilityWarning
                }

                if detectedApps.isEmpty {
                    Text("No third-party menu bar items detected. Apps that show an icon in the menu bar will appear here.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(detectedApps) { app in
                        favouriteRow(app)
                    }
                }

                // Favourites that aren't running right now still count toward the cap.
                let missing = appSettings.menuBarFavouriteBundleIDs.filter { id in
                    !detectedApps.contains { $0.bundleID == id }
                }
                ForEach(missing, id: \.self) { bundleID in
                    HStack(spacing: Theme.Spacing.row) {
                        Image(systemName: "app.dashed")
                            .foregroundColor(.secondary)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.displayName(forBundleID: bundleID))
                            Text("Not in the menu bar right now")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Remove") { appSettings.removeMenuBarFavourite(bundleID) }
                    }
                }

                if capHint {
                    Label("You can pick up to \(limit) favourites. Unpin one to add another.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundColor(.orange)
                }

                HStack(spacing: Theme.Spacing.tight) {
                    Button("Refresh list") { refresh() }
                    Spacer()
                    if manager.isArranging {
                        ProgressView().controlSize(.small)
                        Text("Arranging…").font(.caption).foregroundColor(.secondary)
                    } else if let result = manager.lastArrangeResult {
                        Text(Self.describe(result))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Button("Apply to menu bar") {
                        Task { await manager.arrangeFavourites() }
                    }
                    .disabled(!appSettings.menuBarCollapseEnabled || manager.isArranging || !accessibilityGranted)
                }
            } header: {
                Text("Favourites (\(appSettings.menuBarFavouriteBundleIDs.count)/\(limit))")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Favourites stay visible while the menu bar is collapsed; everything else is moved into the hidden section. wheelcmd ⌘-drags the items for you — the pointer jumps briefly while it does.")
                    Text("New menu bar items appear in the hidden section by default. System items (Wi-Fi, battery, clock) aren't affected.")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Menu Bar")
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityGranted = AXIsProcessTrusted()
            refresh()
        }
        .onChange(of: appSettings.menuBarFavouriteBundleIDs) { _, _ in
            capHint = false
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func favouriteRow(_ app: MenuBarApp) -> some View {
        let isFavourite = appSettings.isMenuBarFavourite(app.bundleID)
        let atCap = !appSettings.canAddMenuBarFavourite
        HStack(spacing: Theme.Spacing.row) {
            if let icon = app.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "app")
                    .frame(width: 20)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(app.appName)
                if app.itemCount > 1 {
                    Text("\(app.itemCount) menu bar items")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { isFavourite },
                set: { wantsFavourite in
                    if wantsFavourite {
                        capHint = (appSettings.toggleMenuBarFavourite(app.bundleID) == nil)
                    } else {
                        appSettings.removeMenuBarFavourite(app.bundleID)
                    }
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .disabled(!isFavourite && atCap)
            .help(!isFavourite && atCap ? "Unpin a favourite to add another" : "Keep \(app.appName) visible when collapsed")
        }
        .opacity(!isFavourite && atCap ? 0.6 : 1)
    }

    private var accessibilityWarning: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.tight) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Accessibility access is needed to move items into place.")
                    .font(.caption)
                Text("You can still pick favourites and ⌘-drag items across the divider yourself.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("Enable…") {
                (NSApp.delegate as? AppDelegate)?.promptForAccessibility()
            }
        }
    }

    // MARK: - Helpers

    private func refresh() {
        Task {
            let items = await MenuBarItemScanner.scan()
            detectedApps = MenuBarItemScanner.apps(from: items)
        }
    }

    private static func describe(_ result: MenuBarCollapseManager.ArrangeResult) -> String {
        switch result {
        case .notEnabled: return "Turn on collapse first"
        case .needsAccessibility: return "Needs Accessibility access"
        case .layoutUnavailable: return "Couldn't locate the divider on screen"
        case .done(let moved): return moved == 0 ? "Already arranged" : "Moved \(moved) item\(moved == 1 ? "" : "s")"
        case .stalled(let moved): return "Couldn't move every item (moved \(moved))"
        }
    }

    private static func displayName(forBundleID bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }
}

#Preview {
    MenuBarSettingsView()
}
