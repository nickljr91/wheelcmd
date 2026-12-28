//
//  wheelcmdApp.swift
//  wheelcmd
//
//  Created by Long nguyen on 4/1/26.
//

import SwiftUI
import Combine

@main
struct wheelcmdApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @ObservedObject var appSettings = AppSettings.shared
    @ObservedObject var recorder = ScreenRecordingManager.shared
    @ObservedObject var updater = AppUpdater.shared
    @ObservedObject var menuBarCollapse = MenuBarCollapseManager.shared
    @ObservedObject var automationStore = AutomationStore.shared

    var body: some Scene {
        // Menu bar extra for the app
        MenuBarExtra {
            Text("wheelcmd")
                .font(.headline)
            Divider()
            if !AXIsProcessTrusted() {
                Button("⚠️ Enable Accessibility (hotkey disabled)…") {
                    appDelegate.promptForAccessibility()
                }
                Divider()
            }
            if FeatureFlags.captureEnabled, recorder.isRecording {
                Button("Stop Recording (\(recorder.elapsedDisplay))") {
                    Task { await ScreenRecordingManager.shared.stop() }
                }
                .keyboardShortcut("2", modifiers: [.command, .shift])
                Divider()
            }
            if appSettings.doublePressEnabled {
                Text("Press \(appSettings.wheelHotkeyDisplay) or \(appSettings.doublePressDisplay) to show menu")
                    .font(.caption)
            } else {
                Text("Press \(appSettings.wheelHotkeyDisplay) anywhere to show menu")
                    .font(.caption)
            }
            Divider()
            if appSettings.commandPaletteEnabled {
                Button("Ask AI (\(appSettings.searchHotkeyDisplay))…", systemImage: "sparkles") {
                    CommandPaletteController.shared.present()
                }
            }
            if !automationStore.automations.isEmpty {
                Menu {
                    ForEach(automationStore.automations) { automation in
                        Button(automation.name) {
                            Task { await AutomationScheduler.shared.run(id: automation.id) }
                        }
                    }
                    Divider()
                    Button("Manage Automations…") {
                        NotificationCenter.default.post(name: .openAutomationsSettings, object: nil)
                        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                    }
                } label: {
                    Label("Run Automation", systemImage: "clock.arrow.2.circlepath")
                }
            }
            if appSettings.commandPaletteEnabled || !automationStore.automations.isEmpty {
                Divider()
            }
            if FeatureFlags.captureEnabled, appSettings.usesBuiltInCapture {
                Button("Recent Screenshots…", systemImage: "photo.on.rectangle.angled") {
                    ScreenshotHistoryController.shared.present()
                }
                Button("Recent Recordings…", systemImage: "film.stack") {
                    RecordingHistoryController.shared.present()
                }
            }
            if appSettings.menuBarCollapseEnabled {
                Divider()
                Button(
                    menuBarCollapse.isCollapsed ? "Show Hidden Menu Bar Items" : "Hide Menu Bar Items",
                    systemImage: menuBarCollapse.isCollapsed ? "chevron.right.2" : "chevron.left.2"
                ) {
                    menuBarCollapse.toggle()
                }
            }
            Divider()
            if #available(macOS 13.0, *) {
                SettingsLink {
                    Text("Menu & Shortcuts…")
                }
                .keyboardShortcut(",", modifiers: .command)
            } else {
                Button("Menu & Shortcuts…") {
                    NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            Button("Check for Updates…") {
                updater.checkForUpdates()
            }
            .disabled(!updater.canCheckForUpdates)
            Button("What's New…") {
                WhatsNewController.shared.present()
            }
            Divider()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        } label: {
            if FeatureFlags.captureEnabled, recorder.isRecording {
                Image(systemName: "record.circle.fill")
            } else {
                Image("MenuBarIcon")
            }
        }

        // Settings window
        Settings {
            SettingsView()
        }
    }
}

// MARK: - App Delegate
class AppDelegate: NSObject, NSApplicationDelegate {
    var radialMenuPanel: RadialMenuPanel?
    var executionOverlayPanel: ExecutionOverlayPanel?
    var inputPromptPanel: InputPromptPanel?
    var globalEventMonitor: Any?
    var localEventMonitor: Any?
    var configManager = ConfigurationManager.shared
    var appSettings = AppSettings.shared
    var currentScreen: NSScreen? = nil
    
    // Double press detection state - synchronized for thread safety
    private let doublePressLock = NSLock()
    private var lastKeyPressTime: TimeInterval = 0
    private var lastKeyPressed: String = ""

    // Ensures the accessibility permission alert is shown at most once per launch
    private var didPromptForAccessibility = false

    // Settings window tracking: identity lets us detect open/close reliably even
    // though the window title changes with the selected tab.
    private weak var settingsWindow: NSWindow?
    private var settingsWindowIsOpen = false
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Start as menu bar only app (no Dock icon)
        NSApp.setActivationPolicy(.accessory)
        
        // Check if running UI tests - if so, reset to default state
        let isUITesting = CommandLine.arguments.contains("--uitesting")
        
        if isUITesting {
            // Clear UserDefaults to start with fresh data
            if let bundleID = Bundle.main.bundleIdentifier {
                UserDefaults.standard.removePersistentDomain(forName: bundleID)
                UserDefaults.standard.synchronize()
            }
            // Clear saved window frame positions (stored in global defaults, not app domain)
            // so the settings window opens at a default on-screen position during tests
            let keysToRemove = UserDefaults.standard.dictionaryRepresentation().keys.filter {
                $0.hasPrefix("NSWindow Frame")
            }
            for key in keysToRemove {
                UserDefaults.standard.removeObject(forKey: key)
            }
            UserDefaults.standard.synchronize()
        } else {
            // Normal app launch - configuration already loaded in ConfigurationManager.init()
        }
        
        // Create the floating panel
        radialMenuPanel = RadialMenuPanel()
        
        // Create the execution overlay panel (hidden by default)
        executionOverlayPanel = ExecutionOverlayPanel()
        
        // Give the ExecutionLogManager a reference to the panel so it can control visibility
        ExecutionLogManager.shared.overlayPanel = executionOverlayPanel
        
        // Create the input prompt panel (hidden by default)
        inputPromptPanel = InputPromptPanel()
        
        // Give the VariableResolver a reference to the panel so it can control visibility
        VariableResolver.shared.inputPanel = inputPromptPanel
        
        // Setup global keyboard monitor (works when app is not focused)
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            self?.handleKeyEvent(event)
        }
        
        // Setup local keyboard monitor (works when app is focused)
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            if self?.handleKeyEvent(event) == true {
                return nil
            }
            return event
        }
        
        // Monitor for Settings window opening/closing
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )
        
        // Request permissions sequentially so the prompts never stack on top of each other.
        requestStartupPermissions()

        // Menu-bar collapse (adds the chevron + separator status items when enabled).
        MenuBarCollapseManager.shared.start()

        // Automations: catch up anything due while we weren't running, then arm the timer.
        AutomationScheduler.shared.start()

        // "What's New": after an update, show the release notes for the versions skipped.
        WhatsNewController.shared.checkOnLaunch()
    }

    private func requestStartupPermissions() {
        // Only the seamless notification prompt runs at launch. We deliberately do
        // NOT prompt for Accessibility here — that modal fired on every launch and
        // was intrusive. Accessibility is instead surfaced on demand via the
        // "⚠️ Enable Accessibility…" menu-bar item (shown only when it's missing).
        Task {
            await NotificationHelper.requestAuthorizationIfNeeded()
        }
    }
    
    @objc func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        // Detect the Settings window by identity once known, else by the default
        // (Configuration) tab title on first open.
        let isSettings = (window === settingsWindow)
            || window.title.contains("Settings")
            || window.title.contains("Configuration")
        guard isSettings else { return }
        settingsWindow = window

        // Show the Dock icon and bring the app + window to the front.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)

        // Center on the display the user is working on — but only on a fresh open,
        // so we don't yank the window back if they move it and later refocus it.
        if !settingsWindowIsOpen {
            settingsWindowIsOpen = true
            DispatchQueue.main.async { Self.centerOnActiveScreen(window) }
        }
    }

    /// Centers a window on the screen under the mouse cursor (the display the user
    /// is currently working on — handles extended/multi-monitor setups), falling
    /// back to the main screen.
    private static func centerOnActiveScreen(_ window: NSWindow) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        var frame = window.frame
        frame.origin.x = visible.midX - frame.width / 2
        frame.origin.y = visible.midY - frame.height / 2
        window.setFrame(frame, display: true)
    }

    @objc func windowWillClose(_ notification: Notification) {
        // Reset the open flag so the next open re-centers on the active screen.
        if let window = notification.object as? NSWindow, window === settingsWindow {
            settingsWindowIsOpen = false
        }
        // Check if this is the last regular window
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            let regularWindows = NSApp.windows.filter { window in
                window.isVisible && 
                !window.className.contains("RadialMenuPanel") &&
                !window.className.contains("ExecutionOverlayPanel") &&
                !window.className.contains("InputPromptPanel") &&
                window.level == .normal
            }
            
            // If no regular windows are open, hide from Dock
            if regularWindows.isEmpty {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        if let monitor = globalEventMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = localEventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
    
    /// `wheelcmd://ask[?q=…]` (see AskInvocation.swift). Registered via CFBundleURLTypes.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let request = AskRequest.parse(url) else { continue }
            guard appSettings.commandPaletteEnabled else { return }
            CommandPaletteController.shared.handle(request)
            return   // one bar; ignore any further URLs in the batch
        }
    }

    @discardableResult
    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        // Global stop-recording hotkey (⇧⌘2) — active only while a recording is running.
        if FeatureFlags.captureEnabled,
           ScreenRecordingManager.shared.isRecording,
           event.type == .keyDown,
           event.keyCode == 19, // key "2"
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .shift] {
            Task { await ScreenRecordingManager.shared.stop() }
            return true
        }

        // Ask AI hotkey (default ⌥Space) — toggles the bar.
        if appSettings.commandPaletteEnabled && appSettings.matchesSearchHotkey(event) {
            CommandPaletteController.shared.toggle()
            return true
        }

        // Check for customizable wheel hotkey (only if double press is not enabled)
        if !appSettings.doublePressEnabled && appSettings.matchesWheelHotkey(event) {
            showRadialMenu()
            return true
        }
        
        // Check for double press (only if enabled)
        if appSettings.doublePressEnabled && appSettings.matchesDoublePressKey(event) {
            let currentTime = Date().timeIntervalSince1970
            let key = appSettings.extractKeyCode(from: event)
            
            // Thread-safe check and update of double press state
            doublePressLock.lock()
            let isDoublePress = key == lastKeyPressed && 
                                (currentTime - lastKeyPressTime) <= appSettings.doublePressTimeThreshold
            
            if isDoublePress {
                // Reset to prevent triple press
                lastKeyPressTime = 0
                lastKeyPressed = ""
                doublePressLock.unlock()
                
                showRadialMenu()
                return true
            } else {
                // Record this key press
                lastKeyPressTime = currentTime
                lastKeyPressed = key
                doublePressLock.unlock()
            }
        }
        
        // ESC to close
        if event.keyCode == 53 && (radialMenuPanel?.isVisible ?? false) {
            hideRadialMenu()
            return true
        }
        
        return false
    }
    
    private func showRadialMenu() {
        let mouseLocation = NSEvent.mouseLocation
        
        // Determine which screen the mouse is on
        currentScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
        
        // Update screen in ActionExecutorFactory for screenshot actions
        ActionExecutorFactory.currentScreen = currentScreen
        
        // Update overlay panel position for current screen
        executionOverlayPanel?.updatePosition(for: currentScreen)
        
        radialMenuPanel?.showAt(point: mouseLocation)
    }
    
    private func hideRadialMenu() {
        radialMenuPanel?.hideMenu()
    }
    
    /// Explicit, user-initiated accessibility prompt (from the menu-bar item).
    /// Always shows guidance, bypassing the once-per-launch auto guard.
    func promptForAccessibility() {
        didPromptForAccessibility = false
        presentAccessibilityAlert()
    }

    private func presentAccessibilityAlert() {
        // Only ever surface one accessibility prompt per launch.
        guard !didPromptForAccessibility else { return }
        didPromptForAccessibility = true

        DispatchQueue.main.async {
            // Re-check in case access was granted between scheduling and presenting.
            guard !AXIsProcessTrusted() else { return }

            let alert = NSAlert()
            alert.messageText = "Enable Accessibility for wheelcmd"
            alert.informativeText = "wheelcmd needs Accessibility access to detect its global keyboard shortcut.\n\nOpen System Settings → Privacy & Security → Accessibility and turn on wheelcmd."
            alert.alertStyle = .informational
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Later")

            // Bring the menu-bar-only app forward so the alert is visible.
            NSApp.activate(ignoringOtherApps: true)

            if alert.runModal() == .alertFirstButtonReturn {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}

// MARK: - Floating Panel for Radial Menu
class RadialMenuPanel: NSPanel {
    private var hostingView: NSHostingView<RadialMenuOverlayView>?
    private var menuState = RadialMenuState()
    private var configManager = ConfigurationManager.shared
    private var appContextDetector = AppContextDetector.shared
    private var panelLocalKeyMonitor: Any?
    private var panelGlobalKeyMonitor: Any?
    
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 600),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        // Configure panel to float above everything
        self.level = .screenSaver  // Higher level to float above all windows
        self.isOpaque = false
        self.backgroundColor = .clear
        // No window shadow: on a transparent panel with rounded SwiftUI content it renders
        // as a ragged black outline around the corners. The content draws its own .shadow.
        self.hasShadow = false
        // `.canJoinAllSpaces` makes the wheel appear on whichever Mission Control
        // desktop (Space) is currently active, so it never yanks you back to the
        // Space where it was first shown. `.stationary` is deliberately NOT used:
        // it pins a window to its origin Space and overrides canJoinAllSpaces, which
        // caused the wheel to always open on Desktop 1.
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = false
        
        // Make panel accessible for UI testing
        self.setAccessibilityRole(.window)
        self.setAccessibilitySubrole(.dialog)
        self.setAccessibilityLabel("wheelcmd radial menu")
        
        // Setup the SwiftUI content with both dismiss and mode switch handlers
        let contentView = RadialMenuOverlayView(
            state: menuState,
            configManager: configManager,
            onDismiss: { [weak self] in
                self?.hideMenu()
            },
            onModeSwitch: { [weak self] in
                self?.toggleMode()
            }
        )
        hostingView = NSHostingView(rootView: contentView)
        hostingView?.frame = self.contentRect(forFrameRect: self.frame)
        self.contentView = hostingView
        
    }
    
    deinit {
        if let monitor = panelLocalKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = panelGlobalKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: Type-to-ask

    /// The panel only takes key focus when type-to-ask is on. As a `.nonactivatingPanel`
    /// it can be key without activating the app, so the user's frontmost app stays
    /// active (shortcuts still land there) and gets its keyboard focus back when the
    /// wheel orders out.
    override var canBecomeKey: Bool { AppSettings.shared.wheelCapturesTyping }
    override var canBecomeMain: Bool { false }

    /// Printable keystrokes while the wheel is open close it and open the Ask AI bar
    /// with that character already typed. Modifier chords, the wheel's own hotkeys and
    /// control characters (Esc, arrows, Return…) are left to the responder chain.
    override func keyDown(with event: NSEvent) {
        if menuState.isVisible,
           let seed = RadialMenuPanel.typeToAskSeed(for: event, settings: AppSettings.shared) {
            hideMenu()
            CommandPaletteController.shared.present(prompt: seed)
            return
        }
        // Swallow everything else silently: the wheel has no other keyboard UI (Esc and
        // the hotkeys are handled by AppDelegate's monitor first) and NSWindow's default
        // `keyDown` would beep for every unhandled key now that the panel is key.
    }

    /// The text a key event should seed the Ask AI bar with, or nil if the event
    /// shouldn't trigger type-to-ask. Pure, so it's unit-testable.
    static func typeToAskSeed(for event: NSEvent, settings: AppSettings) -> String? {
        guard settings.wheelCapturesTyping, event.type == .keyDown, !event.isARepeat else { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.function) {
            return nil
        }
        // Never steal the wheel's own triggers (e.g. the double-press key).
        if settings.matchesWheelHotkey(event) || settings.matchesDoublePressKey(event) {
            return nil
        }
        guard let chars = event.characters, !chars.isEmpty else { return nil }
        // Printable only: no Esc/Return/Tab/arrows/function keys/space-as-first-char.
        let printable = chars.unicodeScalars.allSatisfy { scalar in
            !CharacterSet.controlCharacters.contains(scalar)
                && !CharacterSet.whitespacesAndNewlines.contains(scalar)
                && scalar.value < 0xF700   // NSUpArrowFunctionKey… private-use range
        }
        return printable ? chars : nil
    }
    
    /// Toggle between global and app mode
    private func toggleMode() {
        if menuState.menuMode.isGlobal {
            switchToAppMode()
        } else {
            switchToGlobalMode()
        }
    }
    
    private func switchToGlobalMode() {
        menuState.menuMode = .global
        // Resolve global menus
        configManager.resolveMenus(for: .global)
    }
    
    private func switchToAppMode() {
        menuState.menuMode = .app
        // Resolve menus for current app context
        configManager.resolveMenusForCurrentContext()
    }
    
    func showAt(point: NSPoint) {
        // Prevent showing if already visible
        guard !menuState.isVisible else {
            print("Menu is already visible, ignoring show request")
            return
        }
        
        // Reload configuration before showing (unless in UI testing mode)
        let isUITesting = CommandLine.arguments.contains("--uitesting")
        if !isUITesting {
            configManager.loadConfiguration()
        }
        
        // Get current app context
        let currentContext = appContextDetector.getCurrentContext()
        menuState.currentAppName = currentContext.appName
        
        // Check if there's app-specific configuration (drives the in-wheel "switch to app" hint).
        let appConfig = configManager.getAppConfiguration(bundleIdentifier: currentContext.bundleIdentifier)
        menuState.hasAppSpecificConfig = appConfig != nil
        
        // Reset to app mode when showing
        menuState.menuMode = .app
        
        // Resolve menus for current app context
        configManager.resolveMenusForCurrentContext()
        
        // Center the panel on the mouse position
        let panelSize = self.frame.size
        let origin = NSPoint(
            x: point.x - panelSize.width / 2,
            y: point.y - panelSize.height / 2
        )
        self.setFrameOrigin(origin)

        // Re-assert all-spaces membership at show time so the wheel opens on the
        // currently-active Mission Control desktop rather than switching Spaces.
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        // Show with animation
        menuState.isVisible = true
        self.orderFrontRegardless()
        // Take key focus (without activating the app) so typing reaches `keyDown`
        // for type-to-ask. `canBecomeKey` gates this on the setting.
        if canBecomeKey {
            self.makeKey()
        }
    }
    
    func hideMenu() {
        menuState.isVisible = false
        
        // Delay hiding to allow animation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.orderOut(nil)
        }
    }
}

// MARK: - Menu Mode (Global vs App-specific)
enum MenuMode {
    case app      // App-specific shortcuts (or global if no app config)
    case global   // Always show global shortcuts
    
    var isGlobal: Bool {
        return self == .global
    }
}

// MARK: - Observable State for Menu
class RadialMenuState: ObservableObject {
    @Published var isVisible: Bool = false
    @Published var menuMode: MenuMode = .app
    @Published var currentAppName: String = ""
    @Published var hasAppSpecificConfig: Bool = false
}

// MARK: - Overlay View with Radial Menu
struct RadialMenuOverlayView: View {
    @ObservedObject var state: RadialMenuState
    @ObservedObject var configManager: ConfigurationManager
    @ObservedObject var logManager = ExecutionLogManager.shared
    @ObservedObject var appSettings = AppSettings.shared
    var onDismiss: () -> Void
    var onModeSwitch: () -> Void
    
    // Layout constants - wheel outer radius + padding for the below-wheel toolbar/hint area
    private let wheelOuterRadius: CGFloat = 160
    private let hintPadding: CGFloat = 62
    private var quickActionsVerticalOffset: CGFloat { wheelOuterRadius + hintPadding }
    
    /// Use resolved menu items based on current app context
    var menuItems: [RadialMenuItem] {
        configManager.resolvedMenuItems.sorted(by: { $0.order < $1.order }).map { $0.toRadialMenuItem() }
    }
    
    /// Check if currently showing global menus (either by explicit mode or because app has no config)
    var isShowingGlobal: Bool {
        return state.menuMode.isGlobal || configManager.resolutionSource == "Global"
    }
    
    /// Whether mode switch is available
    var canSwitchMode: Bool {
        if isShowingGlobal {
            return state.hasAppSpecificConfig
        }
        return true
    }
    
    /// Target mode label for switch action
    var switchTargetLabel: String {
        if isShowingGlobal {
            return state.currentAppName.isEmpty ? "App" : state.currentAppName
        }
        return "Global"
    }
    
    /// Current mode label - shows actual source of displayed menus
    var currentModeLabel: String {
        if isShowingGlobal {
            return "Global"
        } else {
            return state.currentAppName.isEmpty ? "App" : state.currentAppName
        }
    }
    
    /// Icon for current mode
    var currentModeIcon: String {
        if isShowingGlobal {
            return "globe"
        } else {
            return "app.fill"
        }
    }
    
    var body: some View {
        ZStack {
            // Click outside to dismiss
            Color.black.opacity(0.01) // Nearly invisible but catches clicks
                .onTapGesture {
                    onDismiss()
                }
            
            if state.isVisible {
                ZStack {
                    RadialMenuView(items: menuItems, isVisible: $state.isVisible)
                    
                    // Quick action bar (CleanShot X style) + mode indicator, positioned below the wheel
                    VStack(spacing: 12) {
                        // The capture buttons always show: with the built-in stack hidden
                        // (`FeatureFlags.captureEnabled` off) they hand off to the app chosen
                        // in Settings → Capture (macOS Screenshot by default).
                        WheelQuickActionBar(
                            showsAsk: appSettings.commandPaletteEnabled,
                            screenshotIcon: QuickActionIcon.capture(.screenshot, settings: appSettings),
                            recordIcon: QuickActionIcon.capture(.recording, settings: appSettings),
                            screenshotLabel: QuickActionIcon.captureLabel(.screenshot, settings: appSettings),
                            recordLabel: QuickActionIcon.captureLabel(.recording, settings: appSettings),
                            onAsk: {
                                onDismiss()
                                // Let the wheel hide before the bar takes key focus.
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                    CommandPaletteController.shared.present()
                                }
                            },
                            onScreenshot: {
                                onDismiss()
                                if appSettings.captureProvider.isExternal || !FeatureFlags.captureEnabled {
                                    // Built-in capture is switched off: hand off to the chosen app
                                    // (macOS / CleanShot X / custom) by sending *its* shortcut. Wait for
                                    // the wheel to hide so the key lands on the user's frontmost app.
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                        ExternalCaptureLauncher.trigger(.screenshot)
                                    }
                                    return
                                }
                                // Let the wheel panel fully hide, then run the screenshot flow:
                                // the user's default mode (Settings → Default mode) fires
                                // immediately — Window drops into the native hover-to-pick
                                // highlight, Free Size into the crosshair region drag, Full Screen
                                // captures at once. Cancelling (Esc) reveals the mode chooser so
                                // they can switch modes (incl. Scrolling).
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    ScreenshotModeChooser.shared.present(
                                        config: AppSettings.shared.screenshotConfig
                                    )
                                }
                            },
                            onRecord: {
                                onDismiss()
                                if appSettings.captureProvider.isExternal || !FeatureFlags.captureEnabled {
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                        ExternalCaptureLauncher.trigger(.recording)
                                    }
                                    return
                                }
                                // Let the wheel fully hide, then either stop an active recording
                                // or open the mode chooser (Full Screen / Free Size / Window + audio).
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    if ScreenRecordingManager.shared.isRecording {
                                        Task { await ScreenRecordingManager.shared.stop() }
                                    } else if ScreenRecordingPermission.isGranted {
                                        RecordingModeChooser.shared.present()
                                    } else {
                                        // Prompt/guide for Screen Recording up front, so we don't run the
                                        // chooser + countdown only to fail the permission check afterward.
                                        ScreenRecordingPermission.ensureGranted()
                                    }
                                }
                            }
                        )

                        // Mode indicator and switch button positioned below the wheel center
                        VStack(spacing: 4) {
                        // Current mode indicator
                        HStack(spacing: 6) {
                            Image(systemName: currentModeIcon)
                                .font(.system(size: 12, weight: .medium))
                            Text(currentModeLabel)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.white.opacity(0.9))
                        
                        // Clickable switch area (only show if mode switch is available)
                        if canSwitchMode {
                            Button(action: {
                                onModeSwitch()
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.left.arrow.right")
                                        .font(.system(size: 10, weight: .medium))
                                    Text("Click here to switch to \(switchTargetLabel)")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .foregroundColor(.white.opacity(0.7))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(Color.white.opacity(0.1))
                                )
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering {
                                    NSCursor.pointingHand.push()
                                } else {
                                    NSCursor.pop()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(Color(red: 0.1, green: 0.1, blue: 0.1).opacity(0.85))
                    )
                    }
                    .offset(y: quickActionsVerticalOffset)
                }
                .transition(.scale.combined(with: .opacity))
                .onChange(of: state.isVisible) { _, newValue in
                    if !newValue {
                        onDismiss()
                    }
                }
            }
            
            // Log details sheet
            if logManager.showLogDetails, let selectedLog = logManager.selectedLog {
                Color.black.opacity(0.3)
                    .edgesIgnoringSafeArea(.all)
                    .onTapGesture {
                        logManager.showLogDetails = false
                    }
                
                ExecutionLogDetailsView(log: selectedLog)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(NSColor.windowBackgroundColor))
                            .shadow(radius: 20)
                    )
            }
        }
        .frame(width: 600, height: 600)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: state.isVisible)
    }
}

// MARK: - Wheel Quick Action Bar (CleanShot X style)
/// What a quick-action button shows: an SF Symbol (built-in capture) or an external
/// provider's app icon with a small kind badge (camera / video) in the corner.
enum QuickActionIcon {
    case symbol(String)
    case app(NSImage, badge: String)

    /// Icon for the wheel's Screenshot / Record button given the capture provider setting.
    static func capture(_ kind: CaptureKind, settings: AppSettings) -> QuickActionIcon {
        let provider = settings.captureProvider
        if provider.isExternal, let image = provider.icon(customAppPath: settings.captureCustomAppPath) {
            return .app(image, badge: kind.symbolName)
        }
        return .symbol(kind.symbolName)
    }

    /// Tooltip / accessibility label: "Screenshot" for built-in, or e.g.
    /// "Screenshot · CleanShot X (⇧⌘4)" for an external provider.
    static func captureLabel(_ kind: CaptureKind, settings: AppSettings) -> String {
        let base = kind == .screenshot ? "Screenshot" : "Record"
        let provider = settings.captureProvider
        guard provider.isExternal else { return base }
        let name = provider.resolvedDisplayName(customAppPath: settings.captureCustomAppPath)
        if provider.supportsURLScheme && settings.captureUsesURLCommands {
            return "\(base) · \(name)"
        }
        if let hotkey = settings.captureHotkey(for: kind), !hotkey.key.isEmpty {
            return "\(base) · \(name) (\(hotkey.displayString))"
        }
        return "\(base) · \(name)"
    }
}

/// A small floating toolbar of icon buttons shown just below the radial wheel:
/// Ask AI + Screenshot + Record. With built-in capture off the capture icons become
/// the external provider's app icon (see `QuickActionIcon.capture`).
struct WheelQuickActionBar: View {
    static let askSymbolName = "sparkles"
    static let askLabel = "Ask AI"

    var showsAsk: Bool = true
    var screenshotIcon: QuickActionIcon = .symbol(CaptureKind.screenshot.symbolName)
    var recordIcon: QuickActionIcon = .symbol(CaptureKind.recording.symbolName)
    var screenshotLabel: String = "Screenshot"
    var recordLabel: String = "Record"
    var onAsk: () -> Void = {}
    var onScreenshot: () -> Void
    var onRecord: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            if showsAsk {
                QuickActionButton(
                    icon: Self.askSymbolName,
                    label: Self.askLabel,
                    action: onAsk
                )
            }
            QuickActionButton(
                icon: screenshotIcon,
                label: screenshotLabel,
                action: onScreenshot
            )
            QuickActionButton(
                icon: recordIcon,
                label: recordLabel,
                action: onRecord
            )
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(red: 0.1, green: 0.1, blue: 0.1).opacity(0.85))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }
}

// MARK: - Quick Action Button
struct QuickActionButton: View {
    let icon: QuickActionIcon
    let label: String
    let action: () -> Void

    @State private var isHovered = false

    init(icon: QuickActionIcon, label: String, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.action = action
    }

    /// Convenience for symbol-only buttons.
    init(icon symbolName: String, label: String, action: @escaping () -> Void) {
        self.init(icon: .symbol(symbolName), label: label, action: action)
    }

    var body: some View {
        Button(action: action) {
            iconView
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(isHovered ? 0.18 : 0.0))
                )
                .scaleEffect(isHovered ? 1.06 : 1.0)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
            if hovering {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(isHovered ? .white : .white.opacity(0.85))
        case .app(let image, let badge):
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: badge)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 15, height: 15)
                        .background(
                            Circle()
                                .fill(Color(red: 0.12, green: 0.12, blue: 0.12))
                                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.5))
                        )
                        .offset(x: 4, y: 4)
                }
                .opacity(isHovered ? 1.0 : 0.92)
        }
    }
}

// MARK: - Execution Overlay Panel
class ExecutionOverlayPanel: NSPanel {
    private var hostingView: NSHostingView<ActiveExecutionOverlay>?
    
    init() {
        // Get the main screen dimensions
        let screenRect = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let overlayWidth: CGFloat = 700
        let overlayHeight: CGFloat = 250
        
        // Position at top-center of screen (60 points from the TOP edge)
        let x = screenRect.midX - overlayWidth / 2
        let y = screenRect.maxY - overlayHeight - 20 // 20 points from top of screen
        let rect = NSRect(x: x, y: y, width: overlayWidth, height: overlayHeight)
        
        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.level = .floating // Higher level to ensure visibility
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true // Enable shadow for visibility
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = false // Allow interaction temporarily for testing
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.alphaValue = 1.0 // Ensure fully opaque
        
        // Important: Make the panel visible
        self.isReleasedWhenClosed = false
        
        // Setup the SwiftUI content
        let contentView = ActiveExecutionOverlay()
        hostingView = NSHostingView(rootView: contentView)
        hostingView?.frame = self.contentRect(forFrameRect: self.frame)
        self.contentView = hostingView
    }
    
    func showPanel() {
        self.orderFront(nil)
    }
    
    func hidePanel() {
        self.orderOut(nil)
    }
    
    func updatePosition(for screen: NSScreen?) {
        guard let screenRect = screen?.frame else { return }
        let overlayWidth: CGFloat = 700
        let overlayHeight: CGFloat = 250
        
        // Position at top-center of the specified screen
        let x = screenRect.midX - overlayWidth / 2
        let y = screenRect.maxY - overlayHeight - 20
        let rect = NSRect(x: x, y: y, width: overlayWidth, height: overlayHeight)
        
        self.setFrame(rect, display: true, animate: false)
    }
}

// MARK: - Input Prompt Panel
class InputPromptPanel: NSPanel {
    private var hostingView: NSHostingView<InputPromptOverlayWrapper>?
    
    init() {
        // Get the main screen dimensions
        let screenRect = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let overlayWidth: CGFloat = 500
        let overlayHeight: CGFloat = 200
        
        // Position at center of screen
        let x = screenRect.midX - overlayWidth / 2
        let y = screenRect.midY - overlayHeight / 2
        let rect = NSRect(x: x, y: y, width: overlayWidth, height: overlayHeight)
        
        super.init(
            contentRect: rect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        
        self.title = ""
        self.titlebarAppearsTransparent = true
        self.level = .modalPanel
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.alphaValue = 1.0
        self.isReleasedWhenClosed = false
        
        // Setup the SwiftUI content
        let contentView = InputPromptOverlayWrapper()
        hostingView = NSHostingView(rootView: contentView)
        hostingView?.frame = self.contentRect(forFrameRect: self.frame)
        self.contentView = hostingView
    }
    
    override var canBecomeKey: Bool {
        return true
    }
    
    override var canBecomeMain: Bool {
        return true
    }
    
    func showPanel() {
        self.orderFront(nil)
        self.makeKey() // Make it key window to accept input
    }
    
    func hidePanel() {
        self.orderOut(nil)
    }
    
    func updatePosition(for screen: NSScreen?) {
        guard let screenRect = screen?.frame else { return }
        let overlayWidth: CGFloat = 500
        let overlayHeight: CGFloat = 200
        
        // Position at center of the specified screen
        let x = screenRect.midX - overlayWidth / 2
        let y = screenRect.midY - overlayHeight / 2
        let rect = NSRect(x: x, y: y, width: overlayWidth, height: overlayHeight)
        
        self.setFrame(rect, display: true, animate: false)
    }
}

// MARK: - Input Prompt Overlay Wrapper
struct InputPromptOverlayWrapper: View {
    @ObservedObject var resolver = VariableResolver.shared
    
    var body: some View {
        VStack {
            if resolver.showInputOverlay {
                InputPromptOverlay()
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: resolver.showInputOverlay)
    }
}
