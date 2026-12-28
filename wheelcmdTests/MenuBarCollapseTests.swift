//
//  MenuBarCollapseTests.swift
//  wheelcmdTests
//
//  Tests for the menu-bar collapse feature: favourites cap + persistence in
//  AppSettings, the window-list parser, and the arrangement planner.
//

import XCTest
@testable import wheelcmd

final class MenuBarCollapseTests: XCTestCase {

    let settings = AppSettings.shared

    override func setUp() {
        super.setUp()
        isTestMode = true
        settings.resetMenuBarSettings()
    }

    override func tearDown() {
        settings.resetMenuBarSettings()
        isTestMode = false
        super.tearDown()
    }

    // MARK: - Favourites (AppSettings)

    func testFavourites_DefaultsEmptyAndFeatureOff() {
        XCTAssertFalse(settings.menuBarCollapseEnabled)
        XCTAssertFalse(settings.menuBarIsCollapsed)
        XCTAssertEqual(settings.menuBarAutoCollapseSeconds, AppSettings.defaultMenuBarAutoCollapseSeconds)
        XCTAssertTrue(settings.menuBarFavouriteBundleIDs.isEmpty)
        XCTAssertTrue(settings.canAddMenuBarFavourite)
        XCTAssertTrue(settings.menuBarChevronShowsList, "List mode is the default chevron behaviour")
    }

    func testFavourites_AddIsCappedAtFive() {
        for i in 1...AppSettings.menuBarFavouritesLimit {
            XCTAssertTrue(settings.addMenuBarFavourite("com.example.app\(i)"))
        }
        XCTAssertEqual(settings.menuBarFavouriteBundleIDs.count, 5)
        XCTAssertFalse(settings.canAddMenuBarFavourite)

        XCTAssertFalse(settings.addMenuBarFavourite("com.example.six"), "Sixth favourite must be refused")
        XCTAssertEqual(settings.menuBarFavouriteBundleIDs.count, 5)
        XCTAssertFalse(settings.isMenuBarFavourite("com.example.six"))
    }

    func testFavourites_AddExistingIsNoOp_AndEmptyIsRefused() {
        XCTAssertTrue(settings.addMenuBarFavourite("com.example.a"))
        XCTAssertTrue(settings.addMenuBarFavourite("com.example.a"))
        XCTAssertEqual(settings.menuBarFavouriteBundleIDs, ["com.example.a"])
        XCTAssertFalse(settings.addMenuBarFavourite("   "))
        XCTAssertEqual(settings.menuBarFavouriteBundleIDs, ["com.example.a"])
    }

    func testFavourites_RemoveAndToggle() {
        settings.addMenuBarFavourite("com.example.a")
        settings.addMenuBarFavourite("com.example.b")
        settings.removeMenuBarFavourite("com.example.a")
        XCTAssertEqual(settings.menuBarFavouriteBundleIDs, ["com.example.b"])

        XCTAssertEqual(settings.toggleMenuBarFavourite("com.example.b"), false)
        XCTAssertTrue(settings.menuBarFavouriteBundleIDs.isEmpty)
        XCTAssertEqual(settings.toggleMenuBarFavourite("com.example.c"), true)
        XCTAssertEqual(settings.menuBarFavouriteBundleIDs, ["com.example.c"])
    }

    func testFavourites_ToggleReturnsNilWhenAtCap() {
        for i in 1...AppSettings.menuBarFavouritesLimit {
            settings.addMenuBarFavourite("com.example.app\(i)")
        }
        XCTAssertNil(settings.toggleMenuBarFavourite("com.example.extra"))
        XCTAssertEqual(settings.menuBarFavouriteBundleIDs.count, 5)
    }

    func testFavourites_PersistToUserDefaults() {
        settings.addMenuBarFavourite("com.example.persist")
        settings.menuBarCollapseEnabled = true
        settings.menuBarIsCollapsed = true
        settings.menuBarAutoCollapseSeconds = 30

        let defaults = UserDefaults.standard
        XCTAssertEqual(defaults.stringArray(forKey: "menuBarFavouriteBundleIDs"), ["com.example.persist"])
        XCTAssertTrue(defaults.bool(forKey: "menuBarCollapseEnabled"))
        XCTAssertTrue(defaults.bool(forKey: "menuBarIsCollapsed"))
        XCTAssertEqual(defaults.integer(forKey: "menuBarAutoCollapseSeconds"), 30)
    }

    func testFavourites_ChangePostsNotification() {
        let expectation = expectation(forNotification: .menuBarFavouritesChanged, object: nil)
        settings.addMenuBarFavourite("com.example.notify")
        wait(for: [expectation], timeout: 1)
    }

    // MARK: - Scanner parser

    private func window(
        layer: Int = MenuBarItemScanner.statusWindowLevel,
        pid: Int,
        number: Int,
        x: CGFloat,
        width: CGFloat = 30,
        height: CGFloat = 24,
        alpha: Double = 1,
        owner: String = "Owner"
    ) -> [String: Any] {
        [
            kCGWindowLayer as String: layer,
            kCGWindowOwnerPID as String: pid,
            kCGWindowNumber as String: number,
            kCGWindowOwnerName as String: owner,
            kCGWindowAlpha as String: alpha,
            kCGWindowBounds as String: CGRect(x: x, y: 0, width: width, height: height).dictionaryRepresentation,
        ]
    }

    private let resolver: MenuBarItemScanner.AppResolver = { pid in
        switch pid {
        case 100: return ("com.example.docker", "Docker")
        case 200: return ("com.example.dropbox", "Dropbox")
        case 300: return ("com.apple.controlcenter", "Control Center")
        case 400: return (nil, "Mystery")
        default: return ("com.example.other\(pid)", "Other \(pid)")
        }
    }

    func testParse_KeepsStatusLevelWindows_SortedLeftToRight() {
        let items = MenuBarItemScanner.parse([
            window(pid: 200, number: 2, x: 500),
            window(pid: 100, number: 1, x: 300),
        ], selfPID: 1, resolver: resolver)

        XCTAssertEqual(items.map(\.bundleID), ["com.example.docker", "com.example.dropbox"])
        XCTAssertEqual(items.first?.appName, "Docker")
        XCTAssertEqual(items.first?.windowID, 1)
        XCTAssertEqual(items.first?.frame, CGRect(x: 300, y: 0, width: 30, height: 24))
    }

    func testParse_DropsSelfSystemOtherLevelsTransparentAndUnresolvable() {
        let items = MenuBarItemScanner.parse([
            window(pid: 100, number: 1, x: 100),                       // keep
            window(pid: 1, number: 2, x: 200),                         // self
            window(pid: 300, number: 3, x: 300),                       // Control Center
            window(layer: 0, pid: 200, number: 4, x: 400),             // normal window
            window(pid: 200, number: 5, x: 500, alpha: 0),             // invisible
            window(pid: 200, number: 6, x: 600, height: 800),          // not a menu-bar strip
            window(pid: 400, number: 7, x: 700),                       // no bundle id
        ], selfPID: 1, resolver: resolver)

        XCTAssertEqual(items.map(\.windowID), [1])
    }

    func testApps_GroupsItemsPerBundleAndCountsThem() {
        let items = MenuBarItemScanner.parse([
            window(pid: 200, number: 1, x: 100),
            window(pid: 100, number: 2, x: 200),
            window(pid: 200, number: 3, x: 300),
        ], selfPID: 1, resolver: resolver)

        let apps = MenuBarItemScanner.apps(from: items)
        XCTAssertEqual(apps.map(\.bundleID), ["com.example.docker", "com.example.dropbox"])
        XCTAssertEqual(apps.map(\.itemCount), [1, 2])
    }

    // MARK: - Arrangement planner

    private func item(_ bundleID: String, id: CGWindowID, midX: CGFloat) -> MenuBarAppItem {
        MenuBarAppItem(windowID: id, pid: pid_t(id), bundleID: bundleID, appName: bundleID,
                       frame: CGRect(x: midX - 15, y: 0, width: 30, height: 24))
    }

    // Separator spans 600–612, toggle 612–634.
    private let layout = MenuBarArrangementPlanner.Layout(separatorMinX: 600, toggleMaxX: 634)

    func testSection_ClassifiesByPosition() {
        XCTAssertEqual(MenuBarArrangementPlanner.section(of: item("a", id: 1, midX: 100), layout: layout), .hidden)
        XCTAssertEqual(MenuBarArrangementPlanner.section(of: item("a", id: 1, midX: 800), layout: layout), .visible)
        XCTAssertNil(MenuBarArrangementPlanner.section(of: item("a", id: 1, midX: 620), layout: layout))
    }

    func testPlan_LeavesCorrectlyPlacedItemsAlone() {
        let moves = MenuBarArrangementPlanner.plan(
            items: [item("hidden.app", id: 1, midX: 100), item("fav.app", id: 2, midX: 800)],
            favourites: ["fav.app"],
            layout: layout
        )
        XCTAssertTrue(moves.isEmpty)
    }

    func testPlan_MovesFavouritesOutFirstThenHidesTheRest() {
        let favA = item("fav.a", id: 1, midX: 50)
        let favB = item("fav.b", id: 2, midX: 150)
        let stray = item("stray.app", id: 3, midX: 900)
        let between = item("between.app", id: 4, midX: 620)

        let moves = MenuBarArrangementPlanner.plan(
            items: [favA, favB, between, stray],
            favourites: ["fav.b", "fav.a"],
            layout: layout
        )

        XCTAssertEqual(moves.map(\.item.windowID), [1, 2, 4, 3])
        XCTAssertEqual(moves.map(\.to), [.visible, .visible, .hidden, .hidden])
    }

    func testHiddenItems_UsesLayoutWhenAvailable() {
        let hidden = item("hidden.app", id: 1, midX: 100)
        let visible = item("visible.app", id: 2, midX: 800)
        let result = MenuBarArrangementPlanner.hiddenItems([hidden, visible], layout: layout, collapsed: true)
        XCTAssertEqual(result.map(\.windowID), [1])
    }

    func testHiddenItems_WhileCollapsed_OffScreenItemsCountAsHidden() {
        let offScreen = item("off.app", id: 1, midX: -300)
        let onScreen = item("on.app", id: 2, midX: 800)
        XCTAssertEqual(MenuBarArrangementPlanner.hiddenItems([offScreen, onScreen], layout: nil, collapsed: true).map(\.windowID), [1])
        XCTAssertTrue(MenuBarArrangementPlanner.hiddenItems([offScreen, onScreen], layout: nil, collapsed: false).isEmpty,
                      "Without a layout and while expanded, nothing can be called hidden")
    }

    /// Real layout captured from a collapsed bar on macOS 26: the separator is
    /// stretched to ~5000pt ending just left of the chevron, so hidden items sit
    /// at x ≈ -4050 and visible ones after the chevron.
    func testHiddenItems_RealMacOS26CollapsedLayout() {
        let layout = MenuBarArrangementPlanner.Layout(separatorMinX: -4014, toggleMaxX: 1026)
        let chrome = item("com.google.Chrome", id: 1, midX: -4052 + 12)
        let drive = item("com.google.drivefs", id: 2, midX: -4092 + 17)
        let telegram = item("ru.keepcoder.Telegram", id: 3, midX: 1032 + 21)
        let claude = item("com.anthropic.claudefordesktop", id: 4, midX: 1106 + 21)

        let hidden = MenuBarArrangementPlanner.hiddenItems([drive, chrome, telegram, claude], layout: layout, collapsed: true)
        XCTAssertEqual(Set(hidden.map(\.bundleID)), ["com.google.Chrome", "com.google.drivefs"])
        XCTAssertEqual(MenuBarArrangementPlanner.section(of: telegram, layout: layout), .visible)
    }

    func testDropX_LandsJustOutsideTheControlItems() {
        XCTAssertEqual(MenuBarArrangementPlanner.dropX(for: .visible, layout: layout),
                       634 + MenuBarArrangementPlanner.dropInset)
        XCTAssertEqual(MenuBarArrangementPlanner.dropX(for: .hidden, layout: layout),
                       600 - MenuBarArrangementPlanner.dropInset)
    }
}
