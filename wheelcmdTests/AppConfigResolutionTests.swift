//
//  AppConfigResolutionTests.swift
//  wheelcmdTests
//
//  Verifies which wheel is shown for apps with and without a per-app config.
//

import XCTest
@testable import wheelcmd

final class AppConfigResolutionTests: XCTestCase {

    private let configManager = ConfigurationManager.shared
    private let appContext = AppContext(bundleIdentifier: "com.example.app", appName: "Example App")

    override func setUp() {
        super.setUp()
        isTestMode = true

        // A config with one global item and a per-app config for com.example.app.
        let globalItem = MenuItemConfig(label: "Global Item", icon: "globe", order: 0)
        let appItem = MenuItemConfig(label: "App Item", icon: "app", order: 0)
        let appConfig = AppMenuConfig(
            bundleIdentifier: "com.example.app",
            appName: "Example App",
            menuItems: [appItem]
        )
        configManager.completeConfiguration = CompleteMenuConfiguration(
            version: 2,
            globalMenuItems: [globalItem],
            appConfigurations: [appConfig],
            lastModified: Date()
        )
    }

    override func tearDown() {
        isTestMode = false
        super.tearDown()
    }

    func testAppWithConfig_ResolvesToAppSpecificWheel() {
        configManager.resolveMenus(for: appContext)

        XCTAssertEqual(configManager.resolutionSource, "Custom (com.example.app)")
        XCTAssertEqual(configManager.resolvedMenuItems.map { $0.label }, ["App Item"])
    }

    func testAppWithoutConfig_ResolvesToGlobalWheel() {
        configManager.resolveMenus(for: AppContext(bundleIdentifier: "com.example.other", appName: "Other App"))

        XCTAssertEqual(configManager.resolvedMenuItems.map { $0.label }, ["Global Item"])
    }
}
