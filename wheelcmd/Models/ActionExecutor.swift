//
//  ActionExecutor.swift
//  wheelcmd
//
//  Action execution module for wheel menu actions
//

import Foundation
import UserNotifications
import AppKit
import CoreGraphics

// MARK: - Action Result
enum ActionResult {
    case success
    case failure(Error)
    
    var isSuccess: Bool {
        switch self {
        case .success: return true
        case .failure: return false
        }
    }
    
    var error: Error? {
        switch self {
        case .success: return nil
        case .failure(let error): return error
        }
    }
}

// MARK: - Action Error
enum ActionError: LocalizedError {
    case invalidPath(String)
    case invalidURL(String)
    case permissionDenied(String)
    case executionFailed(String)
    case notSupported(String)
    
    var errorDescription: String? {
        switch self {
        case .invalidPath(let path):
            return "Invalid path: \(path)"
        case .invalidURL(let url):
            return "Invalid URL: \(url)"
        case .permissionDenied(let message):
            return "Permission denied: \(message)"
        case .executionFailed(let message):
            return "Execution failed: \(message)"
        case .notSupported(let message):
            return "Not supported: \(message)"
        }
    }
}

// MARK: - Action Executor Protocol
protocol ActionExecutor {
    /// Execute the action
    /// - Returns: ActionResult indicating success or failure
    func execute() async -> ActionResult
    
    /// Check if the action can be executed (permissions, prerequisites, etc.)
    /// - Returns: true if the action can be executed, false otherwise
    func canExecute() -> Bool
    
    /// Get a description of the action
    var description: String { get }
}

// MARK: - Shell Executor Helper
class ShellExecutor {
    /// Execute a shell command with arguments
    static func execute(command: String, arguments: [String] = [], captureOutput: ((String, String) -> Void)? = nil) async -> (ActionResult, Int32) {
        return await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: command)
            process.arguments = arguments

            var environment = ProcessInfo.processInfo.environment
            let userHome = FileManager.default.homeDirectoryForCurrentUser.path

            let pathComponents = [
                "/usr/local/bin",
                "/opt/homebrew/bin",
                "\(userHome)/.local/bin",
                "\(userHome)/bin",
                environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            ]
            environment["PATH"] = pathComponents.joined(separator: ":")
            environment["HOME"] = userHome

            process.environment = environment

            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            // Serial queue guards concurrent appends from readability-handler threads
            let outputQueue = DispatchQueue(label: "com.wheelcmd.actionexecutor.output")
            var stdoutData = Data()
            var stderrData = Data()

            if let captureHandler = captureOutput {
                outputPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if !data.isEmpty {
                        outputQueue.sync { stdoutData.append(data) }
                        if let str = String(data: data, encoding: .utf8) {
                            captureHandler(str, "")
                        }
                    }
                }

                errorPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if !data.isEmpty {
                        outputQueue.sync { stderrData.append(data) }
                        if let str = String(data: data, encoding: .utf8) {
                            captureHandler("", str)
                        }
                    }
                }
            }

            do {
                try process.run()

                // Terminate the process if it hasn't exited within 30 seconds
                let timeoutSeconds: Double = 30
                var timedOut = false
                let timeoutItem = DispatchWorkItem {
                    if process.isRunning {
                        timedOut = true
                        process.terminate()
                    }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSeconds, execute: timeoutItem)

                process.waitUntilExit()
                timeoutItem.cancel()  // no-op if already fired; disarms if process exited first

                // Clean up handlers before draining remaining data
                outputPipe.fileHandleForReading.readabilityHandler = nil
                errorPipe.fileHandleForReading.readabilityHandler = nil

                // Drain any data buffered after the last readability callback
                let remainingStdout = outputPipe.fileHandleForReading.availableData
                let remainingStderr = errorPipe.fileHandleForReading.availableData

                outputQueue.sync {
                    if !remainingStdout.isEmpty { stdoutData.append(remainingStdout) }
                    if !remainingStderr.isEmpty { stderrData.append(remainingStderr) }
                }

                if !remainingStdout.isEmpty, let captureHandler = captureOutput,
                   let str = String(data: remainingStdout, encoding: .utf8) {
                    captureHandler(str, "")
                }
                if !remainingStderr.isEmpty, let captureHandler = captureOutput,
                   let str = String(data: remainingStderr, encoding: .utf8) {
                    captureHandler("", str)
                }

                if timedOut {
                    return (.failure(ActionError.executionFailed("Script timed out after \(Int(timeoutSeconds)) seconds")), process.terminationStatus)
                }

                let exitCode = process.terminationStatus

                if exitCode == 0 {
                    let outputString = outputQueue.sync { String(data: stdoutData, encoding: .utf8) ?? "" }
                    if !outputString.isEmpty && captureOutput == nil {
                        print("Command output: \(outputString)")
                    }
                    return (.success, exitCode)
                } else {
                    let errorString = outputQueue.sync { String(data: stderrData, encoding: .utf8) ?? "Unknown error" }
                    return (.failure(ActionError.executionFailed("Command failed with status \(exitCode): \(errorString)")), exitCode)
                }
            } catch {
                return (.failure(ActionError.executionFailed("Failed to execute command: \(error.localizedDescription)")), -1)
            }
        }.value
    }
    
    /// Execute a shell script via /bin/sh
    static func executeScript(script: String, captureOutput: ((String, String) -> Void)? = nil) async -> (ActionResult, Int32) {
        return await execute(command: "/bin/sh", arguments: ["-c", script], captureOutput: captureOutput)
    }
}

// MARK: - Execute Script Action
public class ExecuteScriptAction: ActionExecutor {
    private let scriptPath: String
    private let arguments: [String]
    private let enableDynamicArguments: Bool
    
    public init(scriptPath: String, arguments: [String] = [], enableDynamicArguments: Bool = false) {
        self.scriptPath = scriptPath
        self.arguments = arguments
        self.enableDynamicArguments = enableDynamicArguments
    }
    
    var description: String {
        return "Execute script: \(scriptPath)"
    }
    
    func canExecute() -> Bool {
        let fileManager = FileManager.default
        
        // Expand tilde and resolve path
        let expandedPath = (scriptPath as NSString).expandingTildeInPath
        
        // Check if file exists (don't require executable permission, we'll use sh if needed)
        return fileManager.fileExists(atPath: expandedPath)
    }
    
    func execute() async -> ActionResult {
        let expandedPath = (scriptPath as NSString).expandingTildeInPath
        
        guard FileManager.default.fileExists(atPath: expandedPath) else {
            return .failure(ActionError.invalidPath("Script not found: \(scriptPath)"))
        }
        
        if enableDynamicArguments {
            // Show input dialog for arguments
            return await withCheckedContinuation { continuation in
                DispatchQueue.main.async {
                    VariableResolver.shared.showSimpleInput { inputText in
                        Task {
                            // Check if user cancelled
                            guard let input = inputText else {
                                // User cancelled, don't execute
                                continuation.resume(returning: .failure(ActionError.executionFailed("Cancelled by user")))
                                return
                            }
                            
                            // Combine configured arguments with user input
                            var args = self.arguments
                            if !input.isEmpty {
                                args.append(contentsOf: input.split(separator: " ").map(String.init))
                            }
                            let result = await self.executeScript(path: expandedPath, arguments: args)
                            continuation.resume(returning: result)
                        }
                    }
                }
            }
        } else {
            // Execute directly with configured arguments
            return await executeScript(path: expandedPath, arguments: arguments)
        }
    }
    
    private func executeScript(path: String, arguments: [String]) async -> ActionResult {
        print("Executing script: \(path) with arguments: \(arguments)")
        
        // Make script executable if it isn't already
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: path) {
            do {
                let attributes = try fileManager.attributesOfItem(atPath: path)
                var permissions = (attributes[.posixPermissions] as? NSNumber)?.uint16Value ?? 0
                // Add execute permission for owner if not present (u+x)
                permissions |= 0o100
                try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
            } catch {
                // Silently continue if unable to set permissions
            }
        }
        
        // Start execution logging
        let logId = ExecutionLogManager.shared.startExecution(scriptPath: path, arguments: arguments)
        
        // Capture output callback
        let outputHandler: (String, String) -> Void = { stdout, stderr in
            if !stdout.isEmpty || !stderr.isEmpty {
                ExecutionLogManager.shared.updateOutput(id: logId, stdout: stdout, stderr: stderr)
            }
        }
        
        // Execute script
        let result: ActionResult
        let exitCode: Int32
        
        // Execute script through a login shell to inherit user's environment
        // This ensures tools like oci, aws, etc. are found in PATH
        let shellArgs = ["-l", "-c", "\"\(path)\" \(arguments.map { "\"\($0)\"" }.joined(separator: " "))"]
        (result, exitCode) = await ShellExecutor.execute(command: "/bin/zsh", arguments: shellArgs, captureOutput: outputHandler)
        
        // Complete execution logging
        ExecutionLogManager.shared.completeExecution(id: logId, exitCode: exitCode)
        
        return result
    }
}

// MARK: - Open Folder Action
public class OpenFolderAction: ActionExecutor {
    private let folderPath: String
    
    public init(folderPath: String) {
        self.folderPath = folderPath
    }
    
    var description: String {
        return "Open folder: \(folderPath)"
    }
    
    func canExecute() -> Bool {
        let expandedPath = (folderPath as NSString).expandingTildeInPath
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: expandedPath, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }
    
    func execute() async -> ActionResult {
        let expandedPath = (folderPath as NSString).expandingTildeInPath
        
        guard canExecute() else {
            return .failure(ActionError.invalidPath("Folder not found: \(folderPath)"))
        }
        
        print("Opening folder: \(expandedPath)")
        // Use shell command 'open' to open folder in Finder
        let (result, _) = await ShellExecutor.execute(command: "/usr/bin/open", arguments: [expandedPath])
        return result
    }
}

// MARK: - Open File Action
public class OpenFileAction: ActionExecutor {
    private let filePath: String
    private let applicationPath: String?
    
    public init(filePath: String, applicationPath: String? = nil) {
        self.filePath = filePath
        self.applicationPath = applicationPath
    }
    
    var description: String {
        if let appPath = applicationPath {
            return "Open file: \(filePath) with \(appPath)"
        }
        return "Open file: \(filePath)"
    }
    
    func canExecute() -> Bool {
        let expandedPath = (filePath as NSString).expandingTildeInPath
        let exists = FileManager.default.fileExists(atPath: expandedPath)
        
        // If application path is specified, check if it exists
        if let appPath = applicationPath {
            let expandedAppPath = (appPath as NSString).expandingTildeInPath
            let appExists = FileManager.default.fileExists(atPath: expandedAppPath)
            return exists && appExists
        }
        
        return exists
    }
    
    func execute() async -> ActionResult {
        let expandedPath = (filePath as NSString).expandingTildeInPath
        
        guard FileManager.default.fileExists(atPath: expandedPath) else {
            return .failure(ActionError.invalidPath("File not found: \(filePath)"))
        }
        
        if let appPath = applicationPath {
            let expandedAppPath = (appPath as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: expandedAppPath) else {
                return .failure(ActionError.invalidPath("Application not found: \(appPath)"))
            }
            
            print("Opening file: \(expandedPath) with application: \(expandedAppPath)")
            // Use shell command 'open -a' to open file with specific application
            let (result, _) = await ShellExecutor.execute(command: "/usr/bin/open", arguments: ["-a", expandedAppPath, expandedPath])
            return result
        } else {
            print("Opening file: \(expandedPath)")
            // Use shell command 'open' to open file with default application
            let (result, _) = await ShellExecutor.execute(command: "/usr/bin/open", arguments: [expandedPath])
            return result
        }
    }
}

// MARK: - Open URL Action
public class OpenURLAction: ActionExecutor {
    private let urlString: String
    
    public init(urlString: String) {
        self.urlString = urlString
    }
    
    var description: String {
        return "Open URL: \(urlString)"
    }
    
    func canExecute() -> Bool {
        return URL(string: urlString) != nil
    }
    
    func execute() async -> ActionResult {
        guard let _ = URL(string: urlString) else {
            return .failure(ActionError.invalidURL("Invalid URL: \(urlString)"))
        }
        
        print("Opening URL: \(urlString)")
        // Use shell command 'open' to open URL in default browser
        let (result, _) = await ShellExecutor.execute(command: "/usr/bin/open", arguments: [urlString])
        return result
    }
}

// MARK: - Open App Action
public class OpenAppAction: ActionExecutor {
    private let applicationPath: String
    
    public init(applicationPath: String) {
        self.applicationPath = applicationPath
    }
    
    var description: String {
        return "Open application: \(applicationPath)"
    }
    
    func canExecute() -> Bool {
        let expandedPath = (applicationPath as NSString).expandingTildeInPath
        return FileManager.default.fileExists(atPath: expandedPath)
    }
    
    func execute() async -> ActionResult {
        let expandedPath = (applicationPath as NSString).expandingTildeInPath
        
        guard FileManager.default.fileExists(atPath: expandedPath) else {
            return .failure(ActionError.invalidPath("Application not found: \(applicationPath)"))
        }
        
        print("Opening application: \(expandedPath)")
        
        // Check if we should activate already-running apps
        let shouldActivate = AppSettings.shared.activateIfRunning
        
        if shouldActivate {
            // Try to get bundle identifier from the app bundle
            if let bundle = Bundle(path: expandedPath),
               let bundleId = bundle.bundleIdentifier {
                
                // Check if app is already running
                let runningApps = NSWorkspace.shared.runningApplications
                if let runningApp = runningApps.first(where: { $0.bundleIdentifier == bundleId }) {
                    print("Application is already running, activating: \(bundleId)")
                    
                    // Activate the app (bring to front)
                    let activated = runningApp.activate(options: .activateIgnoringOtherApps)
                    
                    if activated {
                        return .success
                    } else {
                        print("Failed to activate running app, falling back to open command")
                    }
                }
            }
        }
        
        // Use shell command 'open -a' to launch application (or fall back if activation failed)
        let (result, _) = await ShellExecutor.execute(command: "/usr/bin/open", arguments: ["-a", expandedPath])
        return result
    }
}

// MARK: - Screen Recording Permission
/// Helper around the Screen Recording TCC permission required by `screencapture`.
/// Without this grant, `screencapture` fails with "could not create image from rect".
enum ScreenRecordingPermission {
    /// Whether we've already triggered the system prompt this launch.
    private static var didRequestThisSession = false

    /// True if the app already holds Screen Recording permission (no prompt).
    static var isGranted: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Ensures Screen Recording permission. Returns whether access is currently granted.
    ///
    /// The first time it's needed we trigger the native system prompt (which itself
    /// offers an "Open System Settings" button) and show nothing else, so two dialogs
    /// never stack. On a later attempt that's still not granted, we show a single
    /// alert that deep-links to the Screen Recording settings pane.
    @MainActor
    @discardableResult
    static func ensureGranted() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }

        if !didRequestThisSession {
            didRequestThisSession = true
            // Shows the native prompt when undetermined. The grant only takes effect
            // after relaunch, so we deliberately don't also show our own alert here.
            CGRequestScreenCaptureAccess()
            return CGPreflightScreenCaptureAccess()
        }

        // Already asked this session and still not granted. On macOS the Screen
        // Recording grant is not picked up by the *running* process until it is
        // relaunched — so `CGPreflightScreenCaptureAccess()` keeps returning false
        // even after the user flips the toggle. Retrying without relaunching is what
        // produces the "permission loop". Offer to relaunch directly to break it.
        let alert = NSAlert()
        alert.messageText = "Enable Screen Recording for wheelcmd"
        alert.informativeText = "wheelcmd needs Screen Recording access to capture screenshots and recordings.\n\n1. Open System Settings → Privacy & Security → Screen Recording and turn on wheelcmd.\n2. Relaunch wheelcmd so the change takes effect (the toggle alone won't apply until relaunch)."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Relaunch wheelcmd")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        case .alertSecondButtonReturn:
            relaunchApp()
        default:
            break
        }
        return false
    }

    /// Relaunches wheelcmd as a fresh process, then terminates this one. Used to
    /// apply a just-granted Screen Recording permission (TCC only takes effect for
    /// the new launch).
    @MainActor
    static func relaunchApp() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

// MARK: - Capture Screenshot Action
public class CaptureScreenshotAction: ActionExecutor {
    public enum CaptureType {
        case screen
        case frontWindow
        case selection
    }
    
    private let captureType: CaptureType
    private let savePath: String?
    private let displayNumber: Int?
    private let openAfterCapture: Bool

    // Static date formatter for efficiency
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter
    }()
    
    public init(captureType: CaptureType, savePath: String? = nil, displayNumber: Int? = nil, openAfterCapture: Bool = false) {
        self.captureType = captureType
        self.savePath = savePath
        self.displayNumber = displayNumber
        self.openAfterCapture = openAfterCapture
    }
    
    var description: String {
        switch captureType {
        case .screen:
            return "Capture screenshot of screen"
        case .frontWindow:
            return "Capture screenshot of front window"
        case .selection:
            return "Capture screenshot of selected area"
        }
    }
    
    func canExecute() -> Bool {
        // screencapture is available on all macOS versions
        return FileManager.default.fileExists(atPath: "/usr/sbin/screencapture")
    }
    
    /// Outcome of an interactive screenshot capture. `.cancelled` means the user
    /// dismissed an interactive capture (e.g. Esc) without producing an image — the
    /// caller can use this to re-offer the mode chooser.
    enum CaptureOutcome {
        case captured
        case cancelled
        case failure(Error)
    }

    func execute() async -> ActionResult {
        switch await performCapture() {
        case .captured, .cancelled:
            return .success
        case .failure(let error):
            return .failure(error)
        }
    }

    /// The real capture, reporting whether an image was produced, the interactive
    /// capture was cancelled, or it failed.
    func performCapture() async -> CaptureOutcome {
        guard FeatureFlags.captureEnabled else {
            return .failure(ActionError.notSupported(
                "Screenshot capture is turned off in this version of wheelcmd."
            ))
        }
        guard canExecute() else {
            return .failure(ActionError.notSupported("screencapture command not found"))
        }

        // screencapture needs Screen Recording permission on macOS 10.15+. Without it
        // the command fails with "could not create image from rect". Request/guide here.
        let hasScreenRecording = await MainActor.run { ScreenRecordingPermission.ensureGranted() }
        guard hasScreenRecording else {
            return .failure(ActionError.notSupported(
                "Screen Recording permission is required. Enable wheelcmd in System Settings → Privacy & Security → Screen Recording, then try again."
            ))
        }

        let timestamp = Self.dateFormatter.string(from: Date())
        let type: String
        switch captureType {
        case .screen:
            type = "screen"
        case .frontWindow:
            type = "window"
        case .selection:
            type = "selection"
        }
        let filename = "screenshot-\(type)-\(timestamp).png"

        // Resolve the destination folder the user configured. We do NOT save there
        // directly: the capture goes to a temporary file and is only committed to this
        // folder if the user picks "Save" in the preview, so a discarded shot leaves
        // nothing behind on disk.
        let destinationFolder: String
        if let customPath = self.savePath {
            destinationFolder = (customPath as NSString).expandingTildeInPath
        } else if let desktopPath = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.path {
            destinationFolder = desktopPath
        } else {
            return .failure(ActionError.executionFailed("Could not find Desktop directory"))
        }

        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(filename)
        let tempPath = tempURL.path
        print("Capturing screenshot to temp: \(tempPath)")

        // Build screencapture command arguments (capture to the temp path)
        var arguments: [String] = []

        switch captureType {
        case .screen:
            // Capture entire screen without sound
            if let displayNum = displayNumber {
                // -D specifies which display (1-indexed)
                arguments = ["-x", "-D", "\(displayNum)", tempPath]
            } else {
                // Capture main display if no display specified
                arguments = ["-x", tempPath]
            }
        case .frontWindow:
            // Capture front window without sound and without window shadow
            arguments = ["-x", "-o", "-w", tempPath]
        case .selection:
            // Capture selected area interactively - user draws rectangle
            // -i enables interactive mode, -x disables sound
            arguments = ["-i", "-x", tempPath]
        }

        let (result, _) = await ShellExecutor.execute(command: "/usr/sbin/screencapture", arguments: arguments)

        if case .failure(let error) = result {
            return .failure(error)
        }

        // An interactive selection the user cancelled produces no file — nothing to preview.
        guard FileManager.default.fileExists(atPath: tempPath) else {
            return .cancelled
        }

        // Shutter click at the moment of capture.
        ScreenshotSound.playShutter()

        // Hand off to the preview (slides out from the bottom-left). No notification —
        // the preview itself is the feedback. `openAfterCapture` jumps straight to the editor.
        await ScreenshotPreviewManager.shared.present(
            imageURL: tempURL,
            destinationFolder: destinationFolder,
            fileName: filename,
            openInEditor: openAfterCapture
        )

        return .captured
    }
}

// MARK: - Run Automation Action
/// Runs a saved automation from the wheel (manual trigger; the record need not be
/// enabled). The scheduler does the running so logs / last-run land in one place.
public class RunAutomationAction: ActionExecutor {
    private let automationID: UUID?

    public init(automationID: UUID?) {
        self.automationID = automationID
    }

    var description: String {
        "Run automation: \(automationID?.uuidString ?? "none selected")"
    }

    func canExecute() -> Bool {
        guard let automationID else { return false }
        return MainActor.assumeIsolated { AutomationStore.shared.automation(id: automationID) != nil }
    }

    func execute() async -> ActionResult {
        guard let automationID else {
            return .failure(ActionError.notSupported("No automation selected for this item."))
        }
        guard let record = await AutomationScheduler.shared.run(id: automationID) else {
            // nil = unknown id, or already running.
            let exists = await MainActor.run { AutomationStore.shared.automation(id: automationID) != nil }
            return exists
                ? .failure(ActionError.executionFailed("That automation is already running."))
                : .failure(ActionError.invalidPath("Automation not found — it may have been deleted."))
        }
        if record.exitCode == 0 { return .success }
        return .failure(ActionError.executionFailed("Automation exited with code \(record.exitCode). See Settings → Automations for the log."))
    }
}

// MARK: - Action Executor Factory
public class ActionExecutorFactory {
    /// Current screen where the radial menu was opened
    static var currentScreen: NSScreen? = nil
    
    /// Get display number for the current screen (1-indexed for screencapture -D flag)
    private static func getCurrentDisplayNumber() -> Int? {
        guard let screen = currentScreen else { return nil }
        
        // Get all screens and find the index
        let screens = NSScreen.screens
        if let index = screens.firstIndex(of: screen) {
            // screencapture uses 1-indexed display numbers
            return index + 1
        }
        return nil
    }
    
    /// Create an action executor from a MenuActionType
    static func createExecutor(for actionType: MenuActionType) -> ActionExecutor? {
        switch actionType {
        case .scriptAction(let config):
            return ExecuteScriptAction(scriptPath: config.scriptPath, arguments: config.arguments, enableDynamicArguments: config.enableDynamicArguments)
        case .openFolder(let path):
            return OpenFolderAction(folderPath: path)
        case .openFile(let config):
            return OpenFileAction(filePath: config.filePath, applicationPath: config.applicationPath)
        case .openApp(let config):
            return OpenAppAction(applicationPath: config.applicationPath)
        case .openURL(let url):
            return OpenURLAction(urlString: url)
        case .captureScreenshot(let config):
            let captureType: CaptureScreenshotAction.CaptureType
            switch config.captureMode {
            case .fullScreen:
                captureType = .screen
            case .frontWindow:
                captureType = .frontWindow
            case .selection:
                captureType = .selection
            }
            // Pass display number for full screen captures
            let displayNum = (config.captureMode == .fullScreen) ? getCurrentDisplayNumber() : nil
            return CaptureScreenshotAction(captureType: captureType, savePath: config.saveToFolder, displayNumber: displayNum, openAfterCapture: config.openAfterCapture)
        case .runAutomation(let config):
            return RunAutomationAction(automationID: config.automationID)
        case .custom, .runScript, .sendKeys:
            // Legacy action types - not handled by new executor
            return nil
        }
    }
    
    /// Execute an action and show user notification on error using UserNotifications framework
    static func executeAction(_ actionType: MenuActionType) async {
        guard let executor = createExecutor(for: actionType) else {
            print("No executor available for action type: \(actionType.description)")
            return
        }
        
        print("Executing action: \(executor.description)")
        
        let result = await executor.execute()
        
        switch result {
        case .success:
            print("Action executed successfully")
        case .failure(let error):
            print("Action failed: \(error.localizedDescription)")

            // Show error notification to user
            await NotificationHelper.showNotification(
                title: "Action Failed",
                message: error.localizedDescription
            )
        }
    }

    /// Run a screenshot capture and report whether an image was produced, the
    /// interactive capture was cancelled, or it failed. Used by the wheel's
    /// "bypass to default mode" flow so it can re-offer the chooser on cancel.
    /// Errors are surfaced to the user the same way `executeAction` does.
    static func performScreenshotCapture(_ config: ScreenshotConfig) async -> CaptureScreenshotAction.CaptureOutcome {
        guard let action = createExecutor(for: .captureScreenshot(config)) as? CaptureScreenshotAction else {
            return .failure(ActionError.notSupported("Screenshot capture is unavailable"))
        }
        let outcome = await action.performCapture()
        if case .failure(let error) = outcome {
            print("Screenshot capture failed: \(error.localizedDescription)")
            await NotificationHelper.showNotification(
                title: "Action Failed",
                message: error.localizedDescription
            )
        }
        return outcome
    }
}

// MARK: - Notification Helper
class NotificationHelper {
    /// Ensures we only surface the "open notification settings" recovery alert once per launch.
    private static var didOfferNotificationSettings = false

    /// Proactively request notification authorization (called at app launch) so the
    /// system prompt appears seamlessly rather than on the first action. Safe to call
    /// repeatedly: macOS only shows the prompt while the status is undetermined.
    static func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Show a user notification
    static func showNotification(title: String, message: String) async {
        let center = UNUserNotificationCenter.current()

        // Request permission if not already granted
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                if !granted {
                    await offerNotificationSettings()
                    return
                }
            } catch {
                print("Failed to request notification authorization: \(error.localizedDescription)")
                return
            }
        } else if settings.authorizationStatus == .denied {
            // The system won't re-prompt once denied/dismissed, so guide the user to settings.
            await offerNotificationSettings()
            return
        }

        // Create notification content
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        content.sound = .default
        
        // Create request with unique identifier
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil  // Show immediately
        )
        
        // Deliver notification
        try? await center.add(request)
    }

    /// When notifications are disabled, present a single (per-launch) recovery alert
    /// that deep-links to the Notifications settings pane so the user can re-enable them.
    @MainActor
    private static func offerNotificationSettings() {
        guard !didOfferNotificationSettings else { return }
        didOfferNotificationSettings = true

        let alert = NSAlert()
        alert.messageText = "Enable Notifications for wheelcmd"
        alert.informativeText = "Turn on notifications so wheelcmd can confirm actions like screenshots.\n\nOpen System Settings → Notifications → wheelcmd."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
