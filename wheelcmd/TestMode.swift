//
//  TestMode.swift
//  wheelcmd
//
//  Global test mode flag to prevent disk writes and external operations during testing
//

import Foundation

/// Global test mode flag - when true, prevents disk writes, API calls, and other external operations during testing
#if DEBUG
var isTestMode: Bool = false
#else
let isTestMode: Bool = false
#endif

/// Detects a test run from the moment the process launches.
///
/// `isTestMode` is only switched on inside a test's `setUp`, which is too late to protect
/// anything the app reads or writes at launch. Tests run inside the real app (same bundle
/// id), so without this they would share the user's own preferences and menu file.
enum TestEnvironment {
    /// True when hosting unit tests, or when launched by a UI test (`--uitesting`).
    static let isRunningTests: Bool =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil
        || CommandLine.arguments.contains("--uitesting")
}

/// Where wheelcmd keeps its preferences. Always use `AppDefaults.store`, never
/// `UserDefaults.standard`, so tests can't overwrite the user's settings.
enum AppDefaults {
    static let testSuiteName = "com.shineyup.app.wheelcmd.tests"

    /// The user's preferences normally; a separate store, emptied at launch, in a test run.
    static let store: UserDefaults = {
        guard TestEnvironment.isRunningTests else { return .standard }
        guard let defaults = UserDefaults(suiteName: testSuiteName) else {
            fatalError("Couldn't create the test preferences store")
        }
        defaults.removePersistentDomain(forName: testSuiteName)
        return defaults
    }()
}
