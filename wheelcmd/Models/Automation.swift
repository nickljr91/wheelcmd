//
//  Automation.swift
//  wheelcmd
//
//  An Automation is a script the AI wrote for the user (via the `create_automation`
//  tool in the Ask AI bar) that wheelcmd keeps and runs on a schedule — or on demand
//  from the wheel. This file is the pure model: the record, its schedule maths, and
//  the draft shape the LLM tool returns. Storage lives in AutomationStore, running in
//  AutomationScheduler.
//

import Foundation

// MARK: - Language

/// What interpreter a script needs. Mirrors the fence languages the palette already
/// understands in `CommandPaletteViewModel.saveScript`.
enum AutomationLanguage: String, Codable, CaseIterable, Identifiable {
    case shell        // zsh / bash
    case applescript
    case python
    case javascript   // node / osascript -l JavaScript
    case swift

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .shell: return "Shell"
        case .applescript: return "AppleScript"
        case .python: return "Python"
        case .javascript: return "JavaScript"
        case .swift: return "Swift"
        }
    }

    var fileExtension: String {
        switch self {
        case .shell: return "sh"
        case .applescript: return "applescript"
        case .python: return "py"
        case .javascript: return "js"
        case .swift: return "swift"
        }
    }

    /// The command + leading arguments used to run a script file of this language.
    /// Shell scripts run through a login zsh (same as `ExecuteScriptAction`) so the
    /// user's PATH / Homebrew tools resolve.
    func launch(scriptPath: String, extraArguments: [String]) -> (command: String, arguments: [String]) {
        switch self {
        case .shell:
            let quoted = ([scriptPath] + extraArguments).map { "\"\($0)\"" }.joined(separator: " ")
            return ("/bin/zsh", ["-l", "-c", quoted])
        case .applescript:
            return ("/usr/bin/osascript", [scriptPath] + extraArguments)
        case .python:
            return ("/usr/bin/env", ["python3", scriptPath] + extraArguments)
        case .javascript:
            return ("/usr/bin/env", ["node", scriptPath] + extraArguments)
        case .swift:
            return ("/usr/bin/env", ["swift", scriptPath] + extraArguments)
        }
    }

    /// Maps a Markdown fence language / tool-reported language to a case.
    static func from(_ raw: String?) -> AutomationLanguage {
        switch (raw ?? "").lowercased().trimmingCharacters(in: .whitespaces) {
        case "applescript", "osascript", "scpt": return .applescript
        case "python", "python3", "py": return .python
        case "javascript", "js", "node", "jxa": return .javascript
        case "swift": return .swift
        default: return .shell
        }
    }
}

// MARK: - Schedule

/// When an automation runs. `manual` = only from the wheel / "Run now".
enum AutomationSchedule: Codable, Equatable {
    case manual
    /// Every `seconds` (≥ 60).
    case interval(seconds: Int)
    /// Every day at hour:minute (local time).
    case daily(hour: Int, minute: Int)
    /// On the given weekdays (1 = Sunday … 7 = Saturday, Foundation convention) at hour:minute.
    case weekly(weekdays: [Int], hour: Int, minute: Int)

    /// Shortest interval we accept, so a bad tool call can't hammer the machine.
    static let minimumIntervalSeconds = 60

    /// Human sentence for lists and the review card.
    var summary: String {
        switch self {
        case .manual:
            return "Runs manually"
        case .interval(let seconds):
            return "Every \(Self.describe(seconds: seconds))"
        case .daily(let hour, let minute):
            return "Every day at \(Self.clock(hour, minute))"
        case .weekly(let weekdays, let hour, let minute):
            let sorted = Array(Set(weekdays)).sorted()
            let names: String
            if sorted == [2, 3, 4, 5, 6] {
                names = "weekdays"
            } else if sorted == [1, 7] {
                names = "weekends"
            } else if sorted.count == 7 {
                return "Every day at \(Self.clock(hour, minute))"
            } else {
                names = sorted.compactMap { Self.weekdayName($0) }.joined(separator: ", ")
            }
            return "Every \(names.isEmpty ? "week" : names) at \(Self.clock(hour, minute))"
        }
    }

    /// The next fire time strictly after `date`, or nil for manual automations.
    func nextRun(after date: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .manual:
            return nil

        case .interval(let seconds):
            return date.addingTimeInterval(TimeInterval(max(seconds, Self.minimumIntervalSeconds)))

        case .daily(let hour, let minute):
            var components = DateComponents()
            components.hour = hour
            components.minute = minute
            components.second = 0
            return calendar.nextDate(after: date, matching: components, matchingPolicy: .nextTime)

        case .weekly(let weekdays, let hour, let minute):
            let valid = Set(weekdays.filter { (1...7).contains($0) })
            guard !valid.isEmpty else { return nil }
            var best: Date?
            for weekday in valid {
                var components = DateComponents()
                components.weekday = weekday
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.nextDate(after: date, matching: components, matchingPolicy: .nextTime) {
                    if best == nil || candidate < best! { best = candidate }
                }
            }
            return best
        }
    }

    var isManual: Bool {
        if case .manual = self { return true }
        return false
    }

    // MARK: Formatting helpers

    static func describe(seconds: Int) -> String {
        if seconds % 86_400 == 0 { let d = seconds / 86_400; return d == 1 ? "day" : "\(d) days" }
        if seconds % 3_600 == 0 { let h = seconds / 3_600; return h == 1 ? "hour" : "\(h) hours" }
        if seconds % 60 == 0 { let m = seconds / 60; return m == 1 ? "minute" : "\(m) minutes" }
        return "\(seconds) seconds"
    }

    static func clock(_ hour: Int, _ minute: Int) -> String {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let date = Calendar.current.date(from: components) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func weekdayName(_ weekday: Int) -> String? {
        guard (1...7).contains(weekday) else { return nil }
        return Calendar.current.shortWeekdaySymbols[weekday - 1]
    }
}

// MARK: - Run record

/// Outcome of the most recent run, shown in Settings.
struct AutomationRunRecord: Codable, Equatable {
    var startedAt: Date
    var finishedAt: Date
    var exitCode: Int32
    var wasDryRun: Bool
    /// Last ~2 KB of combined output, for the list's quick look; the full log is on disk.
    var outputTail: String

    var succeeded: Bool { exitCode == 0 }
}

// MARK: - Automation

struct Automation: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var description: String
    var language: AutomationLanguage
    var schedule: AutomationSchedule
    /// Saved **disabled**; the user turns it on after reviewing.
    var isEnabled: Bool
    /// The model said the script needs e.g. Full Disk Access or Automation permission.
    var needsPermissions: String?
    /// The script understands a `--dry-run` flag (prints what it would do).
    var supportsDryRun: Bool
    var createdAt: Date
    var updatedAt: Date
    var nextRunAt: Date?
    var lastRun: AutomationRunRecord?
    /// The Ask AI chat session that produced it (for "Edit in chat").
    var sourceSessionID: UUID?

    init(id: UUID = UUID(),
         name: String,
         description: String = "",
         language: AutomationLanguage = .shell,
         schedule: AutomationSchedule = .manual,
         isEnabled: Bool = false,
         needsPermissions: String? = nil,
         supportsDryRun: Bool = false,
         createdAt: Date = Date(),
         updatedAt: Date = Date(),
         nextRunAt: Date? = nil,
         lastRun: AutomationRunRecord? = nil,
         sourceSessionID: UUID? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.language = language
        self.schedule = schedule
        self.isEnabled = isEnabled
        self.needsPermissions = needsPermissions
        self.supportsDryRun = supportsDryRun
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.nextRunAt = nextRunAt
        self.lastRun = lastRun
        self.sourceSessionID = sourceSessionID
    }

    var scriptFileName: String { "script.\(language.fileExtension)" }

    /// Recomputes `nextRunAt` from the schedule and enabled state.
    mutating func reschedule(from date: Date = Date(), calendar: Calendar = .current) {
        nextRunAt = isEnabled ? schedule.nextRun(after: date, calendar: calendar) : nil
    }

    /// True when an enabled, scheduled automation's fire time has passed.
    func isDue(at date: Date = Date()) -> Bool {
        guard isEnabled, let next = nextRunAt else { return false }
        return next <= date
    }
}

// MARK: - Draft (the `create_automation` tool payload)

/// What the model hands back through the `create_automation` tool. Decoded from the
/// tool's JSON input; `toAutomation()` turns it into a saved record.
struct AutomationDraft: Codable, Equatable {
    var name: String
    var description: String
    var language: String?
    var script: String
    var schedule: Schedule
    var needsPermissions: String?
    var supportsDryRun: Bool?

    struct Schedule: Codable, Equatable {
        /// "manual" | "interval" | "daily" | "weekly"
        var kind: String
        var intervalSeconds: Int?
        var hour: Int?
        var minute: Int?
        /// 1 = Sunday … 7 = Saturday
        var weekdays: [Int]?

        enum CodingKeys: String, CodingKey {
            case kind, hour, minute, weekdays
            case intervalSeconds = "interval_seconds"
        }

        init(kind: String, intervalSeconds: Int? = nil, hour: Int? = nil, minute: Int? = nil, weekdays: [Int]? = nil) {
            self.kind = kind
            self.intervalSeconds = intervalSeconds
            self.hour = hour
            self.minute = minute
            self.weekdays = weekdays
        }

        /// The tool-shaped form of a stored schedule (for seeding an edit session).
        init(from schedule: AutomationSchedule) {
            switch schedule {
            case .manual:
                self.init(kind: "manual")
            case .interval(let seconds):
                self.init(kind: "interval", intervalSeconds: seconds)
            case .daily(let hour, let minute):
                self.init(kind: "daily", hour: hour, minute: minute)
            case .weekly(let weekdays, let hour, let minute):
                self.init(kind: "weekly", hour: hour, minute: minute, weekdays: weekdays)
            }
        }

        var resolved: AutomationSchedule {
            switch kind.lowercased() {
            case "interval":
                let seconds = max(intervalSeconds ?? 3600, AutomationSchedule.minimumIntervalSeconds)
                return .interval(seconds: seconds)
            case "daily":
                return .daily(hour: Self.clamp(hour ?? 9, 0, 23), minute: Self.clamp(minute ?? 0, 0, 59))
            case "weekly":
                let days = (weekdays ?? []).filter { (1...7).contains($0) }
                guard !days.isEmpty else {
                    return .daily(hour: Self.clamp(hour ?? 9, 0, 23), minute: Self.clamp(minute ?? 0, 0, 59))
                }
                return .weekly(weekdays: Array(Set(days)).sorted(),
                               hour: Self.clamp(hour ?? 9, 0, 23),
                               minute: Self.clamp(minute ?? 0, 0, 59))
            default:
                return .manual
            }
        }

        private static func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), hi) }
    }

    enum CodingKeys: String, CodingKey {
        case name, description, language, script, schedule
        case needsPermissions = "needs_permissions"
        case supportsDryRun = "supports_dry_run"
    }

    /// Decodes the tool's JSON. Keys are snake_case exactly as the tool schema declares
    /// them (explicit CodingKeys — don't add `.convertFromSnakeCase`, it would rewrite
    /// the keys before they're matched and break them).
    static func decode(fromToolJSON json: String) -> AutomationDraft? {
        guard let data = json.data(using: .utf8) else { return nil }
        guard var draft = try? JSONDecoder().decode(AutomationDraft.self, from: data) else { return nil }
        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.script = draft.script.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        guard !draft.name.isEmpty, draft.script.count > 1 else { return nil }
        return draft
    }

    var resolvedLanguage: AutomationLanguage { AutomationLanguage.from(language) }

    func toAutomation(sourceSessionID: UUID?) -> Automation {
        Automation(
            name: name,
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            language: resolvedLanguage,
            schedule: schedule.resolved,
            isEnabled: false,
            needsPermissions: needsPermissions?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            supportsDryRun: supportsDryRun ?? false,
            sourceSessionID: sourceSessionID
        )
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
