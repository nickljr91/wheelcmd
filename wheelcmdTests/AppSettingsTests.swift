//
//  AppSettingsTests.swift
//  wheelcmdTests
//
//  Tests for AppSettings computed properties and reset methods
//

import XCTest
@testable import wheelcmd

final class AppSettingsTests: XCTestCase {

    let settings = AppSettings.shared

    override func setUp() {
        super.setUp()
        isTestMode = true
    }

    override func tearDown() {
        // Reset to defaults to prevent interference with other tests
        settings.resetWheelHotkey()
        settings.resetDoublePressSettings()
        isTestMode = false
        super.tearDown()
    }

    // MARK: - wheelHotkeyDisplay Tests

    func testWheelHotkeyDisplay_Default() {
        settings.resetWheelHotkey()

        let display = settings.wheelHotkeyDisplay

        XCTAssertEqual(display, "⇧Z", "Default hotkey should be Shift+Z displayed as ⇧Z")
    }

    func testWheelHotkeyDisplay_CustomModifiers() {
        settings.wheelHotkeyModifiers = [.command, .shift]
        settings.wheelHotkeyKeyCode = "a"

        let display = settings.wheelHotkeyDisplay

        // Should contain both modifier symbols and the key
        XCTAssertTrue(display.contains("⌘"), "Should contain command symbol")
        XCTAssertTrue(display.contains("⇧"), "Should contain shift symbol")
        XCTAssertTrue(display.contains("A"), "Should contain uppercase key")
    }

    func testWheelHotkeyDisplay_MultipleModifiers() {
        settings.wheelHotkeyModifiers = [.command, .option, .shift]
        settings.wheelHotkeyKeyCode = "f"

        let display = settings.wheelHotkeyDisplay

        XCTAssertTrue(display.contains("⌘"), "Should contain command symbol")
        XCTAssertTrue(display.contains("⌥"), "Should contain option symbol")
        XCTAssertTrue(display.contains("⇧"), "Should contain shift symbol")
        XCTAssertTrue(display.contains("F"), "Should contain uppercase F")
    }

    // MARK: - doublePressDisplay Tests

    func testDoublePressDisplay_Default() {
        settings.resetDoublePressSettings()

        let display = settings.doublePressDisplay

        XCTAssertEqual(display, "Double Press SPACE", "Default should be 'Double Press SPACE'")
    }

    func testDoublePressDisplay_CustomKey() {
        settings.doublePressKeyCode = "shift"

        let display = settings.doublePressDisplay

        XCTAssertEqual(display, "Double Press SHIFT", "Should show 'Double Press SHIFT'")
    }

    func testDoublePressDisplay_LetterKey() {
        settings.doublePressKeyCode = "a"

        let display = settings.doublePressDisplay

        XCTAssertEqual(display, "Double Press A", "Should show 'Double Press A' with uppercase")
    }

    // MARK: - resetWheelHotkey Tests

    func testResetWheelHotkey() {
        // Set custom values first
        settings.wheelHotkeyModifiers = [.command, .option]
        settings.wheelHotkeyKeyCode = "x"

        // Reset to defaults
        settings.resetWheelHotkey()

        XCTAssertEqual(settings.wheelHotkeyModifiers, [.shift], "Should reset to Shift modifier")
        XCTAssertEqual(settings.wheelHotkeyKeyCode, "z", "Should reset to 'z' key")
    }

    // MARK: - resetDoublePressSettings Tests

    func testResetDoublePressSettings() {
        // Set custom values first
        settings.doublePressEnabled = true
        settings.doublePressKeyCode = "command"
        settings.doublePressTimeThreshold = 0.5

        // Reset to defaults
        settings.resetDoublePressSettings()

        XCTAssertFalse(settings.doublePressEnabled, "Should reset enabled to false")
        XCTAssertEqual(settings.doublePressKeyCode, "space", "Should reset to 'space'")
        XCTAssertEqual(settings.doublePressTimeThreshold, 0.3, accuracy: 0.001, "Should reset threshold to 0.3")
    }
}
