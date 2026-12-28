//
//  ChangelogTests.swift
//  wheelcmdTests
//
//  Tests for the bundled changelog parser and the "What's New" after-update logic.
//

import XCTest
@testable import wheelcmd

final class ChangelogTests: XCTestCase {

    private let sample = """
    # What's new in wheelcmd

    Some preamble that must be ignored.
    - and a stray bullet in the preamble

    ## Unreleased

    - Something coming soon.

    ## 2.18 — 2026-10-21

    ### Ask AI
    - Close the bar from anywhere: press Esc, click the ✕, or
      click outside of it.
    - Edit automations in place.

    ### Automations
    - Dry run before saving.

    ## [2.17] - 2026-10-21

    - A bullet before any section.

    ### Capture
    * Star bullets work too.

    ## 2.16

    A paragraph with no bullet.
    """

    // MARK: - Parsing

    func testParse_SplitsReleasesAndSkipsPreamble() {
        let releases = Changelog.parse(sample)
        XCTAssertEqual(releases.map(\.id), ["unreleased", "2.18", "2.17", "2.16"])
        XCTAssertTrue(releases[0].isUnreleased)
        XCTAssertEqual(releases[0].allItems, ["Something coming soon."])
    }

    func testParse_VersionDateAndSections() {
        let releases = Changelog.parse(sample)
        let r218 = releases[1]
        XCTAssertEqual(r218.version, "2.18")
        XCTAssertEqual(r218.date, "2026-10-21")
        XCTAssertEqual(r218.sections.map(\.title), ["Ask AI", "Automations"])
        XCTAssertEqual(r218.sections[0].items, [
            "Close the bar from anywhere: press Esc, click the ✕, or click outside of it.",
            "Edit automations in place.",
        ])
        XCTAssertEqual(r218.sections[1].items, ["Dry run before saving."])
    }

    func testParse_BracketedHeadingAndUntitledSection() {
        let r217 = Changelog.parse(sample)[2]
        XCTAssertEqual(r217.version, "2.17")
        XCTAssertEqual(r217.date, "2026-10-21")
        XCTAssertEqual(r217.sections.count, 2)
        XCTAssertNil(r217.sections[0].title)
        XCTAssertEqual(r217.sections[0].items, ["A bullet before any section."])
        XCTAssertEqual(r217.sections[1].title, "Capture")
        XCTAssertEqual(r217.sections[1].items, ["Star bullets work too."])
    }

    func testParse_HeadingWithoutDateAndBareParagraph() {
        let r216 = Changelog.parse(sample)[3]
        XCTAssertEqual(r216.version, "2.16")
        XCTAssertNil(r216.date)
        XCTAssertEqual(r216.allItems, ["A paragraph with no bullet."])
    }

    func testParse_EmptyInput() {
        XCTAssertTrue(Changelog.parse("").isEmpty)
        XCTAssertTrue(Changelog.parse("# Title only\n\nno releases").isEmpty)
    }

    // MARK: - Version comparison

    func testCompare_Numeric() {
        XCTAssertEqual(Changelog.compare("2.10", "2.9"), .orderedDescending)
        XCTAssertEqual(Changelog.compare("2.9", "2.10"), .orderedAscending)
        XCTAssertEqual(Changelog.compare("2.1", "2.1.0"), .orderedSame)
        XCTAssertEqual(Changelog.compare("1.0", "2.0"), .orderedAscending)
        XCTAssertEqual(Changelog.compare("2.18", "2.18"), .orderedSame)
    }

    // MARK: - What to show after an update

    private var history: [ChangelogRelease] {
        ["2.19", "2.18", "2.17", "2.16"].map {
            ChangelogRelease(version: $0, date: nil, sections: [ChangelogSection(title: nil, items: ["x"])])
        }
    }

    func testReleasesToPresent_FirstLaunchShowsNothing() {
        XCTAssertTrue(WhatsNewController.releasesToPresent(all: history, lastSeen: nil, current: "2.18").isEmpty)
    }

    func testReleasesToPresent_FirstLaunchAfterAnUpdateShowsTheRunningVersion() {
        let shown = WhatsNewController.releasesToPresent(all: history, lastSeen: nil, current: "2.18", updateJustInstalled: true)
        XCTAssertEqual(shown.map(\.version), ["2.18"])
        // No notes for the running version → nothing to show.
        XCTAssertTrue(WhatsNewController.releasesToPresent(all: history, lastSeen: nil, current: "3.0", updateJustInstalled: true).isEmpty)
    }

    func testReleasesToPresent_RecordedVersionWinsOverUpdateFlag() {
        let shown = WhatsNewController.releasesToPresent(all: history, lastSeen: "2.16", current: "2.18", updateJustInstalled: true)
        XCTAssertEqual(shown.map(\.version), ["2.18", "2.17"])
    }

    func testReleasesToPresent_SameVersionShowsNothing() {
        XCTAssertTrue(WhatsNewController.releasesToPresent(all: history, lastSeen: "2.18", current: "2.18").isEmpty)
    }

    func testReleasesToPresent_DowngradeShowsNothing() {
        XCTAssertTrue(WhatsNewController.releasesToPresent(all: history, lastSeen: "2.19", current: "2.18").isEmpty)
    }

    func testReleasesToPresent_SkippedVersionsAreIncludedNewestFirst() {
        let shown = WhatsNewController.releasesToPresent(all: history, lastSeen: "2.16", current: "2.18")
        XCTAssertEqual(shown.map(\.version), ["2.18", "2.17"])
    }

    func testReleasesToPresent_IgnoresUnreleasedAndFutureEntries() {
        let withUnreleased = [ChangelogRelease(version: nil, date: nil, sections: [])] + history
        let shown = WhatsNewController.releasesToPresent(all: withUnreleased, lastSeen: "2.17", current: "2.18")
        XCTAssertEqual(shown.map(\.version), ["2.18"])
    }

    // MARK: - Launch bookkeeping

    @MainActor
    func testCheckOnLaunch_IsANoOpInTestMode() {
        isTestMode = true
        defer { isTestMode = false }
        let suite = "ChangelogTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = WhatsNewController(defaults: defaults, bundle: Bundle(for: AppDelegate.self))
        XCTAssertNil(controller.lastSeenVersion)
        controller.markUpdateInstalling()
        controller.checkOnLaunch()
        // Test mode bails before recording anything — never touch the real launch state from tests.
        XCTAssertNil(controller.lastSeenVersion)
        XCTAssertTrue(defaults.bool(forKey: WhatsNewController.updateInstalledKey), "flag is left for a real launch to consume")

        controller.lastSeenVersion = "1.0"
        XCTAssertEqual(controller.lastSeenVersion, "1.0")
    }

    // MARK: - Bundled resource

    @MainActor
    func testBundledChangelog_HasAnEntryForTheRunningVersion() {
        let bundle = Bundle(for: AppDelegate.self)
        let releases = Changelog.bundled(in: bundle)
        XCTAssertFalse(releases.isEmpty, "Changelog.md must be bundled with the app")

        let current = WhatsNewController(bundle: bundle).currentVersion
        XCTAssertTrue(
            releases.contains { $0.version == current },
            "Changelog.md has no '## \(current)' section — write the release notes for this version before shipping it"
        )
        // Every released entry must say something.
        for release in releases where !release.isUnreleased {
            XCTAssertFalse(release.allItems.isEmpty, "Version \(release.version ?? "?") has no notes")
        }
    }
}
