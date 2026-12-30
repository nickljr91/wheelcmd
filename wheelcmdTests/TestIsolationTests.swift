//
//  TestIsolationTests.swift
//  wheelcmdTests
//
//  Guards that a test run can't touch the user's own wheelcmd settings. The tests run
//  inside the real app, so before this existed they reset the user's capture app,
//  hotkeys and menu-bar options.
//

import XCTest
@testable import wheelcmd

@MainActor
final class TestIsolationTests: XCTestCase {

    func testRunIsDetected() {
        XCTAssertTrue(TestEnvironment.isRunningTests)
        XCTAssertFalse(AppDefaults.store === UserDefaults.standard)
    }

    func testChangingASettingLeavesTheUsersPreferencesAlone() throws {
        let key = "captureProvider"
        let domain = try XCTUnwrap(Bundle.main.bundleIdentifier)
        let real = { UserDefaults.standard.persistentDomain(forName: domain)?[key] as? String }
        let settings = AppSettings.shared
        let before = real()
        defer { settings.resetCaptureProviderSettings() }

        // Two different values, so at least one differs from whatever the user has.
        for provider in [CaptureProvider.shottr, .snagit] {
            settings.captureProvider = provider
            XCTAssertEqual(AppDefaults.store.string(forKey: key), provider.rawValue)
            XCTAssertEqual(real(), before)
        }
    }

    func testMenuFileIsNotTheUsersOwn() throws {
        let support = try XCTUnwrap(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
        XCTAssertFalse(ConfigurationManager.shared.configFileURL.path.hasPrefix(support.path))
    }
}
