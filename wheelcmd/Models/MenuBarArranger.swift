//
//  MenuBarArranger.swift
//  wheelcmd
//
//  Moves other apps' menu-bar items between the visible and hidden sections.
//
//  macOS has no API to reorder status items, but the user can ⌘-drag them. We
//  do exactly that on their behalf: synthesise a ⌘-mouse-down on the item,
//  drag it to the target x, and release. This needs Accessibility (the same
//  grant the global hotkey already uses). `MenuBarArrangementPlanner` is the
//  pure "what needs to move where" part so it can be unit-tested.
//

import AppKit
import Foundation

// MARK: - Planner

/// Decides which items must move to honour the favourites list.
enum MenuBarArrangementPlanner {
    enum Section: Equatable {
        case visible
        case hidden
    }

    struct Move: Equatable {
        let item: MenuBarAppItem
        let to: Section
    }

    /// Layout of our own control items in Quartz coordinates. Items left of the
    /// separator are in the hidden section; items right of the toggle are visible.
    struct Layout: Equatable {
        /// Left edge of the separator item.
        let separatorMinX: CGFloat
        /// Right edge of the chevron toggle item.
        let toggleMaxX: CGFloat
    }

    /// Horizontal gap used when dropping an item next to a control item.
    static let dropInset: CGFloat = 12

    /// Returns the moves needed so every favourite sits in the visible section
    /// and every other item sits in the hidden section. Items already in the
    /// right place are left alone. Favourites are moved first (left → right) so
    /// their relative order is preserved; hidden moves follow.
    static func plan(items: [MenuBarAppItem], favourites: [String], layout: Layout) -> [Move] {
        let favouriteSet = Set(favourites)
        var toVisible: [Move] = []
        var toHidden: [Move] = []

        for item in items {
            let isFavourite = favouriteSet.contains(item.bundleID)
            let section = section(of: item, layout: layout)
            switch (isFavourite, section) {
            case (true, .visible), (false, .hidden):
                continue
            case (true, _):
                toVisible.append(Move(item: item, to: .visible))
            case (false, _):
                toHidden.append(Move(item: item, to: .hidden))
            }
        }
        return toVisible + toHidden
    }

    /// Which section an item is currently in. Anything between the separator and
    /// the toggle (shouldn't happen, but ⌘-drags can put it there) counts as
    /// neither, so it gets moved.
    static func section(of item: MenuBarAppItem, layout: Layout) -> Section? {
        let midX = item.frame.midX
        if midX < layout.separatorMinX { return .hidden }
        if midX > layout.toggleMaxX { return .visible }
        return nil
    }

    /// Items currently in the hidden section. While collapsed, anything pushed
    /// off the left edge of the screen counts as hidden too, since the separator's
    /// own frame is then a stretched placeholder.
    static func hiddenItems(_ items: [MenuBarAppItem], layout: Layout?, collapsed: Bool) -> [MenuBarAppItem] {
        items.filter { item in
            if let layout, section(of: item, layout: layout) == .hidden { return true }
            return collapsed && item.frame.maxX <= 0
        }
    }

    /// The x to drop an item at for the requested section.
    static func dropX(for section: Section, layout: Layout) -> CGFloat {
        switch section {
        case .visible: return layout.toggleMaxX + dropInset
        case .hidden: return layout.separatorMinX - dropInset
        }
    }
}

// MARK: - Mover

/// Performs a synthetic ⌘-drag of a menu-bar item. Must run on the main actor;
/// sleeps between steps so the menu bar registers the drag.
enum MenuBarItemMover {
    /// True when we're allowed to post events (Accessibility granted).
    static var canMoveItems: Bool { AXIsProcessTrusted() }

    /// Drags the item horizontally so its centre lands at `targetX`, keeping ⌘
    /// held for the whole gesture. Restores the real cursor afterwards.
    @MainActor
    static func move(_ item: MenuBarAppItem, toX targetX: CGFloat) async {
        let start = CGPoint(x: item.frame.midX, y: item.frame.midY)
        let end = CGPoint(x: targetX, y: item.frame.midY)
        let originalCursor = currentCursorPosition()

        let source = CGEventSource(stateID: .hidSystemState)

        // Hover first so the menu bar knows which item is under the pointer.
        post(.mouseMoved, at: start, source: source, flags: [])
        try? await Task.sleep(nanoseconds: 60_000_000)

        post(.leftMouseDown, at: start, source: source, flags: .maskCommand)
        try? await Task.sleep(nanoseconds: 120_000_000)

        let steps = 12
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y)
            post(.leftMouseDragged, at: point, source: source, flags: .maskCommand)
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        try? await Task.sleep(nanoseconds: 100_000_000)

        post(.leftMouseUp, at: end, source: source, flags: .maskCommand)
        try? await Task.sleep(nanoseconds: 80_000_000)

        // Put the pointer back where the user left it.
        CGWarpMouseCursorPosition(originalCursor)
        post(.mouseMoved, at: originalCursor, source: source, flags: [])
    }

    /// Plain left click at the centre of an item (fallback when it can't be pressed
    /// via Accessibility). The item must be on-screen.
    @MainActor
    static func click(_ item: MenuBarAppItem) async {
        let point = CGPoint(x: item.frame.midX, y: item.frame.midY)
        let source = CGEventSource(stateID: .hidSystemState)
        post(.mouseMoved, at: point, source: source, flags: [])
        try? await Task.sleep(nanoseconds: 40_000_000)
        post(.leftMouseDown, at: point, source: source, flags: [])
        try? await Task.sleep(nanoseconds: 40_000_000)
        post(.leftMouseUp, at: point, source: source, flags: [])
    }

    private static func post(_ type: CGEventType, at point: CGPoint, source: CGEventSource?, flags: CGEventFlags) {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left) else {
            return
        }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }

    /// The pointer position in Quartz coordinates.
    private static func currentCursorPosition() -> CGPoint {
        if let event = CGEvent(source: nil) {
            return event.location
        }
        // Fallback: convert Cocoa mouse location (bottom-left origin) to Quartz.
        let cocoa = NSEvent.mouseLocation
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: cocoa.x, y: primaryHeight - cocoa.y)
    }
}
