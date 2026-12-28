//
//  AppMenuConfiguration.swift
//  wheelcmd
//
//  Configuration model for global and per-app menus
//

import Foundation

// MARK: - Per-App Menu Configuration
/// Represents menu configuration for a specific app
struct AppMenuConfig: Codable, Equatable, Identifiable {
    var id: String { bundleIdentifier }

    /// The bundle identifier of the app (e.g., "com.apple.Safari")
    var bundleIdentifier: String

    /// Display name of the app
    var appName: String

    /// Custom menu items for this app
    var menuItems: [MenuItemConfig]

    init(
        bundleIdentifier: String,
        appName: String,
        menuItems: [MenuItemConfig] = []
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.menuItems = menuItems
    }

    // Backward compatibility: old JSON may contain removed inheritance fields
    private enum CodingKeys: String, CodingKey {
        case bundleIdentifier, appName, menuItems
        case inheritFromGlobal, overrides, excludedItemIds, additionalItems
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleIdentifier = try container.decode(String.self, forKey: .bundleIdentifier)
        appName = try container.decode(String.self, forKey: .appName)
        menuItems = try container.decodeIfPresent([MenuItemConfig].self, forKey: .menuItems) ?? []
        // Legacy fields are silently discarded
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bundleIdentifier, forKey: .bundleIdentifier)
        try container.encode(appName, forKey: .appName)
        try container.encode(menuItems, forKey: .menuItems)
    }
}

// MARK: - Complete Menu Configuration
/// Complete configuration containing global and per-app menus
struct CompleteMenuConfiguration: Codable, Equatable {
    /// Version for migration support
    var version: Int

    /// Global menu items (default for all apps)
    var globalMenuItems: [MenuItemConfig]

    /// Per-app configurations
    var appConfigurations: [AppMenuConfig]

    /// Configuration metadata
    var lastModified: Date

    init(
        version: Int = 2,
        globalMenuItems: [MenuItemConfig] = [],
        appConfigurations: [AppMenuConfig] = [],
        lastModified: Date = Date()
    ) {
        self.version = version
        self.globalMenuItems = globalMenuItems
        self.appConfigurations = appConfigurations
        self.lastModified = lastModified
    }

    // MARK: - Helper Methods

    /// Gets the configuration for a specific app, or nil if not configured
    func getAppConfig(for bundleIdentifier: String) -> AppMenuConfig? {
        return appConfigurations.first { $0.bundleIdentifier == bundleIdentifier }
    }

    /// Creates a new app configuration
    mutating func createAppConfig(bundleIdentifier: String, appName: String) -> AppMenuConfig {
        let config = AppMenuConfig(
            bundleIdentifier: bundleIdentifier,
            appName: appName
        )
        appConfigurations.append(config)
        return config
    }

    /// Updates or adds an app configuration
    mutating func setAppConfig(_ config: AppMenuConfig) {
        if let index = appConfigurations.firstIndex(where: { $0.bundleIdentifier == config.bundleIdentifier }) {
            appConfigurations[index] = config
        } else {
            appConfigurations.append(config)
        }
        lastModified = Date()
    }

    /// Removes an app-specific configuration (app will use global menus)
    mutating func removeAppConfig(for bundleIdentifier: String) {
        appConfigurations.removeAll { $0.bundleIdentifier == bundleIdentifier }
        lastModified = Date()
    }
}

// MARK: - Menu Resolution Result
/// Result of menu resolution for a specific app context
struct ResolvedMenuConfiguration {
    /// The resolved menu items
    let menuItems: [MenuItemConfig]

    /// The source of the configuration (global or app-specific)
    let source: ConfigurationSource

    /// The app context this was resolved for
    let context: AppContext

    enum ConfigurationSource {
        case global
        case appSpecific(String) // bundle identifier
    }

    var sourceDescription: String {
        switch source {
        case .global:
            return "Global"
        case .appSpecific(let bundleId):
            return "Custom (\(bundleId))"
        }
    }
}

// MARK: - Menu Resolver
/// Resolves menus based on app context
class MenuResolver {
    private let configuration: CompleteMenuConfiguration

    init(configuration: CompleteMenuConfiguration) {
        self.configuration = configuration
    }

    /// Resolves the menu configuration for the given app context
    func resolve(for context: AppContext) -> ResolvedMenuConfiguration {
        // If global context, use global
        if context.isGlobal {
            return ResolvedMenuConfiguration(
                menuItems: configuration.globalMenuItems.sorted { $0.order < $1.order },
                source: .global,
                context: context
            )
        }

        // Check for app-specific configuration
        guard let appConfig = configuration.getAppConfig(for: context.bundleIdentifier) else {
            // No app-specific config, use global
            return ResolvedMenuConfiguration(
                menuItems: configuration.globalMenuItems.sorted { $0.order < $1.order },
                source: .global,
                context: context
            )
        }

        // Use app-specific menus; fall back to global if empty
        let items = appConfig.menuItems.isEmpty
            ? configuration.globalMenuItems
            : appConfig.menuItems
        return ResolvedMenuConfiguration(
            menuItems: items.sorted { $0.order < $1.order },
            source: .appSpecific(context.bundleIdentifier),
            context: context
        )
    }
}

// MARK: - Legacy Configuration Detection
/// Utility for detecting and migrating legacy configurations
struct ConfigurationMigrator {

    /// Checks if the given JSON data is in legacy format (array of MenuItemConfig)
    /// Uses efficient JSON structure check instead of full decoding
    static func isLegacyFormat(data: Data) -> Bool {
        do {
            // Parse JSON to check its structure
            let json = try JSONSerialization.jsonObject(with: data, options: [])

            // Legacy format is an array, new format is an object with "version" key
            if let dict = json as? [String: Any] {
                // If it's a dictionary with "version" key, it's new format
                return !dict.keys.contains("version")
            } else if json is [[String: Any]] {
                // If it's an array of objects, it's legacy format
                return true
            }
            return false
        } catch {
            return false
        }
    }

    /// Migrates legacy configuration (array of MenuItemConfig) to new format
    static func migrateLegacyConfig(data: Data) throws -> CompleteMenuConfiguration {
        let decoder = JSONDecoder()
        let legacyItems = try decoder.decode([MenuItemConfig].self, from: data)

        // Create new configuration with legacy items as global menus
        let newConfig = CompleteMenuConfiguration(
            version: 2,
            globalMenuItems: legacyItems,
            appConfigurations: [],
            lastModified: Date()
        )

        return newConfig
    }

    /// Attempts to load and migrate configuration from data
    static func loadConfiguration(from data: Data) throws -> CompleteMenuConfiguration {
        let decoder = JSONDecoder()

        // First try new format
        do {
            return try decoder.decode(CompleteMenuConfiguration.self, from: data)
        } catch {
            // Try legacy format migration
            if isLegacyFormat(data: data) {
                return try migrateLegacyConfig(data: data)
            }
            throw error
        }
    }
}
