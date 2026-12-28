//
//  CaptureProviderTests.swift
//  wheelcmdTests
//
//  Tests for the capture provider: which app the wheel's Screenshot and Record buttons
//  hand off to (macOS / CleanShot X / Shottr / Snagit / Xnapper / custom app), its
//  pre-mapped shortcuts and URL commands, and the hidden built-in stack.
//

import XCTest
@testable import wheelcmd

@MainActor
final class CaptureProviderTests: XCTestCase {

    let settings = AppSettings.shared

    override func setUp() {
        super.setUp()
        isTestMode = true
        settings.resetCaptureProviderSettings()
    }

    override func tearDown() {
        settings.resetCaptureProviderSettings()
        isTestMode = false
        super.tearDown()
    }

    // MARK: - Provider defaults

    func testDefaultHotkeys_macOS() {
        XCTAssertEqual(CaptureProvider.macOS.defaultHotkey(for: .screenshot), ShortcutConfig(key: "4", modifiers: [.command, .shift]))
        XCTAssertEqual(CaptureProvider.macOS.defaultHotkey(for: .recording), ShortcutConfig(key: "5", modifiers: [.command, .shift]))
    }

    func testDefaultHotkeys_CleanShotX() {
        XCTAssertEqual(CaptureProvider.cleanShotX.defaultHotkey(for: .screenshot)?.displayString, "⌘⇧4")
        XCTAssertEqual(CaptureProvider.cleanShotX.defaultHotkey(for: .recording)?.displayString, "⌘⇧6")
    }

    func testDefaultHotkeys_Snagit() {
        XCTAssertEqual(CaptureProvider.snagit.defaultHotkey(for: .screenshot)?.displayString, "⌃⇧C")
        XCTAssertEqual(CaptureProvider.snagit.defaultHotkey(for: .recording)?.displayString, "⌃⇧V")
        XCTAssertTrue(CaptureProvider.snagit.handlesRecording)
    }

    func testDefaultHotkeys_ScreenshotOnlyAppsFallBackToMacOSForRecording() {
        XCTAssertEqual(CaptureProvider.xnapper.defaultHotkey(for: .screenshot)?.displayString, "⌘⌃⌥4")
        XCTAssertNil(CaptureProvider.shottr.defaultHotkey(for: .screenshot), "Shottr is driven by its URL command")
        for provider in [CaptureProvider.shottr, .xnapper] {
            XCTAssertFalse(provider.handlesRecording)
            XCTAssertEqual(provider.defaultHotkey(for: .recording), CaptureProvider.macOS.defaultHotkey(for: .recording))
            XCTAssertTrue(provider.needsRunningApp(for: .screenshot))
            XCTAssertFalse(provider.needsRunningApp(for: .recording), "The macOS fallback doesn't need the app running")
        }
    }

    func testDefaultHotkeys_BuiltInAndCustomHaveNone() {
        for kind in CaptureKind.allCases {
            XCTAssertNil(CaptureProvider.builtIn.defaultHotkey(for: kind))
            XCTAssertNil(CaptureProvider.customApp.defaultHotkey(for: kind))
        }
    }

    func testURLSchemeCommands_CleanShotAndShottr() {
        XCTAssertEqual(CaptureProvider.cleanShotX.urlSchemeCommand(for: .screenshot)?.absoluteString, "cleanshot://capture-area")
        XCTAssertEqual(CaptureProvider.cleanShotX.urlSchemeCommand(for: .recording)?.absoluteString, "cleanshot://record-screen")
        XCTAssertEqual(CaptureProvider.shottr.urlSchemeCommand(for: .screenshot)?.absoluteString, "shottr://grab/area")
        XCTAssertNil(CaptureProvider.shottr.urlSchemeCommand(for: .recording), "Shottr doesn't record")
        XCTAssertNil(CaptureProvider.macOS.urlSchemeCommand(for: .screenshot))
        XCTAssertNil(CaptureProvider.snagit.urlSchemeCommand(for: .screenshot))
        XCTAssertNil(CaptureProvider.customApp.urlSchemeCommand(for: .recording))
        XCTAssertTrue(CaptureProvider.cleanShotX.supportsURLScheme)
        XCTAssertTrue(CaptureProvider.shottr.supportsURLScheme)
        XCTAssertFalse(CaptureProvider.macOS.supportsURLScheme)
        XCTAssertFalse(CaptureProvider.xnapper.supportsURLScheme)
    }

    func testExternalCases_ExcludeBuiltIn() {
        XCTAssertFalse(CaptureProvider.externalCases.contains(.builtIn))
        XCTAssertEqual(Set(CaptureProvider.externalCases), Set(CaptureProvider.allCases).subtracting([.builtIn]))
        XCTAssertTrue(CaptureProvider.externalCases.allSatisfy(\.isExternal))
        XCTAssertFalse(CaptureProvider.builtIn.isExternal)
    }

    func testKnownApps_AreTheDropdownMinusOtherApp() {
        XCTAssertEqual(CaptureProvider.knownApps + [.customApp], CaptureProvider.externalCases)
        XCTAssertEqual(CaptureProvider.externalCases.first, .macOS, "macOS Screenshot is the default and listed first")
        XCTAssertEqual(CaptureProvider.externalCases.last, .customApp)
        for app in CaptureProvider.knownApps {
            XCTAssertTrue(
                app.defaultHotkey(for: .screenshot) != nil || app.urlSchemeCommand(for: .screenshot) != nil,
                "\(app.displayName) should be pre-mapped for screenshots"
            )
            XCTAssertNotNil(app.defaultHotkey(for: .recording), "\(app.displayName) should be pre-mapped for recording")
        }
    }

    func testApplicationLookupByNamePrefix() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wheelcmd-apps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["Snagit 2024.app", "Notes.app", "snagit-helper.txt"] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }

        let found = CaptureProvider.applicationURL(namePrefixes: ["Snagit"], folders: [folder])
        XCTAssertEqual(found?.lastPathComponent, "Snagit 2024.app")
        XCTAssertNil(CaptureProvider.applicationURL(namePrefixes: ["Xnapper"], folders: [folder]))
        XCTAssertNil(CaptureProvider.applicationURL(namePrefixes: [], folders: [folder]))
        XCTAssertNil(CaptureProvider.applicationURL(namePrefixes: ["Snagit"], folders: [folder.appendingPathComponent("missing")]))
    }

    func testMacOSIsAlwaysInstalled_CustomNeedsAPath() {
        XCTAssertTrue(CaptureProvider.macOS.isInstalled(customAppPath: ""))
        XCTAssertFalse(CaptureProvider.customApp.isInstalled(customAppPath: ""))
        XCTAssertFalse(CaptureProvider.customApp.isInstalled(customAppPath: "/nonexistent/Nope.app"))
        XCTAssertTrue(CaptureProvider.customApp.isInstalled(customAppPath: "/System/Applications/Utilities/Terminal.app"))
    }

    func testCustomAppDisplayName() {
        XCTAssertEqual(CaptureProvider.appDisplayName(atPath: "/System/Applications/Utilities/Terminal.app"), "Terminal")
        XCTAssertEqual(CaptureProvider.appDisplayName(atPath: "/nowhere/My Capture Tool.app"), "My Capture Tool")
        XCTAssertEqual(CaptureProvider.customApp.resolvedDisplayName(customAppPath: ""), "Other app…")
        XCTAssertEqual(CaptureProvider.macOS.resolvedDisplayName(customAppPath: "/ignored.app"), "macOS Screenshot")
    }

    func testBuiltInHasNoIcon_ExternalIconIsAnAppIcon() {
        XCTAssertNil(CaptureProvider.builtIn.icon(customAppPath: ""))
        XCTAssertNotNil(CaptureProvider.macOS.icon(customAppPath: ""))
        XCTAssertNotNil(CaptureProvider.customApp.icon(customAppPath: "/System/Applications/Utilities/Terminal.app"))
        XCTAssertNil(CaptureProvider.customApp.icon(customAppPath: ""))
    }

    // MARK: - Launcher plan (pure)

    private let hotkey = ShortcutConfig(key: "4", modifiers: [.command, .shift])

    func testPlan_BuiltInIsNotHandledByLauncher() {
        let plan = ExternalCaptureLauncher.plan(kind: .screenshot, provider: .builtIn, hotkey: hotkey, useURLScheme: false, isInstalled: true, isRunning: true)
        guard case .unavailable = plan else { return XCTFail("Built-in must not be planned as external, got \(plan)") }
    }

    func testPlan_NotInstalled() {
        let plan = ExternalCaptureLauncher.plan(kind: .screenshot, provider: .cleanShotX, hotkey: hotkey, useURLScheme: false, isInstalled: false, isRunning: false)
        XCTAssertEqual(plan, .unavailable(reason: "CleanShot X isn't installed."))
    }

    func testPlan_macOSSendsHotkeyWithoutLaunching() {
        let plan = ExternalCaptureLauncher.plan(kind: .screenshot, provider: .macOS, hotkey: hotkey, useURLScheme: false, isInstalled: true, isRunning: false)
        XCTAssertEqual(plan, .sendHotkey(hotkey, launchFirst: false))
    }

    func testPlan_CleanShotLaunchesFirstWhenNotRunning() {
        let notRunning = ExternalCaptureLauncher.plan(kind: .recording, provider: .cleanShotX, hotkey: hotkey, useURLScheme: false, isInstalled: true, isRunning: false)
        XCTAssertEqual(notRunning, .sendHotkey(hotkey, launchFirst: true))

        let running = ExternalCaptureLauncher.plan(kind: .recording, provider: .cleanShotX, hotkey: hotkey, useURLScheme: false, isInstalled: true, isRunning: true)
        XCTAssertEqual(running, .sendHotkey(hotkey, launchFirst: false))
    }

    func testPlan_CleanShotURLSchemeWinsOverHotkey() {
        let plan = ExternalCaptureLauncher.plan(kind: .recording, provider: .cleanShotX, hotkey: hotkey, useURLScheme: true, isInstalled: true, isRunning: false)
        XCTAssertEqual(plan, .openURL(URL(string: "cleanshot://record-screen")!))
    }

    func testPlan_ShottrScreenshotViaURL_RecordingFallsBackToMacOSHotkey() {
        let shot = ExternalCaptureLauncher.plan(kind: .screenshot, provider: .shottr, hotkey: nil, useURLScheme: true, isInstalled: true, isRunning: false)
        XCTAssertEqual(shot, .openURL(URL(string: "shottr://grab/area")!))

        let record = ShortcutConfig(key: "5", modifiers: [.command, .shift])
        let rec = ExternalCaptureLauncher.plan(kind: .recording, provider: .shottr, hotkey: record, useURLScheme: true, isInstalled: true, isRunning: false)
        XCTAssertEqual(rec, .sendHotkey(record, launchFirst: false), "The system shortcut doesn't need Shottr launched")

        let noURL = ExternalCaptureLauncher.plan(kind: .screenshot, provider: .shottr, hotkey: nil, useURLScheme: false, isInstalled: true, isRunning: false)
        XCTAssertEqual(noURL, .openApp, "No shortcut entered → just open Shottr")
    }

    func testPlan_URLSchemeFlagIgnoredForProvidersWithoutOne() {
        let plan = ExternalCaptureLauncher.plan(kind: .screenshot, provider: .macOS, hotkey: hotkey, useURLScheme: true, isInstalled: true, isRunning: false)
        XCTAssertEqual(plan, .sendHotkey(hotkey, launchFirst: false))
    }

    func testPlan_CustomAppWithoutHotkeyJustOpensTheApp() {
        let plan = ExternalCaptureLauncher.plan(kind: .screenshot, provider: .customApp, hotkey: nil, useURLScheme: false, isInstalled: true, isRunning: false)
        XCTAssertEqual(plan, .openApp)

        let blank = ExternalCaptureLauncher.plan(kind: .screenshot, provider: .customApp, hotkey: ShortcutConfig(key: "  ", modifiers: [.command]), useURLScheme: false, isInstalled: true, isRunning: true)
        XCTAssertEqual(blank, .openApp)
    }

    func testPlan_macOSWithoutHotkeyIsUnavailable() {
        let plan = ExternalCaptureLauncher.plan(kind: .recording, provider: .macOS, hotkey: nil, useURLScheme: false, isInstalled: true, isRunning: false)
        XCTAssertEqual(plan, .unavailable(reason: "No screen recording shortcut is set for macOS Screenshot."))
    }

    func testPlan_UsesResolvedProviderNameInMessages() {
        let plan = ExternalCaptureLauncher.plan(kind: .screenshot, provider: .customApp, hotkey: nil, useURLScheme: false, isInstalled: false, isRunning: false, providerName: "Shottr")
        XCTAssertEqual(plan, .unavailable(reason: "Shottr isn't installed."))
    }

    // MARK: - AppSettings integration

    func testDefaults_HandOffToMacOSWhileBuiltInIsHidden() {
        XCTAssertEqual(AppSettings.defaultCaptureProvider, FeatureFlags.captureEnabled ? .builtIn : .macOS)
        XCTAssertEqual(settings.captureProvider, AppSettings.defaultCaptureProvider)
        XCTAssertEqual(settings.usesBuiltInCapture, FeatureFlags.captureEnabled)
        XCTAssertTrue(settings.captureUsesURLCommands, "URL commands are preferred by default")
        guard !FeatureFlags.captureEnabled else { return }
        XCTAssertEqual(settings.captureHotkeyDisplay(for: .screenshot), "⌘⇧4")
        XCTAssertEqual(settings.captureHotkeyDisplay(for: .recording), "⌘⇧5")
    }

    func testResolvedCaptureProvider_StoredBuiltInBecomesExternalWhenHidden() {
        XCTAssertEqual(AppSettings.resolvedCaptureProvider(stored: .builtIn, remembered: .macOS, builtInAvailable: false), .macOS)
        XCTAssertEqual(AppSettings.resolvedCaptureProvider(stored: .builtIn, remembered: .cleanShotX, builtInAvailable: false), .cleanShotX)
        XCTAssertEqual(AppSettings.resolvedCaptureProvider(stored: .builtIn, remembered: .builtIn, builtInAvailable: false), .macOS)
        XCTAssertEqual(AppSettings.resolvedCaptureProvider(stored: .builtIn, remembered: .cleanShotX, builtInAvailable: true), .builtIn)
        XCTAssertEqual(AppSettings.resolvedCaptureProvider(stored: .snagit, remembered: .macOS, builtInAvailable: false), .snagit)
    }

    func testTurningBuiltInOn_IsANoOpWhileHidden() {
        settings.captureProvider = .cleanShotX
        settings.usesBuiltInCapture = true
        XCTAssertEqual(settings.captureProvider, FeatureFlags.captureEnabled ? .builtIn : .cleanShotX)
    }

    func testTogglingOff_PicksMacOSFirst_AndAutoMapsHotkeys() {
        settings.captureProvider = .builtIn
        settings.usesBuiltInCapture = false

        XCTAssertEqual(settings.captureProvider, .macOS)
        XCTAssertFalse(settings.usesBuiltInCapture)
        XCTAssertEqual(settings.captureHotkey(for: .screenshot), CaptureProvider.macOS.defaultHotkey(for: .screenshot))
        XCTAssertEqual(settings.captureHotkey(for: .recording), CaptureProvider.macOS.defaultHotkey(for: .recording))
        XCTAssertEqual(settings.captureHotkeyDisplay(for: .screenshot), "⌘⇧4")
    }

    func testTogglingOff_RemembersLastExternalProvider() {
        settings.captureProvider = .cleanShotX
        settings.captureProvider = .builtIn
        XCTAssertEqual(settings.captureProvider, .builtIn)

        settings.usesBuiltInCapture = false
        XCTAssertEqual(settings.captureProvider, .cleanShotX, "Turning the toggle back off should restore the previously chosen external app")
    }

    func testSwitchingProvider_RemapsHotkeysToNewDefaults() {
        settings.captureProvider = .macOS
        settings.setCaptureHotkey(ShortcutConfig(key: "9", modifiers: [.control]), for: .screenshot)
        XCTAssertEqual(settings.captureHotkeyDisplay(for: .screenshot), "⌃9")

        settings.captureProvider = .cleanShotX
        XCTAssertEqual(settings.captureHotkey(for: .screenshot), CaptureProvider.cleanShotX.defaultHotkey(for: .screenshot))
        XCTAssertEqual(settings.captureHotkey(for: .recording), CaptureProvider.cleanShotX.defaultHotkey(for: .recording))

        settings.captureProvider = .customApp
        XCTAssertNil(settings.captureHotkey(for: .screenshot), "Custom apps have no known defaults")
        XCTAssertNil(settings.captureHotkey(for: .recording))
    }

    func testSettingSameProvider_KeepsCustomHotkeys() {
        settings.captureProvider = .macOS
        settings.setCaptureHotkey(ShortcutConfig(key: "9", modifiers: [.control]), for: .recording)

        settings.captureProvider = .macOS
        XCTAssertEqual(settings.captureHotkeyDisplay(for: .recording), "⌃9")
    }

    func testResetCaptureHotkey_RestoresProviderDefault() {
        settings.captureProvider = .macOS
        settings.setCaptureHotkey(ShortcutConfig(key: "9", modifiers: [.control]), for: .recording)
        settings.resetCaptureHotkey(for: .recording)
        XCTAssertEqual(settings.captureHotkey(for: .recording), CaptureProvider.macOS.defaultHotkey(for: .recording))
    }

    func testSetCaptureHotkey_BlankKeyClears() {
        settings.captureProvider = .macOS
        settings.setCaptureHotkey(ShortcutConfig(key: "   ", modifiers: [.command]), for: .screenshot)
        XCTAssertNil(settings.captureScreenshotHotkey)
    }

    func testHotkeysPersistAsJSONInUserDefaults() throws {
        settings.captureProvider = .customApp
        let custom = ShortcutConfig(key: "F5", modifiers: [.option, .shift])
        settings.setCaptureHotkey(custom, for: .screenshot)

        let data = try XCTUnwrap(UserDefaults.standard.data(forKey: "captureScreenshotHotkey"))
        let decoded = try JSONDecoder().decode(ShortcutConfig.self, from: data)
        XCTAssertEqual(decoded, custom)

        settings.setCaptureHotkey(nil, for: .screenshot)
        XCTAssertNil(UserDefaults.standard.data(forKey: "captureScreenshotHotkey"))
    }

    func testProviderPersistsAsRawValue() {
        settings.captureProvider = .cleanShotX
        XCTAssertEqual(UserDefaults.standard.string(forKey: "captureProvider"), "cleanshot_x")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "lastExternalCaptureProvider"), "cleanshot_x")

        settings.captureProvider = .builtIn
        XCTAssertEqual(UserDefaults.standard.string(forKey: "captureProvider"), "built_in")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "lastExternalCaptureProvider"), "cleanshot_x", "Going back to built-in must not forget the external choice")
    }

    func testResetCaptureProviderSettings() {
        settings.captureProvider = .cleanShotX
        settings.captureUsesURLCommands = false
        settings.captureCustomAppPath = "/Applications/Whatever.app"
        settings.setCaptureHotkey(ShortcutConfig(key: "9", modifiers: [.control]), for: .screenshot)

        settings.resetCaptureProviderSettings()

        XCTAssertEqual(settings.captureProvider, AppSettings.defaultCaptureProvider)
        XCTAssertTrue(settings.captureUsesURLCommands)
        XCTAssertEqual(settings.captureCustomAppPath, "")
        XCTAssertEqual(settings.captureScreenshotHotkey, AppSettings.defaultCaptureProvider.defaultHotkey(for: .screenshot))
        XCTAssertEqual(
            UserDefaults.standard.string(forKey: "lastExternalCaptureProvider"),
            AppSettings.defaultCaptureProvider.isExternal ? AppSettings.defaultCaptureProvider.rawValue : nil
        )
    }

    // MARK: - Wheel icon / label

    func testQuickActionIcon_BuiltInUsesSymbols() {
        settings.captureProvider = .builtIn
        guard case .symbol(let name) = QuickActionIcon.capture(.screenshot, settings: settings) else {
            return XCTFail("Built-in should use an SF Symbol")
        }
        XCTAssertEqual(name, "camera.viewfinder")
        XCTAssertEqual(QuickActionIcon.captureLabel(.screenshot, settings: settings), "Screenshot")
        XCTAssertEqual(QuickActionIcon.captureLabel(.recording, settings: settings), "Record")
    }

    func testQuickActionIcon_ExternalUsesAppIconWithBadge() {
        settings.captureProvider = .macOS
        guard case .app(_, let badge) = QuickActionIcon.capture(.recording, settings: settings) else {
            return XCTFail("External providers should show the app icon")
        }
        XCTAssertEqual(badge, "video.fill")
        XCTAssertEqual(QuickActionIcon.captureLabel(.recording, settings: settings), "Record · macOS Screenshot (⌘⇧5)")
    }

    func testQuickActionLabel_CustomAppWithoutHotkeyOmitsShortcut() {
        settings.captureProvider = .customApp
        settings.captureCustomAppPath = "/System/Applications/Utilities/Terminal.app"
        XCTAssertEqual(QuickActionIcon.captureLabel(.screenshot, settings: settings), "Screenshot · Terminal")
    }

    // MARK: - FeatureFlags.captureEnabled (built-in capture hidden)

    func testCaptureFeatureFlag_IsOff() {
        // The shortcuts refocus hides wheelcmd's own capture stack; the wheel buttons
        // hand off to an external app instead.
        XCTAssertFalse(FeatureFlags.captureEnabled)
    }

    func testActionTypePicker_HidesCaptureScreenshotWhenFlagOff() {
        let cases = ActionTypeIdentifier.pickerCases()
        XCTAssertEqual(cases.contains(.captureScreenshot), FeatureFlags.captureEnabled)
        XCTAssertTrue(cases.contains(.shortcutCommand))
        XCTAssertTrue(cases.contains(.runAutomation))
        XCTAssertEqual(cases.count, ActionTypeIdentifier.allCases.count - (FeatureFlags.captureEnabled ? 0 : 1))
    }

    func testActionTypePicker_KeepsCurrentCaptureScreenshotSelection() {
        // An item that already is a screenshot action must still have a valid picker row.
        let cases = ActionTypeIdentifier.pickerCases(current: .captureScreenshot)
        XCTAssertTrue(cases.contains(.captureScreenshot))
        XCTAssertEqual(cases, ActionTypeIdentifier.allCases)
    }

    func testCaptureScreenshotAction_IsNoOpWhenFlagOff() async {
        guard !FeatureFlags.captureEnabled else { return }
        let action = CaptureScreenshotAction(captureType: .screen)
        let outcome = await action.performCapture()
        guard case .failure(let error) = outcome else {
            return XCTFail("Capture should fail fast while the feature is hidden")
        }
        XCTAssertTrue(error.localizedDescription.contains("turned off"), error.localizedDescription)
    }
}
