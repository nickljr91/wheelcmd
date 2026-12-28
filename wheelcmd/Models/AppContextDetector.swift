//
//  AppContextDetector.swift
//  wheelcmd
//
//  Detects the currently focused front app on macOS
//

import Foundation
import AppKit
import Combine

// MARK: - App Context Information
struct AppContext: Equatable, Codable, Hashable {
    let bundleIdentifier: String
    let appName: String
    /// Path to the application bundle (not serialized)
    let appPath: String?
    
    init(bundleIdentifier: String, appName: String, appPath: String? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.appPath = appPath
    }
    
    /// Global context used when no specific app is detected or for global menus
    static let global = AppContext(bundleIdentifier: "global", appName: "Global")
    
    var isGlobal: Bool {
        return bundleIdentifier == "global"
    }
    
    var displayName: String {
        return isGlobal ? "Global (All Apps)" : appName
    }
    
    /// Returns the application icon as NSImage
    func getAppIcon() -> NSImage? {
        if isGlobal {
            return NSImage(systemSymbolName: "globe", accessibilityDescription: "Global")
        }
        
        // Try to get icon from app path first
        if let path = appPath {
            return NSWorkspace.shared.icon(forFile: path)
        }
        
        // Try to find app by bundle identifier
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return NSWorkspace.shared.icon(forFile: appURL.path)
        }
        
        // Fallback to generic app icon
        return NSImage(systemSymbolName: "app.fill", accessibilityDescription: appName)
    }
    
    // Custom coding to exclude appPath from serialization
    enum CodingKeys: String, CodingKey {
        case bundleIdentifier
        case appName
    }
    
    // Custom decoder to handle appPath not being in JSON
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleIdentifier = try container.decode(String.self, forKey: .bundleIdentifier)
        appName = try container.decode(String.self, forKey: .appName)
        appPath = nil // Not serialized
    }
    
    // Custom encoder to exclude appPath
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bundleIdentifier, forKey: .bundleIdentifier)
        try container.encode(appName, forKey: .appName)
    }
}

// MARK: - App Context Detector
class AppContextDetector: ObservableObject {
    static let shared = AppContextDetector()
    
    @Published private(set) var currentContext: AppContext = .global
    
    private var workspaceObserver: NSObjectProtocol?
    
    init() {
        setupWorkspaceObserver()
        detectCurrentApp()
    }
    
    deinit {
        if let observer = workspaceObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    
    // MARK: - Public API
    
    /// Returns the current frontmost app context
    func getCurrentContext() -> AppContext {
        return currentContext
    }
    
    /// Manually triggers a refresh of the current app context
    func refresh() {
        detectCurrentApp()
    }
    
    /// Returns true if the given bundle identifier matches the current frontmost app
    func isFrontmost(bundleIdentifier: String) -> Bool {
        return currentContext.bundleIdentifier == bundleIdentifier
    }
    
    /// Returns a list of running apps (for configuration UI)
    func getRecentApps() -> [AppContext] {
        var apps: [AppContext] = []
        
        // Get running applications
        let runningApps = NSWorkspace.shared.runningApplications
        
        for app in runningApps {
            // Only include regular applications (not background processes)
            guard app.activationPolicy == .regular,
                  let bundleId = app.bundleIdentifier,
                  let name = app.localizedName else {
                continue
            }
            
            let appPath = app.bundleURL?.path
            let context = AppContext(bundleIdentifier: bundleId, appName: name, appPath: appPath)
            if !apps.contains(context) {
                apps.append(context)
            }
        }
        
        // Sort alphabetically by name
        apps.sort { $0.appName.lowercased() < $1.appName.lowercased() }
        
        return apps
    }
    
    /// Returns a list of all installed applications from the Applications folder
    func getAllInstalledApps() -> [AppContext] {
        var apps: [AppContext] = []
        var seenBundleIds = Set<String>()
        
        // Search paths for applications
        let searchPaths = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            NSHomeDirectory() + "/Applications"
        ]
        
        let fileManager = FileManager.default
        
        for searchPath in searchPaths {
            guard let contents = try? fileManager.contentsOfDirectory(atPath: searchPath) else {
                continue
            }
            
            for item in contents {
                // Only process .app bundles
                guard item.hasSuffix(".app") else { continue }
                
                let appPath = (searchPath as NSString).appendingPathComponent(item)
                let appURL = URL(fileURLWithPath: appPath)
                
                // Try to get bundle info
                guard let bundle = Bundle(url: appURL),
                      let bundleId = bundle.bundleIdentifier else {
                    continue
                }
                
                // Skip duplicates
                guard !seenBundleIds.contains(bundleId) else { continue }
                seenBundleIds.insert(bundleId)
                
                // Get app name from bundle or filename
                let appName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                    ?? (item as NSString).deletingPathExtension
                
                let context = AppContext(bundleIdentifier: bundleId, appName: appName, appPath: appPath)
                apps.append(context)
            }
        }
        
        // Sort alphabetically by name
        apps.sort { $0.appName.lowercased() < $1.appName.lowercased() }
        
        return apps
    }
    
    // MARK: - Private Methods
    
    private func setupWorkspaceObserver() {
        // Observe when active application changes
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.handleAppActivation(notification)
        }
    }
    
    private func handleAppActivation(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleId = app.bundleIdentifier,
              let name = app.localizedName else {
            return
        }
        
        // Don't switch context for wheelcmd itself
        if bundleId == Bundle.main.bundleIdentifier {
            return
        }
        
        let appPath = app.bundleURL?.path
        let newContext = AppContext(bundleIdentifier: bundleId, appName: name, appPath: appPath)
        
        // Only update if context actually changed
        if currentContext != newContext {
            currentContext = newContext
        }
    }
    
    private func detectCurrentApp() {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleId = frontApp.bundleIdentifier,
              let name = frontApp.localizedName else {
            currentContext = .global
            return
        }
        
        // Don't set wheelcmd as the context
        if bundleId == Bundle.main.bundleIdentifier {
            return
        }
        
        let appPath = frontApp.bundleURL?.path
        currentContext = AppContext(bundleIdentifier: bundleId, appName: name, appPath: appPath)
    }
}
