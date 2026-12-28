//
//  MenuBarCollapseManager.swift
//  wheelcmd
//
//  Collapses the crowd of third-party menu-bar items into a hidden section.
//
//  How it works (the same trick Hidden Bar / Ice use): we add two status items
//  of our own — a thin *separator* and a chevron *toggle*. Everything the user
//  (or our arranger) places to the LEFT of the separator is the hidden section.
//  Collapsing simply stretches the separator to a huge length, which shoves the
//  items left of it off the edge of the screen; expanding shrinks it back.
//
//      [hidden items…] | ‹  [favourites…] [wheelcmd] [system items]
//                      ^separator ^toggle
//
//  Favourites (up to 5 apps) are kept in the visible section by
//  `MenuBarArranger`, which ⌘-drags items across the separator for the user.
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarCollapseManager: ObservableObject {
    static let shared = MenuBarCollapseManager()

    /// Length the separator stretches to when collapsed. Wide enough to push any
    /// realistic number of items off-screen.
    static let collapsedSeparatorLength: CGFloat = 10_000
    static let expandedSeparatorLength: CGFloat = 12

    enum ArrangeResult: Equatable {
        case notEnabled
        case needsAccessibility
        /// Our divider/chevron couldn't be located on screen, so nothing was dragged.
        case layoutUnavailable
        case done(moved: Int)
        case stalled(moved: Int)
    }

    /// Mirrors `AppSettings.menuBarIsCollapsed` for views that only need the state.
    @Published private(set) var isCollapsed: Bool
    /// True while the arranger is dragging items around.
    @Published private(set) var isArranging = false
    /// Result of the last arrangement, for the settings UI.
    @Published private(set) var lastArrangeResult: ArrangeResult?

    private let settings: AppSettings
    private var toggleItem: NSStatusItem?
    private var separatorItem: NSStatusItem?
    private var autoCollapseTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []
    private var pendingArrange: Task<Void, Never>?
    private var started = false

    private init() {
        self.settings = AppSettings.shared
        self.isCollapsed = settings.menuBarIsCollapsed
    }

    /// Install the status items if the feature is on, and keep following the
    /// settings from then on. Safe to call once at launch.
    func start() {
        guard !started else { return }
        started = true

        settings.$menuBarCollapseEnabled
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                enabled ? self?.install() : self?.uninstall()
            }
            .store(in: &cancellables)

        settings.$menuBarAutoCollapseSeconds
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, !self.isCollapsed else { return }
                self.scheduleAutoCollapse()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .menuBarFavouritesChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.scheduleArrange() }
            .store(in: &cancellables)
    }

    var isEnabled: Bool { settings.menuBarCollapseEnabled && separatorItem != nil }

    // MARK: - Collapse / expand

    func toggle() {
        setCollapsed(!isCollapsed)
    }

    func collapse() { setCollapsed(true) }
    func expand() { setCollapsed(false) }

    /// Applies the collapsed state to the separator. `persist` is false while the
    /// arranger temporarily expands the bar.
    private func setCollapsed(_ collapsed: Bool, persist: Bool = true) {
        isCollapsed = collapsed
        if persist { settings.menuBarIsCollapsed = collapsed }
        applySeparatorLength()
        updateToggleImage()
        if collapsed {
            cancelAutoCollapse()
        } else {
            scheduleAutoCollapse()
        }
    }

    private func applySeparatorLength() {
        guard let separatorItem else { return }
        separatorItem.length = isCollapsed ? Self.collapsedSeparatorLength : Self.expandedSeparatorLength
    }

    private func updateToggleImage() {
        guard let button = toggleItem?.button else { return }
        let symbol = isCollapsed ? "chevron.right" : "chevron.left"
        let description = isCollapsed ? "Show hidden menu bar items" : "Hide menu bar items"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        button.image?.isTemplate = true
        button.toolTip = isCollapsed
            ? (settings.menuBarChevronShowsList
                ? "Hidden menu bar items (wheelcmd) — click for the list, right-click for options"
                : "Show hidden menu bar items (wheelcmd)")
            : "Hide menu bar items (wheelcmd) — right-click for options"
    }

    // MARK: - Auto-collapse

    private func scheduleAutoCollapse() {
        cancelAutoCollapse()
        let seconds = settings.menuBarAutoCollapseSeconds
        guard isEnabled, !isCollapsed, seconds > 0 else { return }
        autoCollapseTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.autoCollapseFired() }
        }
    }

    private func autoCollapseFired() {
        guard isEnabled, !isCollapsed else { return }
        // Don't yank items away while the user is up in the menu bar or while the
        // arranger is dragging — check again shortly.
        if isArranging || Self.isMouseInMenuBar() {
            autoCollapseTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in self.autoCollapseFired() }
            }
            return
        }
        collapse()
    }

    private func cancelAutoCollapse() {
        autoCollapseTimer?.invalidate()
        autoCollapseTimer = nil
    }

    private static func isMouseInMenuBar() -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else {
            return false
        }
        let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        return mouse.y >= screen.frame.maxY - max(menuBarHeight, 24)
    }

    // MARK: - Status items

    private func install() {
        guard separatorItem == nil else { return }
        let bar = NSStatusBar.system

        // Creation order matters: a new status item is inserted to the LEFT of the
        // ones that already exist, so create the toggle first, then the separator.
        let toggle = bar.statusItem(withLength: NSStatusItem.squareLength)
        toggle.autosaveName = "wheelcmd.menubar.toggle"
        toggle.behavior = []
        if let button = toggle.button {
            button.target = self
            button.action = #selector(toggleClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel(Self.toggleAccessibilityLabel)
        }
        toggleItem = toggle

        let separator = bar.statusItem(withLength: Self.expandedSeparatorLength)
        separator.autosaveName = "wheelcmd.menubar.separator"
        separator.behavior = []
        if let button = separator.button {
            button.image = Self.makeSeparatorImage()
            button.image?.isTemplate = true
            button.toolTip = "Items left of this line hide when collapsed (⌘-drag to rearrange)"
            button.setAccessibilityLabel(Self.separatorAccessibilityLabel)
        }
        separatorItem = separator

        // Restore the persisted state without touching the setting.
        isCollapsed = settings.menuBarIsCollapsed
        applySeparatorLength()
        updateToggleImage()
        if !isCollapsed { scheduleAutoCollapse() }
    }

    private func uninstall() {
        cancelAutoCollapse()
        pendingArrange?.cancel()
        let bar = NSStatusBar.system
        if let separatorItem { bar.removeStatusItem(separatorItem) }
        if let toggleItem { bar.removeStatusItem(toggleItem) }
        separatorItem = nil
        toggleItem = nil
    }

    @objc private func toggleClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showToggleMenu()
        } else if isCollapsed && settings.menuBarChevronShowsList {
            Task { await showHiddenItemsList() }
        } else {
            toggle()
        }
    }

    /// Right-click options menu.
    private func showToggleMenu() {
        let menu = NSMenu()
        let stateItem = NSMenuItem(
            title: isCollapsed ? "Expand Hidden Items" : "Collapse Items",
            action: #selector(menuToggle(_:)),
            keyEquivalent: ""
        )
        stateItem.target = self
        menu.addItem(stateItem)

        if isCollapsed {
            let listItem = NSMenuItem(title: "List Hidden Items…", action: #selector(menuShowList(_:)), keyEquivalent: "")
            listItem.target = self
            menu.addItem(listItem)
        }

        let arrange = NSMenuItem(title: "Arrange Favourites Now", action: #selector(menuArrange(_:)), keyEquivalent: "")
        arrange.target = self
        arrange.isEnabled = !isArranging
        menu.addItem(arrange)

        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Menu Bar Settings…", action: #selector(menuOpenSettings(_:)), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        popMenu(menu)
    }

    /// Attaches a menu to the chevron just long enough to pop it; a permanently
    /// attached menu would replace the click action.
    private func popMenu(_ menu: NSMenu) {
        guard let toggleItem else { return }
        toggleItem.menu = menu
        toggleItem.button?.performClick(nil)
        toggleItem.menu = nil
    }

    // MARK: - List mode

    /// Drops down a list of the hidden items (icon + app name). Picking one opens
    /// that item's own menu without un-hiding the whole section, so nothing gets
    /// pushed under the camera housing on notched MacBooks.
    func showHiddenItemsList() async {
        let menu = NSMenu()
        let items = await hiddenItemsSnapshot()

        if items.isEmpty {
            let title = MenuBarItemMover.canMoveItems
                ? "No hidden items"
                : "Enable Accessibility to list hidden items"
            let info = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            info.isEnabled = false
            menu.addItem(info)
        } else {
            var seenPerApp: [String: Int] = [:]
            for item in items {
                let count = (seenPerApp[item.bundleID] ?? 0) + 1
                seenPerApp[item.bundleID] = count
                let title = count == 1 ? item.appName : "\(item.appName) (\(count))"
                let menuItem = NSMenuItem(title: title, action: #selector(menuPickHiddenItem(_:)), keyEquivalent: "")
                menuItem.target = self
                menuItem.representedObject = HiddenItemBox(item: item)
                if let icon = NSRunningApplication(processIdentifier: item.pid)?.icon {
                    icon.size = NSSize(width: 16, height: 16)
                    menuItem.image = icon
                }
                menu.addItem(menuItem)
            }
        }

        menu.addItem(.separator())
        let showAll = NSMenuItem(title: "Expand All", action: #selector(menuToggle(_:)), keyEquivalent: "")
        showAll.target = self
        menu.addItem(showAll)
        let settingsItem = NSMenuItem(title: "Menu Bar Settings…", action: #selector(menuOpenSettings(_:)), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        popMenu(menu)
    }

    /// Wrapper so a value-type item can ride along as `representedObject`.
    private final class HiddenItemBox: NSObject {
        let item: MenuBarAppItem
        init(item: MenuBarAppItem) { self.item = item }
    }

    /// The items currently in the hidden section, left → right.
    private func hiddenItemsSnapshot() async -> [MenuBarAppItem] {
        let controls = await controlFrames()
        let items: [MenuBarAppItem]
        if let controls {
            items = await scanItemsOnOurMenuBar(controls: controls)
        } else {
            items = await MenuBarItemScanner.scan()
        }
        return MenuBarArrangementPlanner.hiddenItems(items, layout: controls?.layout, collapsed: isCollapsed)
    }

    @objc private func menuPickHiddenItem(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? HiddenItemBox else { return }
        Task { await open(hiddenItem: box.item) }
    }

    @objc private func menuShowList(_ sender: Any?) { Task { await showHiddenItemsList() } }

    /// Opens a hidden item's menu. Preferred path: the Accessibility press action
    /// (works while the item stays hidden). Fallback: briefly expand the section
    /// and click the item where it lands, then collapse again after a moment.
    func open(hiddenItem item: MenuBarAppItem) async {
        // Give the dropdown a beat to close before another menu opens.
        try? await Task.sleep(nanoseconds: 120_000_000)

        if await MenuBarItemScanner.press(item) { return }

        // Fallback: peek. Expand, re-locate the item, click it, tidy up later.
        let wasCollapsed = isCollapsed
        if wasCollapsed {
            setCollapsed(false, persist: false)
            try? await Task.sleep(nanoseconds: 450_000_000)
        }
        let fresh = await MenuBarItemScanner.scan().first {
            $0.pid == item.pid && ($0.windowID == item.windowID || $0.axIndex == item.axIndex)
        }
        if let fresh, Self.isOnSomeScreen(fresh.frame), MenuBarItemMover.canMoveItems {
            await MenuBarItemMover.click(fresh)
        }
        if wasCollapsed {
            // Re-collapse once the user is done: reuse auto-collapse, but never
            // leave the bar expanded forever just because auto-collapse is off.
            schedulePeekCollapse()
        }
    }

    private func schedulePeekCollapse() {
        cancelAutoCollapse()
        let seconds = max(settings.menuBarAutoCollapseSeconds, 8)
        autoCollapseTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.autoCollapseFired() }
        }
    }

    @objc private func menuToggle(_ sender: Any?) { toggle() }
    @objc private func menuArrange(_ sender: Any?) { Task { await arrangeFavourites() } }
    @objc private func menuOpenSettings(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        // The tab switch needs the Settings view to exist; give a fresh window a beat.
        NotificationCenter.default.post(name: .openMenuBarSettings, object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NotificationCenter.default.post(name: .openMenuBarSettings, object: nil)
        }
    }

    private static func makeSeparatorImage() -> NSImage {
        let size = NSSize(width: 2, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0.5, y: 0, width: 1, height: rect.height), xRadius: 0.5, yRadius: 0.5).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - Geometry

    static let toggleAccessibilityLabel = "wheelcmd menu bar collapse"
    static let separatorAccessibilityLabel = "wheelcmd menu bar separator"

    /// On-screen frames of our two control items (Quartz coordinates).
    struct ControlFrames {
        let separator: CGRect
        let toggle: CGRect

        var layout: MenuBarArrangementPlanner.Layout {
            MenuBarArrangementPlanner.Layout(separatorMinX: separator.minX, toggleMaxX: toggle.maxX)
        }
    }

    /// Frame of one of our status items in Quartz (top-left origin) coordinates,
    /// derived from its window. On macOS 26 status items are hosted out-of-process
    /// and this frame can be a placeholder — `controlFrames()` prefers Accessibility.
    private func windowQuartzFrame(of item: NSStatusItem?) -> CGRect? {
        guard let window = item?.button?.window else { return nil }
        let frame = window.frame
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    /// Where our separator and toggle currently are. Uses the same Accessibility
    /// source as the item scanner so both sides share a coordinate space, and
    /// falls back to the window frames. Returns nil when the frames don't land on
    /// any screen (the arranger must not drag towards a made-up position).
    func controlFrames() async -> ControlFrames? {
        var separator: CGRect?
        var toggle: CGRect?

        if MenuBarItemMover.canMoveItems {
            let frames = await MenuBarItemScanner.ownItemFrames()
            separator = frames[Self.separatorAccessibilityLabel]
            toggle = frames[Self.toggleAccessibilityLabel]
        }
        if separator == nil { separator = windowQuartzFrame(of: separatorItem) }
        if toggle == nil { toggle = windowQuartzFrame(of: toggleItem) }

        guard let separator, let toggle,
              Self.isOnSomeScreen(separator), Self.isOnSomeScreen(toggle) else { return nil }
        return ControlFrames(separator: separator, toggle: toggle)
    }

    /// True when a Quartz-coordinate frame overlaps a real display.
    static func isOnSomeScreen(_ frame: CGRect) -> Bool {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return NSScreen.screens.contains { screen in
            let f = screen.frame
            let quartz = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
            return quartz.intersects(frame)
        }
    }

    /// Other apps' items on the same menu bar row as our separator.
    ///
    /// Only items that clearly belong to a *different* display are dropped. Items
    /// pushed off the left edge of the screen (negative x) are kept — while
    /// collapsed that's exactly where the hidden section lives.
    func scanItemsOnOurMenuBar(controls: ControlFrames) async -> [MenuBarAppItem] {
        let items = await MenuBarItemScanner.scan()
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let quartzScreens: [CGRect] = NSScreen.screens.map { screen in
            let f = screen.frame
            return CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
        }
        let ourScreen = quartzScreens.first { $0.intersects(controls.separator) || $0.intersects(controls.toggle) }
        return items.filter { item in
            guard abs(item.frame.midY - controls.separator.midY) <= 12 else { return false }
            let mid = CGPoint(x: item.frame.midX, y: item.frame.midY)
            if let other = quartzScreens.first(where: { $0.contains(mid) }), let ourScreen, other != ourScreen {
                return false
            }
            return true
        }
    }

    // MARK: - Favourites arrangement

    /// Debounced arrange after the favourites list changes (a batch of checkbox
    /// ticks in Settings should produce one pass, not five).
    private func scheduleArrange() {
        guard isEnabled else { return }
        pendingArrange?.cancel()
        pendingArrange = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            await self?.arrangeFavourites()
        }
    }

    /// Moves favourites into the visible section and everything else into the
    /// hidden section. Temporarily expands the bar so hidden items are on-screen
    /// and draggable, then restores the previous state.
    @discardableResult
    func arrangeFavourites() async -> ArrangeResult {
        guard isEnabled else {
            lastArrangeResult = .notEnabled
            return .notEnabled
        }
        guard MenuBarItemMover.canMoveItems else {
            lastArrangeResult = .needsAccessibility
            return .needsAccessibility
        }
        guard !isArranging else { return lastArrangeResult ?? .done(moved: 0) }

        isArranging = true
        defer { isArranging = false }

        let wasCollapsed = isCollapsed
        if wasCollapsed {
            setCollapsed(false, persist: false)
            try? await Task.sleep(nanoseconds: 450_000_000)
        }

        var moved = 0
        var attempted: Set<CGWindowID> = []
        var result: ArrangeResult = .done(moved: 0)
        let favourites = settings.menuBarFavouriteBundleIDs

        // Re-plan after every drag: each move shifts the neighbours' frames.
        while true {
            guard let controls = await controlFrames() else {
                result = moved == 0 ? .layoutUnavailable : .stalled(moved: moved)
                break
            }
            let layout = controls.layout
            let items = await scanItemsOnOurMenuBar(controls: controls)
            let moves = MenuBarArrangementPlanner.plan(items: items, favourites: favourites, layout: layout)
            guard let next = moves.first else {
                result = .done(moved: moved)
                break
            }
            // An item we've already dragged still being out of place means the
            // drag isn't taking effect — bail rather than loop forever.
            if attempted.contains(next.item.windowID) {
                result = .stalled(moved: moved)
                break
            }
            attempted.insert(next.item.windowID)
            let targetX = MenuBarArrangementPlanner.dropX(for: next.to, layout: layout)
            await MenuBarItemMover.move(next.item, toX: targetX)
            moved += 1
            try? await Task.sleep(nanoseconds: 300_000_000)
        }

        if wasCollapsed {
            setCollapsed(true)
        } else {
            scheduleAutoCollapse()
        }
        lastArrangeResult = result
        return result
    }
}

extension Notification.Name {
    /// Asks the Settings window to switch to the Menu Bar tab.
    static let openMenuBarSettings = Notification.Name("openMenuBarSettings")
}
