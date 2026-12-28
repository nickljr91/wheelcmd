//
//  ActionExecutorTests.swift
//  wheelcmdTests
//
//  Tests for ActionExecutor validation logic and factory
//

import XCTest
@testable import wheelcmd

final class ActionExecutorTests: XCTestCase {

    override func setUp() {
        super.setUp()
        isTestMode = true
    }

    override func tearDown() {
        isTestMode = false
        super.tearDown()
    }

    // MARK: - OpenURLAction Tests

    func testOpenURLAction_CanExecute_ValidHTTPURL() {
        let actionType = MenuActionType.openURL("https://www.example.com")
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for valid URL")
            return
        }

        XCTAssertTrue(executor.canExecute(), "Should accept valid HTTP URL")
    }

    func testOpenURLAction_CanExecute_ValidHTTPSURL() {
        let actionType = MenuActionType.openURL("https://www.example.com")
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for valid URL")
            return
        }

        XCTAssertTrue(executor.canExecute(), "Should accept valid HTTPS URL")
    }

    func testOpenURLAction_CanExecute_InvalidURL() {
        let actionType = MenuActionType.openURL("not a valid url")
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for URL action")
            return
        }

        XCTAssertFalse(executor.canExecute(), "Should reject invalid URL")
    }

    func testOpenURLAction_CanExecute_EmptyURL() {
        let actionType = MenuActionType.openURL("")
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for URL action")
            return
        }

        XCTAssertFalse(executor.canExecute(), "Should reject empty URL")
    }

    // MARK: - OpenFolderAction Tests

    func testOpenFolderAction_CanExecute_ExistingDirectory() {
        // Use /tmp which always exists on macOS
        let actionType = MenuActionType.openFolder("/tmp")
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for folder action")
            return
        }

        XCTAssertTrue(executor.canExecute(), "Should accept existing directory")
    }

    func testOpenFolderAction_CanExecute_NonExistingPath() {
        let actionType = MenuActionType.openFolder("/path/that/does/not/exist")
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for folder action")
            return
        }

        XCTAssertFalse(executor.canExecute(), "Should reject non-existing path")
    }

    func testOpenFolderAction_CanExecute_FileNotDirectory() {
        // Use /etc/hosts which is a file, not a directory
        let actionType = MenuActionType.openFolder("/etc/hosts")
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for folder action")
            return
        }

        XCTAssertFalse(executor.canExecute(), "Should reject file path (not a directory)")
    }

    // MARK: - OpenFileAction Tests

    func testOpenFileAction_CanExecute_ExistingFile_NoAppPath() {
        // Use /etc/hosts which always exists
        let config = OpenFileConfig(filePath: "/etc/hosts")
        let actionType = MenuActionType.openFile(config)
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for file action")
            return
        }

        XCTAssertTrue(executor.canExecute(), "Should accept existing file without app path")
    }

    func testOpenFileAction_CanExecute_ExistingFile_WithValidAppPath() {
        // Use TextEdit which is always present on macOS
        let config = OpenFileConfig(filePath: "/etc/hosts", applicationPath: "/System/Applications/TextEdit.app")
        let actionType = MenuActionType.openFile(config)
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for file action")
            return
        }

        XCTAssertTrue(executor.canExecute(), "Should accept existing file with valid app path")
    }

    func testOpenFileAction_CanExecute_NonExistingFile() {
        let config = OpenFileConfig(filePath: "/path/to/nonexistent/file.txt")
        let actionType = MenuActionType.openFile(config)
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for file action")
            return
        }

        XCTAssertFalse(executor.canExecute(), "Should reject non-existing file")
    }

    // MARK: - OpenAppAction Tests

    func testOpenAppAction_CanExecute_ExistingApp() {
        // Use TextEdit which is always present on macOS
        let config = OpenAppConfig(applicationPath: "/System/Applications/TextEdit.app")
        let actionType = MenuActionType.openApp(config)
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for app action")
            return
        }

        XCTAssertTrue(executor.canExecute(), "Should accept existing application")
    }

    func testOpenAppAction_CanExecute_NonExistingApp() {
        let config = OpenAppConfig(applicationPath: "/Applications/NonExistentApp.app")
        let actionType = MenuActionType.openApp(config)
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for app action")
            return
        }

        XCTAssertFalse(executor.canExecute(), "Should reject non-existing application")
    }

    // MARK: - CaptureScreenshotAction Tests

    func testCaptureScreenshotAction_CanExecute_AlwaysTrue() {
        let config = ScreenshotConfig()
        let actionType = MenuActionType.captureScreenshot(config)
        guard let executor = ActionExecutorFactory.createExecutor(for: actionType) else {
            XCTFail("Factory should create executor for screenshot action")
            return
        }

        XCTAssertTrue(executor.canExecute(), "Screenshot should always be executable on macOS")
    }

    // MARK: - ActionExecutorFactory Tests

    func testActionExecutorFactory_CreateExecutor_ScriptAction() {
        let config = ScriptConfig(scriptPath: "/path/to/script.sh")
        let actionType = MenuActionType.scriptAction(config)

        let executor = ActionExecutorFactory.createExecutor(for: actionType)

        XCTAssertNotNil(executor, "Factory should create executor for scriptAction")
    }

    func testActionExecutorFactory_CreateExecutor_OpenURL() {
        let actionType = MenuActionType.openURL("https://example.com")

        let executor = ActionExecutorFactory.createExecutor(for: actionType)

        XCTAssertNotNil(executor, "Factory should create executor for openURL")
    }

    func testActionExecutorFactory_CreateExecutor_OpenFolder() {
        let actionType = MenuActionType.openFolder("/tmp")

        let executor = ActionExecutorFactory.createExecutor(for: actionType)

        XCTAssertNotNil(executor, "Factory should create executor for openFolder")
    }

    func testActionExecutorFactory_CreateExecutor_OpenFile() {
        let config = OpenFileConfig(filePath: "/etc/hosts")
        let actionType = MenuActionType.openFile(config)

        let executor = ActionExecutorFactory.createExecutor(for: actionType)

        XCTAssertNotNil(executor, "Factory should create executor for openFile")
    }

    func testActionExecutorFactory_CreateExecutor_OpenApp() {
        let config = OpenAppConfig(applicationPath: "/Applications/Safari.app")
        let actionType = MenuActionType.openApp(config)

        let executor = ActionExecutorFactory.createExecutor(for: actionType)

        XCTAssertNotNil(executor, "Factory should create executor for openApp")
    }

    func testActionExecutorFactory_CreateExecutor_CaptureScreenshot() {
        let config = ScreenshotConfig()
        let actionType = MenuActionType.captureScreenshot(config)

        let executor = ActionExecutorFactory.createExecutor(for: actionType)

        XCTAssertNotNil(executor, "Factory should create executor for captureScreenshot")
    }

    func testActionExecutorFactory_CreateExecutor_LegacyCustom() {
        let actionType = MenuActionType.custom("someCommand")

        let executor = ActionExecutorFactory.createExecutor(for: actionType)

        XCTAssertNil(executor, "Factory should return nil for legacy custom action")
    }

    // MARK: - ActionError Tests

    func testActionError_ErrorDescription_InvalidPath() {
        let error = ActionError.invalidPath("/some/path")
        let description = error.errorDescription

        XCTAssertNotNil(description)
        XCTAssertTrue(description!.contains("Invalid path"), "Description should mention 'Invalid path'")
        XCTAssertTrue(description!.contains("/some/path"), "Description should include the path")
    }

    func testActionError_ErrorDescription_InvalidURL() {
        let error = ActionError.invalidURL("bad-url")
        let description = error.errorDescription

        XCTAssertNotNil(description)
        XCTAssertTrue(description!.contains("Invalid URL"), "Description should mention 'Invalid URL'")
        XCTAssertTrue(description!.contains("bad-url"), "Description should include the URL")
    }

    func testActionError_ErrorDescription_PermissionDenied() {
        let error = ActionError.permissionDenied("access denied")
        let description = error.errorDescription

        XCTAssertNotNil(description)
        XCTAssertTrue(description!.contains("Permission denied"), "Description should mention 'Permission denied'")
        XCTAssertTrue(description!.contains("access denied"), "Description should include the message")
    }

    func testActionError_ErrorDescription_ExecutionFailed() {
        let error = ActionError.executionFailed("command failed")
        let description = error.errorDescription

        XCTAssertNotNil(description)
        XCTAssertTrue(description!.contains("Execution failed"), "Description should mention 'Execution failed'")
        XCTAssertTrue(description!.contains("command failed"), "Description should include the message")
    }

    func testActionError_ErrorDescription_NotSupported() {
        let error = ActionError.notSupported("feature not available")
        let description = error.errorDescription

        XCTAssertNotNil(description)
        XCTAssertTrue(description!.contains("Not supported"), "Description should mention 'Not supported'")
        XCTAssertTrue(description!.contains("feature not available"), "Description should include the message")
    }
}
