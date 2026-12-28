//
//  AutomationTests.swift
//  wheelcmdTests
//
//  Automations: schedule maths, the `create_automation` tool payload → record, the
//  folder-per-automation store (against a temp root), and the runAutomation wheel action.
//

import XCTest
@testable import wheelcmd

final class AutomationScheduleTests: XCTestCase {

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    func testManual_HasNoNextRun() {
        XCTAssertNil(AutomationSchedule.manual.nextRun(after: Date(), calendar: calendar))
        XCTAssertTrue(AutomationSchedule.manual.isManual)
    }

    func testInterval_AddsSeconds_AndClampsToMinimum() {
        let now = date(2026, 10, 21, 12, 0)
        XCTAssertEqual(AutomationSchedule.interval(seconds: 3600).nextRun(after: now, calendar: calendar),
                       now.addingTimeInterval(3600))
        // 5 seconds would hammer the machine → clamped to the 60s floor.
        XCTAssertEqual(AutomationSchedule.interval(seconds: 5).nextRun(after: now, calendar: calendar),
                       now.addingTimeInterval(60))
    }

    func testDaily_LaterToday_IsToday() {
        let now = date(2026, 10, 21, 8, 30)
        let next = AutomationSchedule.daily(hour: 9, minute: 0).nextRun(after: now, calendar: calendar)
        XCTAssertEqual(next, date(2026, 10, 21, 9, 0))
    }

    func testDaily_AlreadyPassedToday_IsTomorrow() {
        let now = date(2026, 10, 21, 9, 0)   // exactly on the mark → strictly after
        let next = AutomationSchedule.daily(hour: 9, minute: 0).nextRun(after: now, calendar: calendar)
        XCTAssertEqual(next, date(2026, 10, 22, 9, 0))
    }

    func testWeekly_PicksSoonestOfTheGivenWeekdays() {
        // 2026-10-21 is a Wednesday (weekday 4). Mon(2) + Fri(6) at 18:00 → Friday 23rd.
        let now = date(2026, 10, 21, 12, 0)
        let next = AutomationSchedule.weekly(weekdays: [2, 6], hour: 18, minute: 0)
            .nextRun(after: now, calendar: calendar)
        XCTAssertEqual(next, date(2026, 10, 23, 18, 0))
        XCTAssertEqual(calendar.component(.weekday, from: next!), 6)
    }

    func testWeekly_NoValidWeekdays_IsNil() {
        XCTAssertNil(AutomationSchedule.weekly(weekdays: [0, 9], hour: 9, minute: 0)
            .nextRun(after: Date(), calendar: calendar))
    }

    func testSummary_ReadsNaturally() {
        XCTAssertEqual(AutomationSchedule.manual.summary, "Runs manually")
        XCTAssertEqual(AutomationSchedule.interval(seconds: 7200).summary, "Every 2 hours")
        XCTAssertEqual(AutomationSchedule.interval(seconds: 86_400).summary, "Every day")
        XCTAssertTrue(AutomationSchedule.daily(hour: 9, minute: 0).summary.hasPrefix("Every day at "))
        XCTAssertTrue(AutomationSchedule.weekly(weekdays: [2, 3, 4, 5, 6], hour: 9, minute: 0).summary
            .hasPrefix("Every weekdays at "))
        XCTAssertTrue(AutomationSchedule.weekly(weekdays: [1, 7], hour: 9, minute: 0).summary
            .hasPrefix("Every weekends at "))
    }

    func testAutomation_Reschedule_OnlyWhenEnabled() {
        var automation = Automation(name: "x", schedule: .interval(seconds: 600), isEnabled: false)
        automation.reschedule()
        XCTAssertNil(automation.nextRunAt, "disabled → no fire time")
        automation.isEnabled = true
        automation.reschedule(from: date(2026, 1, 1), calendar: calendar)
        XCTAssertEqual(automation.nextRunAt, date(2026, 1, 1, 0, 10))
        XCTAssertTrue(automation.isDue(at: date(2026, 1, 1, 0, 10)))
        XCTAssertFalse(automation.isDue(at: date(2026, 1, 1, 0, 9)))
    }
}

final class AutomationDraftTests: XCTestCase {

    private let sampleJSON = """
    {
      "name": "  Clean Downloads nightly ",
      "description": "Moves files older than 7 days in ~/Downloads to the Trash.",
      "language": "shell",
      "script": "#!/bin/zsh\\nfind ~/Downloads -mtime +7 -print",
      "schedule": {"kind": "daily", "hour": 21, "minute": 30},
      "needs_permissions": "Files and Folders → Downloads",
      "supports_dry_run": true
    }
    """

    func testDecode_FromToolJSON() {
        let draft = AutomationDraft.decode(fromToolJSON: sampleJSON)
        XCTAssertNotNil(draft)
        XCTAssertEqual(draft?.name, "Clean Downloads nightly", "name is trimmed")
        XCTAssertEqual(draft?.resolvedLanguage, .shell)
        XCTAssertEqual(draft?.schedule.resolved, .daily(hour: 21, minute: 30))
        XCTAssertEqual(draft?.needsPermissions, "Files and Folders → Downloads")
        XCTAssertEqual(draft?.supportsDryRun, true)
        XCTAssertTrue(draft!.script.hasSuffix("\n"), "script gets a trailing newline")
    }

    func testDecode_RejectsEmptyNameOrScript() {
        XCTAssertNil(AutomationDraft.decode(fromToolJSON: #"{"name":"","description":"","script":"echo","schedule":{"kind":"manual"}}"#))
        XCTAssertNil(AutomationDraft.decode(fromToolJSON: #"{"name":"x","description":"","script":"   ","schedule":{"kind":"manual"}}"#))
        XCTAssertNil(AutomationDraft.decode(fromToolJSON: "not json"))
    }

    func testScheduleResolution_ClampsAndDefaults() {
        typealias S = AutomationDraft.Schedule
        XCTAssertEqual(S(kind: "manual").resolved, .manual)
        XCTAssertEqual(S(kind: "nonsense").resolved, .manual)
        XCTAssertEqual(S(kind: "interval", intervalSeconds: 10).resolved, .interval(seconds: 60))
        XCTAssertEqual(S(kind: "interval").resolved, .interval(seconds: 3600), "default hourly")
        XCTAssertEqual(S(kind: "daily", hour: 30, minute: -5).resolved, .daily(hour: 23, minute: 0))
        XCTAssertEqual(S(kind: "weekly", hour: 8, minute: 0, weekdays: [6, 2, 2, 9]).resolved,
                       .weekly(weekdays: [2, 6], hour: 8, minute: 0), "deduped, sorted, out-of-range dropped")
        XCTAssertEqual(S(kind: "weekly", hour: 8, minute: 0, weekdays: []).resolved,
                       .daily(hour: 8, minute: 0), "weekly with no days degrades to daily")
    }

    func testScheduleSeed_RoundTripsStoredSchedules() {
        // Used when "Edit in Ask AI" seeds the thread with the stored automation.
        let cases: [AutomationSchedule] = [
            .manual, .interval(seconds: 900), .daily(hour: 21, minute: 30),
            .weekly(weekdays: [2, 6], hour: 8, minute: 0)
        ]
        for schedule in cases {
            XCTAssertEqual(AutomationDraft.Schedule(from: schedule).resolved, schedule, "\(schedule)")
        }
    }

    func testToAutomation_IsDisabledByDefault() {
        let draft = AutomationDraft.decode(fromToolJSON: sampleJSON)!
        let session = UUID()
        let automation = draft.toAutomation(sourceSessionID: session)
        XCTAssertFalse(automation.isEnabled, "the user must enable it after review")
        XCTAssertEqual(automation.sourceSessionID, session)
        XCTAssertEqual(automation.scriptFileName, "script.sh")
        XCTAssertTrue(automation.supportsDryRun)
    }

    func testLanguage_Mapping() {
        XCTAssertEqual(AutomationLanguage.from("bash"), .shell)
        XCTAssertEqual(AutomationLanguage.from("zsh"), .shell)
        XCTAssertEqual(AutomationLanguage.from(nil), .shell)
        XCTAssertEqual(AutomationLanguage.from("AppleScript"), .applescript)
        XCTAssertEqual(AutomationLanguage.from("python3"), .python)
        XCTAssertEqual(AutomationLanguage.from("node"), .javascript)
    }

    func testLanguage_ShellLaunchPassesDryRunFlag() {
        let launch = AutomationLanguage.shell.launch(scriptPath: "/tmp/s.sh", extraArguments: ["--dry-run"])
        XCTAssertEqual(launch.command, "/bin/zsh")
        XCTAssertEqual(launch.arguments.first, "-l")
        XCTAssertTrue(launch.arguments.last!.contains("\"/tmp/s.sh\" \"--dry-run\""))
    }

    func testToolSpec_SchemaMatchesDraftKeys() {
        let schema = LLMToolSpec.createAutomation.inputSchema
        let properties = schema["properties"] as? [String: Any]
        for key in ["name", "description", "language", "script", "schedule", "needs_permissions", "supports_dry_run"] {
            XCTAssertNotNil(properties?[key], "schema is missing \(key)")
        }
        XCTAssertEqual(schema["required"] as? [String], ["name", "description", "script", "schedule"])
        // Both provider encodings must be JSON-serialisable.
        XCTAssertTrue(JSONSerialization.isValidJSONObject(LLMToolSpec.createAutomation.anthropicDefinition))
        XCTAssertTrue(JSONSerialization.isValidJSONObject(LLMToolSpec.createAutomation.openAIDefinition))
    }
}

@MainActor
final class AutomationStoreTests: XCTestCase {

    private var root: URL!
    private var store: AutomationStore!

    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("wheelcmd-automation-tests-\(UUID().uuidString)", isDirectory: true)
        store = AutomationStore(root: root)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    func testAdd_WritesScriptAndIndex_AndReloads() throws {
        let saved = try store.add(Automation(name: "Hello", schedule: .daily(hour: 9, minute: 0)),
                                  script: "#!/bin/zsh\necho hi\n")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.scriptURL(for: saved).path))
        XCTAssertEqual(store.script(for: saved), "#!/bin/zsh\necho hi\n")
        XCTAssertNil(saved.nextRunAt, "saved disabled → not scheduled")

        let perms = try FileManager.default.attributesOfItem(atPath: store.scriptURL(for: saved).path)[.posixPermissions] as? Int
        XCTAssertEqual(perms! & 0o100, 0o100, "shell scripts are made executable")

        let reloaded = AutomationStore(root: root)
        XCTAssertEqual(reloaded.automations.count, 1)
        XCTAssertEqual(reloaded.automations.first?.name, "Hello")
        XCTAssertEqual(reloaded.automations.first?.schedule, .daily(hour: 9, minute: 0))
    }

    func testSetEnabled_SchedulesAndUnschedules() throws {
        let saved = try store.add(Automation(name: "Tick", schedule: .interval(seconds: 600)), script: "echo\n")
        store.setEnabled(true, id: saved.id)
        XCTAssertNotNil(store.automation(id: saved.id)?.nextRunAt)
        XCTAssertEqual(store.nextFireDate, store.automation(id: saved.id)?.nextRunAt)
        store.setEnabled(false, id: saved.id)
        XCTAssertNil(store.automation(id: saved.id)?.nextRunAt)
        XCTAssertNil(store.nextFireDate)
    }

    func testRecordRun_AppendsLog_AndReschedules() throws {
        let saved = try store.add(Automation(name: "Log", schedule: .interval(seconds: 600)), script: "echo\n")
        store.setEnabled(true, id: saved.id)
        let before = store.automation(id: saved.id)!.nextRunAt!

        let finished = before.addingTimeInterval(5)
        let run = AutomationRunRecord(startedAt: before, finishedAt: finished, exitCode: 0,
                                      wasDryRun: false, outputTail: "ok")
        store.recordRun(run, output: "ok\n", id: saved.id)

        let after = store.automation(id: saved.id)!
        XCTAssertEqual(after.lastRun, run)
        XCTAssertEqual(after.nextRunAt, finished.addingTimeInterval(600), "next run counts from the finish")
        let log = store.log(for: after)
        XCTAssertNotNil(log)
        XCTAssertTrue(log!.contains("→ exit 0"))
        XCTAssertTrue(log!.contains("ok"))

        // A dry run records but doesn't move the schedule.
        let dry = AutomationRunRecord(startedAt: finished, finishedAt: finished, exitCode: 0,
                                      wasDryRun: true, outputTail: "")
        store.recordRun(dry, output: "", id: saved.id)
        XCTAssertEqual(store.automation(id: saved.id)!.nextRunAt, finished.addingTimeInterval(600))
        XCTAssertTrue(store.log(for: after)!.contains("(dry run)"))
    }

    func testDue_ListsOnlyEnabledPastFireTimes() throws {
        let a = try store.add(Automation(name: "A", schedule: .interval(seconds: 60)), script: "echo\n")
        let b = try store.add(Automation(name: "B", schedule: .interval(seconds: 60)), script: "echo\n")
        store.setEnabled(true, id: a.id)
        store.setEnabled(true, id: b.id)
        store.setNextRun(Date().addingTimeInterval(-10), id: a.id)   // overdue
        let due = store.due()
        XCTAssertEqual(due.map(\.id), [a.id])
    }

    func testUpdate_WithLanguageChange_ReplacesScriptFile() throws {
        var saved = try store.add(Automation(name: "Lang", language: .shell), script: "echo\n")
        let oldURL = store.scriptURL(for: saved)
        saved.language = .python
        try store.update(saved, script: "print('hi')\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldURL.path))
        XCTAssertEqual(store.automation(id: saved.id)?.scriptFileName, "script.py")
        XCTAssertEqual(store.script(for: store.automation(id: saved.id)!), "print('hi')\n")
    }

    func testDelete_RemovesFolder() throws {
        let saved = try store.add(Automation(name: "Gone"), script: "echo\n")
        let folder = store.folderURL(for: saved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
        store.delete(saved.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertTrue(store.automations.isEmpty)
    }
}

final class RunAutomationActionTypeTests: XCTestCase {

    func testIdentifier_RoundTrips() {
        XCTAssertEqual(ActionTypeIdentifier.runAutomation.rawValue, "run_automation")
        XCTAssertEqual(MenuActionType.defaultAction(for: .runAutomation), .runAutomation(AutomationActionConfig()))
        XCTAssertEqual(MenuActionType.runAutomation(AutomationActionConfig(automationID: UUID())).typeIdentifier, .runAutomation)
        XCTAssertFalse(ActionTypeIdentifier.runAutomation.canHaveSubItems)
        XCTAssertFalse(MenuActionType.runAutomation(AutomationActionConfig()).canHaveSubItems)
    }

    func testCodable_RoundTrip() throws {
        let id = UUID()
        let original = MenuActionType.runAutomation(AutomationActionConfig(automationID: id))
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MenuActionType.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testFactory_CreatesExecutor_ThatRefusesWithoutSelection() {
        let executor = ActionExecutorFactory.createExecutor(for: .runAutomation(AutomationActionConfig()))
        XCTAssertNotNil(executor)
        XCTAssertFalse(executor!.canExecute(), "no automation picked yet")
    }
}
