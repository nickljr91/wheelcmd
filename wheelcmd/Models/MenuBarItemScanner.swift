//
//  MenuBarItemScanner.swift
//  wheelcmd
//
//  Discovers the menu-bar (status) items other apps are showing. Two sources:
//
//  • Accessibility — every app exposes its status items as the children of its
//    `AXExtrasMenuBar` element, with on-screen positions. Needs the Accessibility
//    grant (which the global hotkey already requires) and works on macOS 26,
//    where status items are hosted out-of-process and no longer appear in the
//    window list from other apps.
//  • Window list — on macOS 14/15 status items are ordinary windows at the
//    status-bar level owned by their app, visible without any permission.
//
//  Feeds the "favourites" picker and the arranger.
//

import AppKit
import ApplicationServices
import Foundation

/// One menu-bar item belonging to another app.
struct MenuBarAppItem: Identifiable, Hashable {
    /// The `CGWindowID` of the status item's window.
    let windowID: CGWindowID
    let pid: pid_t
    let bundleID: String
    let appName: String
    /// Window bounds in Quartz (top-left origin, global) coordinates — the same
    /// coordinate space `CGEvent` mouse events use.
    let frame: CGRect
    /// Index of this item among the app's `AXExtrasMenuBar` children when it was
    /// found via Accessibility (lets us press it later); nil for window-list items.
    var axIndex: Int? = nil

    var id: CGWindowID { windowID }
}

/// A menu-bar app as shown in the favourites picker — one row per app even when
/// the app has several status items.
struct MenuBarApp: Identifiable, Hashable {
    let bundleID: String
    let appName: String
    let pid: pid_t
    let itemCount: Int

    var id: String { bundleID }

    /// The app's icon (resolved lazily; not part of equality/hashing).
    var icon: NSImage? {
        NSRunningApplication(processIdentifier: pid)?.icon
    }
}

enum MenuBarItemScanner {
    /// Window level of menu-bar status items (`NSStatusWindowLevel`).
    nonisolated static let statusWindowLevel = 25

    /// Apps whose status items we never list or move: the system's own
    /// (Control Center owns Wi-Fi/battery/clock and pins them to the right).
    nonisolated static let excludedBundleIDs: Set<String> = [
        "com.apple.controlcenter",
        "com.apple.systemuiserver",
        "com.apple.Spotlight",
        "com.apple.TextInputMenuAgent",
        "com.apple.Siri",
    ]

    /// Resolves a pid to the owning app's bundle id + name. Injected so the parser
    /// can be unit-tested without live processes.
    typealias AppResolver = (pid_t) -> (bundleID: String?, name: String?)

    nonisolated static let liveResolver: AppResolver = { pid in
        let app = NSRunningApplication(processIdentifier: pid)
        return (app?.bundleIdentifier, app?.localizedName)
    }

    /// Enumerates the status items currently in the menu bar (excluding our own
    /// and the system's), sorted left → right. Uses Accessibility when granted
    /// (the only source that works on macOS 26) and falls back to the window list.
    /// Runs off the main thread: Accessibility calls into unresponsive apps can
    /// block for the messaging timeout.
    nonisolated static func scan() async -> [MenuBarAppItem] {
        await Task.detached(priority: .userInitiated) { () -> [MenuBarAppItem] in
            if AXIsProcessTrusted() {
                let viaAX = scanViaAccessibility()
                if !viaAX.isEmpty { return viaAX }
            }
            return scanViaWindowList()
        }.value
    }

    /// Window-list scan (synchronous, permission-free; empty on macOS 26).
    nonisolated static func scanViaWindowList() -> [MenuBarAppItem] {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return parse(raw, selfPID: ProcessInfo.processInfo.processIdentifier, resolver: liveResolver)
    }

    /// Per-app timeout for Accessibility queries so a hung app can't stall the scan.
    nonisolated private static let accessibilityTimeout: Float = 0.3

    /// Accessibility scan: walks every app that could own a status item and reads
    /// the children of its `AXExtrasMenuBar`. Positions come back in screen
    /// (top-left origin) coordinates, the same space `CGEvent` uses.
    nonisolated static func scanViaAccessibility() -> [MenuBarAppItem] {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        var items: [MenuBarAppItem] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier != selfPID,
                  app.activationPolicy != .prohibited,
                  let bundleID = app.bundleIdentifier, !bundleID.isEmpty,
                  !excludedBundleIDs.contains(bundleID) else { continue }

            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, accessibilityTimeout)

            var extrasRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElement, kAXExtrasMenuBarAttribute as CFString, &extrasRef) == .success,
                  let extras = extrasRef, CFGetTypeID(extras) == AXUIElementGetTypeID() else { continue }
            let extrasElement = extras as! AXUIElement

            var childrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(extrasElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
                  let children = childrenRef as? [AXUIElement] else { continue }

            let name = app.localizedName ?? bundleID
            for (index, child) in children.enumerated() {
                guard let origin = axPoint(child, kAXPositionAttribute),
                      let size = axSize(child, kAXSizeAttribute),
                      size.width > 0, size.height > 0 else { continue }
                // No window id is available here; synthesise a stable one per
                // (pid, index) so the arranger can tell items apart.
                let syntheticID = CGWindowID(UInt32(truncatingIfNeeded: Int(app.processIdentifier) &* 1_000 &+ index))
                items.append(MenuBarAppItem(
                    windowID: syntheticID,
                    pid: app.processIdentifier,
                    bundleID: bundleID,
                    appName: name,
                    frame: CGRect(origin: origin, size: size),
                    axIndex: index
                ))
            }
        }

        return items.sorted { $0.frame.minX < $1.frame.minX }
    }

    /// Opens an item's menu the way VoiceOver does: performs the Accessibility
    /// `press` action on the status item. Works even when the item is off-screen
    /// or tucked behind the camera housing — AppKit places the resulting menu or
    /// popover on-screen. Returns false when the item can't be pressed this way
    /// (not found via Accessibility, or no permission).
    nonisolated static func press(_ item: MenuBarAppItem) async -> Bool {
        guard let axIndex = item.axIndex, AXIsProcessTrusted() else { return false }
        return await Task.detached(priority: .userInitiated) { () -> Bool in
            let appElement = AXUIElementCreateApplication(item.pid)
            // The press blocks in the target while its menu is open, so keep the
            // timeout short and treat a timeout as "it fired".
            AXUIElementSetMessagingTimeout(appElement, 1.0)
            var extrasRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElement, kAXExtrasMenuBarAttribute as CFString, &extrasRef) == .success,
                  let extras = extrasRef, CFGetTypeID(extras) == AXUIElementGetTypeID() else { return false }
            var childrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(extras as! AXUIElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
                  let children = childrenRef as? [AXUIElement], axIndex < children.count else { return false }
            let result = AXUIElementPerformAction(children[axIndex], kAXPressAction as CFString)
            return result == .success || result == .cannotComplete
        }.value
    }

    /// Screen frames of *our own* status items, keyed by the accessibility label
    /// we gave each button. Same source (and coordinate space) as
    /// `scanViaAccessibility`, so the arranger can compare positions safely.
    nonisolated static func ownItemFrames() async -> [String: CGRect] {
        await Task.detached(priority: .userInitiated) { () -> [String: CGRect] in
            guard AXIsProcessTrusted() else { return [:] }
            let appElement = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, accessibilityTimeout)

            var extrasRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElement, kAXExtrasMenuBarAttribute as CFString, &extrasRef) == .success,
                  let extras = extrasRef, CFGetTypeID(extras) == AXUIElementGetTypeID() else { return [:] }
            var childrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(extras as! AXUIElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
                  let children = childrenRef as? [AXUIElement] else { return [:] }

            var frames: [String: CGRect] = [:]
            for child in children {
                var descRef: CFTypeRef?
                AXUIElementCopyAttributeValue(child, kAXDescriptionAttribute as CFString, &descRef)
                guard let label = descRef as? String,
                      let origin = axPoint(child, kAXPositionAttribute),
                      let size = axSize(child, kAXSizeAttribute) else { continue }
                frames[label] = CGRect(origin: origin, size: size)
            }
            return frames
        }.value
    }

    nonisolated fileprivate static func axPoint(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success,
              let value = ref, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
    }

    nonisolated fileprivate static func axSize(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success,
              let value = ref, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
    }

    /// Groups scanned items into one `MenuBarApp` per bundle id, ordered by name.
    nonisolated static func apps(from items: [MenuBarAppItem]) -> [MenuBarApp] {
        var byBundle: [String: MenuBarApp] = [:]
        for item in items {
            if let existing = byBundle[item.bundleID] {
                byBundle[item.bundleID] = MenuBarApp(
                    bundleID: existing.bundleID,
                    appName: existing.appName,
                    pid: existing.pid,
                    itemCount: existing.itemCount + 1
                )
            } else {
                byBundle[item.bundleID] = MenuBarApp(
                    bundleID: item.bundleID,
                    appName: item.appName,
                    pid: item.pid,
                    itemCount: 1
                )
            }
        }
        return byBundle.values.sorted {
            $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending
        }
    }

    /// Pure parser over `CGWindowListCopyWindowInfo` dictionaries.
    ///
    /// Keeps windows at the status-bar level with a menu-bar-sized height, drops
    /// our own process, the system's menu extras, and fully transparent windows,
    /// and resolves each owner to a bundle id (windows whose owner has none are
    /// skipped — we can't persist a favourite for them).
    nonisolated static func parse(_ windows: [[String: Any]], selfPID: pid_t, resolver: AppResolver) -> [MenuBarAppItem] {
        var items: [MenuBarAppItem] = []
        var cache: [pid_t: (bundleID: String?, name: String?)] = [:]

        for info in windows {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == statusWindowLevel,
                  let pidNumber = info[kCGWindowOwnerPID as String] as? Int,
                  let windowNumber = info[kCGWindowNumber as String] as? Int,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict)
            else { continue }

            let pid = pid_t(pidNumber)
            if pid == selfPID { continue }

            // Status items are short strips at the top of a display; skip anything
            // else living at this level (some apps park helper windows there).
            guard bounds.height > 0, bounds.height <= 40, bounds.width > 0, bounds.width <= 600 else { continue }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0 { continue }

            let resolved: (bundleID: String?, name: String?)
            if let cached = cache[pid] {
                resolved = cached
            } else {
                resolved = resolver(pid)
                cache[pid] = resolved
            }
            guard let bundleID = resolved.bundleID, !bundleID.isEmpty else { continue }
            if excludedBundleIDs.contains(bundleID) { continue }

            let ownerName = (info[kCGWindowOwnerName as String] as? String) ?? ""
            let name = resolved.name ?? (ownerName.isEmpty ? bundleID : ownerName)

            items.append(MenuBarAppItem(
                windowID: CGWindowID(windowNumber),
                pid: pid,
                bundleID: bundleID,
                appName: name,
                frame: bounds
            ))
        }

        return items.sorted { $0.frame.minX < $1.frame.minX }
    }
}
