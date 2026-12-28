//
//  MenuConfigurationTests.swift
//  wheelcmdTests
//
//  Tests for MenuConfiguration models, action types, shortcuts, and modifiers
//

import XCTest
@testable import wheelcmd

final class MenuConfigurationTests: XCTestCase {

    override func setUp() {
        super.setUp()
        isTestMode = true
    }

    override func tearDown() {
        isTestMode = false
        super.tearDown()
    }

    // MARK: - MenuItemConfig Tests

    func testMenuItemConfigInitialization_WithDefaults() {
        let item = MenuItemConfig(label: "Test", icon: "testIcon")

        XCTAssertEqual(item.label, "Test")
        XCTAssertEqual(item.icon, "testIcon")
        XCTAssertEqual(item.actionType, .custom(""), "Should default to custom empty action")
        XCTAssertNil(item.shortcut, "Shortcut should be nil by default")
        XCTAssertTrue(item.subItems.isEmpty, "Sub-items should be empty by default")
        XCTAssertEqual(item.order, 0, "Order should default to 0")
    }

    func testMenuItemConfig_CodableRoundTrip_WithoutSubItems() throws {
        let originalItem = MenuItemConfig(
            label: "Test Item",
            icon: "star",
            actionType: .openURL("https://example.com"),
            shortcut: ShortcutConfig(key: "T", modifiers: [.command]),
            order: 1
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(originalItem)

        let decoder = JSONDecoder()
        let decodedItem = try decoder.decode(MenuItemConfig.self, from: data)

        XCTAssertEqual(decodedItem.label, originalItem.label)
        XCTAssertEqual(decodedItem.icon, originalItem.icon)
        XCTAssertEqual(decodedItem.actionType, originalItem.actionType)
        XCTAssertEqual(decodedItem.shortcut, originalItem.shortcut)
        XCTAssertEqual(decodedItem.order, originalItem.order)
        XCTAssertTrue(decodedItem.subItems.isEmpty)
    }

    // MARK: - Notes

    func testMenuItemConfig_Notes_DefaultEmpty() {
        let item = MenuItemConfig(label: "Test", icon: "star")
        XCTAssertEqual(item.notes, "")
        XCTAssertFalse(item.hasNotes)
    }

    func testMenuItemConfig_Notes_TrimmedAndHasNotes() {
        let blank = MenuItemConfig(label: "Test", icon: "star", notes: "   \n ")
        XCTAssertFalse(blank.hasNotes, "Whitespace-only notes should count as empty")

        let real = MenuItemConfig(label: "Test", icon: "star", notes: "  Staging dashboard  ")
        XCTAssertTrue(real.hasNotes)
        XCTAssertEqual(real.trimmedNotes, "Staging dashboard")
        XCTAssertEqual(real.notes, "  Staging dashboard  ", "Raw notes should be preserved as typed")
    }

    func testMenuItemConfig_Notes_CodableRoundTrip() throws {
        let original = MenuItemConfig(
            label: "Dashboard",
            icon: "chart.bar",
            actionType: .openURL("https://example.com/dash"),
            notes: "Client demo — staging env, login is in 1Password"
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MenuItemConfig.self, from: data)

        XCTAssertEqual(decoded.notes, original.notes)
        XCTAssertEqual(decoded, original)
    }

    func testMenuItemConfig_Notes_EmptyNotesOmittedFromJSON() throws {
        let item = MenuItemConfig(label: "Plain", icon: "star")
        let data = try JSONEncoder().encode(item)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertNil(json["notes"], "Empty notes should not be written, keeping exports unchanged")
    }

    func testMenuItemConfig_Notes_DecodesLegacyJSONWithoutNotesKey() throws {
        // Config written by a build that predates the notes field.
        let legacy = """
        {
          "id": "6F9619FF-8B86-D011-B42D-00C04FC964FF",
          "label": "Legacy Item",
          "icon": "star.fill",
          "actionType": { "openURL": { "_0": "https://example.com" } },
          "subItems": [],
          "order": 3
        }
        """
        let decoded = try JSONDecoder().decode(MenuItemConfig.self, from: Data(legacy.utf8))

        XCTAssertEqual(decoded.label, "Legacy Item")
        XCTAssertEqual(decoded.order, 3)
        XCTAssertEqual(decoded.notes, "")
        XCTAssertFalse(decoded.hasNotes)
    }

    func testMenuItemConfig_Notes_SubItemsCarryTheirOwnNotes() throws {
        let sub = MenuItemConfig(label: "Sub", icon: "circle", notes: "Opens the QA build")
        let parent = MenuItemConfig(label: "Parent", icon: "folder", subItems: [sub], notes: "Group of test tools")

        let data = try JSONEncoder().encode(parent)
        let decoded = try JSONDecoder().decode(MenuItemConfig.self, from: data)

        XCTAssertEqual(decoded.notes, "Group of test tools")
        XCTAssertEqual(decoded.subItems.first?.notes, "Opens the QA build")
    }

    func testMenuItemConfig_CodableRoundTrip_WithSubItems() throws {
        let subItem1 = MenuItemConfig(label: "Sub 1", icon: "doc", order: 0)
        let subItem2 = MenuItemConfig(label: "Sub 2", icon: "folder", order: 1)

        let originalItem = MenuItemConfig(
            label: "Parent",
            icon: "folder",
            actionType: .custom(""),
            subItems: [subItem1, subItem2],
            order: 0
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(originalItem)

        let decoder = JSONDecoder()
        let decodedItem = try decoder.decode(MenuItemConfig.self, from: data)

        XCTAssertEqual(decodedItem.label, originalItem.label)
        XCTAssertEqual(decodedItem.subItems.count, 2)
        XCTAssertEqual(decodedItem.subItems[0].label, "Sub 1")
        XCTAssertEqual(decodedItem.subItems[1].label, "Sub 2")
    }

    // MARK: - MenuActionType typeIdentifier Tests

    func testMenuActionType_TypeIdentifier_Custom() {
        let action = MenuActionType.custom("")
        XCTAssertEqual(action.typeIdentifier, .shortcutCommand)
    }

    func testMenuActionType_TypeIdentifier_SendKeys() {
        let action = MenuActionType.sendKeys("Cmd+S")
        XCTAssertEqual(action.typeIdentifier, .shortcutCommand)
    }

    func testMenuActionType_TypeIdentifier_RunScript() {
        let action = MenuActionType.runScript("/path/to/script")
        XCTAssertEqual(action.typeIdentifier, .runScript)
    }

    func testMenuActionType_TypeIdentifier_ScriptAction() {
        let action = MenuActionType.scriptAction(ScriptConfig())
        XCTAssertEqual(action.typeIdentifier, .runScript)
    }

    func testMenuActionType_TypeIdentifier_OpenURL() {
        let action = MenuActionType.openURL("https://example.com")
        XCTAssertEqual(action.typeIdentifier, .openURL)
    }

    func testMenuActionType_TypeIdentifier_OpenFolder() {
        let action = MenuActionType.openFolder("/path/to/folder")
        XCTAssertEqual(action.typeIdentifier, .openFolder)
    }

    func testMenuActionType_TypeIdentifier_OpenFile() {
        let action = MenuActionType.openFile(OpenFileConfig())
        XCTAssertEqual(action.typeIdentifier, .openFile)
    }

    func testMenuActionType_TypeIdentifier_OpenApp() {
        let action = MenuActionType.openApp(OpenAppConfig())
        XCTAssertEqual(action.typeIdentifier, .openApp)
    }

    func testMenuActionType_TypeIdentifier_CaptureScreenshot() {
        let action = MenuActionType.captureScreenshot(ScreenshotConfig())
        XCTAssertEqual(action.typeIdentifier, .captureScreenshot)
    }

    // MARK: - MenuActionType canHaveSubItems Tests

    func testMenuActionType_CanHaveSubItems_EmptyCustom() {
        let action = MenuActionType.custom("")
        XCTAssertTrue(action.canHaveSubItems, "Empty custom action should allow sub-items")
    }

    func testMenuActionType_CanHaveSubItems_NonEmptyCustom() {
        let action = MenuActionType.custom("someCommand")
        XCTAssertFalse(action.canHaveSubItems, "Non-empty custom action should not allow sub-items")
    }

    func testMenuActionType_CanHaveSubItems_SpecificActions() {
        XCTAssertFalse(MenuActionType.openURL("url").canHaveSubItems)
        XCTAssertFalse(MenuActionType.runScript("script").canHaveSubItems)
        XCTAssertFalse(MenuActionType.sendKeys("keys").canHaveSubItems)
        XCTAssertFalse(MenuActionType.scriptAction(ScriptConfig()).canHaveSubItems)
        XCTAssertFalse(MenuActionType.openFolder("folder").canHaveSubItems)
        XCTAssertFalse(MenuActionType.openFile(OpenFileConfig()).canHaveSubItems)
        XCTAssertFalse(MenuActionType.openApp(OpenAppConfig()).canHaveSubItems)
        XCTAssertFalse(MenuActionType.captureScreenshot(ScreenshotConfig()).canHaveSubItems)
    }

    // MARK: - MenuActionType defaultAction Tests

    func testMenuActionType_DefaultAction_ForAllTypes() {
        XCTAssertEqual(MenuActionType.defaultAction(for: .shortcutCommand), .custom(""))
        XCTAssertEqual(MenuActionType.defaultAction(for: .runScript), .scriptAction(ScriptConfig()))
        XCTAssertEqual(MenuActionType.defaultAction(for: .openFolder), .openFolder(""))
        XCTAssertEqual(MenuActionType.defaultAction(for: .openFile), .openFile(OpenFileConfig()))
        XCTAssertEqual(MenuActionType.defaultAction(for: .openApp), .openApp(OpenAppConfig()))
        XCTAssertEqual(MenuActionType.defaultAction(for: .openURL), .openURL(""))
        XCTAssertEqual(MenuActionType.defaultAction(for: .captureScreenshot), .captureScreenshot(ScreenshotConfig()))
    }

    // MARK: - ShortcutConfig parse Tests

    func testShortcutConfig_Parse_ValidSimple() {
        let shortcut = ShortcutConfig.parse(from: "Cmd+S")

        XCTAssertNotNil(shortcut)
        XCTAssertEqual(shortcut?.key, "S")
        XCTAssertEqual(shortcut?.modifiers.count, 1)
        XCTAssertTrue(shortcut?.modifiers.contains(.command) ?? false)
    }

    func testShortcutConfig_Parse_ValidMultipleModifiers() {
        let shortcut = ShortcutConfig.parse(from: "Cmd+Shift+T")

        XCTAssertNotNil(shortcut)
        XCTAssertEqual(shortcut?.key, "T")
        XCTAssertEqual(shortcut?.modifiers.count, 2)
        XCTAssertTrue(shortcut?.modifiers.contains(.command) ?? false)
        XCTAssertTrue(shortcut?.modifiers.contains(.shift) ?? false)
    }

    func testShortcutConfig_Parse_ValidWithSpaces() {
        let shortcut = ShortcutConfig.parse(from: "Ctrl + Alt + F")

        XCTAssertNotNil(shortcut, "Should parse shortcut with spaces")
        // Key might have leading/trailing spaces, so check trimmed version
        XCTAssertEqual(shortcut?.key.trimmingCharacters(in: .whitespaces), "F", "Key should be F")
        XCTAssertTrue((shortcut?.modifiers.count ?? 0) >= 2, "Should have at least 2 modifiers")
        XCTAssertTrue(shortcut?.modifiers.contains(.control) ?? false, "Should include control modifier")
        XCTAssertTrue(shortcut?.modifiers.contains(.option) ?? false, "Alt should map to option modifier")
    }

    func testShortcutConfig_Parse_InvalidEmpty() {
        let shortcut = ShortcutConfig.parse(from: "")

        XCTAssertNil(shortcut, "Empty string should return nil")
    }

    func testShortcutConfig_Parse_InvalidNoKey() {
        let shortcut = ShortcutConfig.parse(from: "Cmd+")

        XCTAssertNil(shortcut, "Missing key should return nil")
    }

    // MARK: - ShortcutConfig displayString Tests

    func testShortcutConfig_DisplayString_RegularKey() {
        let shortcut = ShortcutConfig(key: "S", modifiers: [.command])

        XCTAssertEqual(shortcut.displayString, "⌘S")
    }

    func testShortcutConfig_DisplayString_MultipleModifiers() {
        let shortcut = ShortcutConfig(key: "T", modifiers: [.command, .shift])

        // Should contain both symbols (order may vary)
        XCTAssertTrue(shortcut.displayString.contains("⌘"))
        XCTAssertTrue(shortcut.displayString.contains("⇧"))
        XCTAssertTrue(shortcut.displayString.contains("T"))
    }

    func testShortcutConfig_DisplayString_ArrowKeys() {
        let leftArrow = ShortcutConfig(key: "ARROWLEFT", modifiers: [])
        let rightArrow = ShortcutConfig(key: "ARROWRIGHT", modifiers: [])
        let upArrow = ShortcutConfig(key: "ARROWUP", modifiers: [])
        let downArrow = ShortcutConfig(key: "ARROWDOWN", modifiers: [])

        XCTAssertEqual(leftArrow.displayString, "←")
        XCTAssertEqual(rightArrow.displayString, "→")
        XCTAssertEqual(upArrow.displayString, "↑")
        XCTAssertEqual(downArrow.displayString, "↓")
    }

    func testShortcutConfig_DisplayString_SpecialKeys() {
        let enter = ShortcutConfig(key: "ENTER", modifiers: [])
        let escape = ShortcutConfig(key: "ESCAPE", modifiers: [])
        let tab = ShortcutConfig(key: "TAB", modifiers: [])

        XCTAssertEqual(enter.displayString, "↩")
        XCTAssertEqual(escape.displayString, "⎋")
        XCTAssertEqual(tab.displayString, "⇥")
    }

    // MARK: - KeyModifier from(string:) Tests

    func testKeyModifier_FromString_CommandAliases() {
        XCTAssertEqual(KeyModifier.from(string: "cmd"), .command)
        XCTAssertEqual(KeyModifier.from(string: "command"), .command)
        XCTAssertEqual(KeyModifier.from(string: "⌘"), .command)
        XCTAssertEqual(KeyModifier.from(string: "CMD"), .command, "Should be case-insensitive")
    }

    func testKeyModifier_FromString_ControlAliases() {
        XCTAssertEqual(KeyModifier.from(string: "ctrl"), .control)
        XCTAssertEqual(KeyModifier.from(string: "control"), .control)
        XCTAssertEqual(KeyModifier.from(string: "⌃"), .control)
    }

    func testKeyModifier_FromString_OptionAliases() {
        XCTAssertEqual(KeyModifier.from(string: "opt"), .option)
        XCTAssertEqual(KeyModifier.from(string: "option"), .option)
        XCTAssertEqual(KeyModifier.from(string: "alt"), .option)
        XCTAssertEqual(KeyModifier.from(string: "⌥"), .option)
    }

    func testKeyModifier_FromString_Shift() {
        XCTAssertEqual(KeyModifier.from(string: "shift"), .shift)
        XCTAssertEqual(KeyModifier.from(string: "⇧"), .shift)
    }

    func testKeyModifier_FromString_Invalid() {
        XCTAssertNil(KeyModifier.from(string: "invalid"))
        XCTAssertNil(KeyModifier.from(string: "fn"))
        XCTAssertNil(KeyModifier.from(string: ""))
    }

    // MARK: - ActionTypeIdentifier canHaveSubItems Tests

    func testActionTypeIdentifier_CanHaveSubItems() {
        XCTAssertTrue(ActionTypeIdentifier.openFolder.canHaveSubItems, "Open folder should allow sub-items")
        XCTAssertTrue(ActionTypeIdentifier.openApp.canHaveSubItems, "Open app should allow sub-items")

        XCTAssertFalse(ActionTypeIdentifier.shortcutCommand.canHaveSubItems)
        XCTAssertFalse(ActionTypeIdentifier.runScript.canHaveSubItems)
        XCTAssertFalse(ActionTypeIdentifier.openFile.canHaveSubItems)
        XCTAssertFalse(ActionTypeIdentifier.openURL.canHaveSubItems)
        XCTAssertFalse(ActionTypeIdentifier.captureScreenshot.canHaveSubItems)
    }
}
