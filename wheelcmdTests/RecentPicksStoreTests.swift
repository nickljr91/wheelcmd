//
//  RecentPicksStoreTests.swift
//  wheelcmdTests
//
//  Tests for RecentPicksStore's upsert-by-path, frecency scoring, and cap eviction.
//  Uses an isolated store instance (temp file) so tests never touch the real
//  Application Support data the running app persists to.
//

import XCTest
@testable import wheelcmd

@MainActor
final class RecentPicksStoreTests: XCTestCase {

    var store: RecentPicksStore!
    var tempFileURL: URL!

    override func setUp() {
        super.setUp()
        tempFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("RecentPicksStoreTests-\(UUID().uuidString).json")
        store = RecentPicksStore(fileURL: tempFileURL)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempFileURL)
        store = nil
        tempFileURL = nil
        super.tearDown()
    }

    // MARK: - recordPick

    func testRecordPick_NewEntry_HasCountOne() {
        store.recordPick(path: "/tmp/TestApp.app", name: "TestApp", isApp: true)

        let pick = store.picks.first { $0.path == "/tmp/TestApp.app" }
        XCTAssertEqual(pick?.pickCount, 1)
        XCTAssertEqual(pick?.name, "TestApp")
        XCTAssertEqual(pick?.isApp, true)
    }

    func testRecordPick_SamePathTwice_UpsertsInsteadOfDuplicating() {
        store.recordPick(path: "/tmp/TestApp.app", name: "TestApp", isApp: true)
        store.recordPick(path: "/tmp/TestApp.app", name: "TestApp Renamed", isApp: true)

        let matches = store.picks.filter { $0.path == "/tmp/TestApp.app" }
        XCTAssertEqual(matches.count, 1, "same path should upsert, not duplicate")
        XCTAssertEqual(matches.first?.pickCount, 2)
        XCTAssertEqual(matches.first?.name, "TestApp Renamed")
    }

    func testRecordPick_Persists_ReloadableByANewInstance() {
        store.recordPick(path: "/tmp/TestApp.app", name: "TestApp", isApp: true)

        let reloaded = RecentPicksStore(fileURL: tempFileURL)
        XCTAssertEqual(reloaded.picks.first?.path, "/tmp/TestApp.app")
        XCTAssertEqual(reloaded.picks.first?.pickCount, 1)
    }

    // MARK: - frecencyBoost

    func testFrecencyBoost_UnknownPath_IsZero() {
        XCTAssertEqual(store.frecencyBoost(for: "/tmp/never-picked"), 0)
    }

    func testFrecencyBoost_JustPicked_IsPositiveAndCapped() {
        store.recordPick(path: "/tmp/TestApp.app", name: "TestApp", isApp: true)

        let boost = store.frecencyBoost(for: "/tmp/TestApp.app")
        XCTAssertGreaterThan(boost, 0)
        XCTAssertLessThanOrEqual(boost, 300, "boost must stay bounded so it can't override a strong textual match")
    }

    func testFrecencyBoost_MorePicksScoresHigherThanFewer() {
        for _ in 0..<5 {
            store.recordPick(path: "/tmp/Popular.app", name: "Popular", isApp: true)
        }
        store.recordPick(path: "/tmp/Rare.app", name: "Rare", isApp: true)

        XCTAssertGreaterThan(store.frecencyBoost(for: "/tmp/Popular.app"),
                              store.frecencyBoost(for: "/tmp/Rare.app"))
    }

    // MARK: - Cap eviction

    func testRecordPick_OverCap_EvictsLowestFrecencyEntry() {
        // A heavily-picked survivor, then enough single-pick fillers to blow past the
        // 200-entry cap.
        for _ in 0..<10 {
            store.recordPick(path: "/tmp/Survivor.app", name: "Survivor", isApp: true)
        }
        for i in 0..<210 {
            store.recordPick(path: "/tmp/Filler-\(i).app", name: "Filler \(i)", isApp: false)
        }

        XCTAssertLessThanOrEqual(store.picks.count, 200)
        XCTAssertTrue(store.picks.contains { $0.path == "/tmp/Survivor.app" },
                      "a frequently-picked entry should survive cap eviction over single-pick fillers")
    }
}
