//
//  AutomationStore.swift
//  wheelcmd
//
//  Persists automations: one folder per automation under
//    ~/Library/Application Support/SmartWheel/Automations/<id>/
//      script.<ext>   the script the AI wrote (what actually runs)
//      run.log        appended on every run (stdout + stderr + exit code)
//  plus a sibling `automations.json` index with the records. Scripts are always run
//  from here, never from wherever the user may have saved a copy.
//

import Foundation
import Combine

@MainActor
final class AutomationStore: ObservableObject {
    static let shared = AutomationStore()

    @Published private(set) var automations: [Automation] = []

    let rootURL: URL
    private let indexURL: URL
    private let fm = FileManager.default

    /// `root` is injectable for tests; the app uses the SmartWheel support folder.
    init(root: URL? = nil) {
        if let root {
            rootURL = root
        } else {
            let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            rootURL = base
                .appendingPathComponent("SmartWheel", isDirectory: true)
                .appendingPathComponent("Automations", isDirectory: true)
        }
        try? fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        indexURL = rootURL.appendingPathComponent("automations.json")
        load()
    }

    // MARK: Paths

    func folderURL(for automation: Automation) -> URL {
        rootURL.appendingPathComponent(automation.id.uuidString, isDirectory: true)
    }

    func scriptURL(for automation: Automation) -> URL {
        folderURL(for: automation).appendingPathComponent(automation.scriptFileName)
    }

    func logURL(for automation: Automation) -> URL {
        folderURL(for: automation).appendingPathComponent("run.log")
    }

    func automation(id: UUID) -> Automation? {
        automations.first { $0.id == id }
    }

    /// The saved script text (nil if the file is missing).
    func script(for automation: Automation) -> String? {
        try? String(contentsOf: scriptURL(for: automation), encoding: .utf8)
    }

    /// The run log, or nil if it has never run.
    func log(for automation: Automation) -> String? {
        try? String(contentsOf: logURL(for: automation), encoding: .utf8)
    }

    // MARK: Mutations

    /// Saves a new automation + its script. Returns the stored record (with
    /// `nextRunAt` computed, which is nil while it's disabled).
    @discardableResult
    func add(_ automation: Automation, script: String) throws -> Automation {
        var record = automation
        record.updatedAt = Date()
        record.reschedule()
        try writeScript(script, for: record)
        automations.removeAll { $0.id == record.id }
        automations.insert(record, at: 0)
        persist()
        return record
    }

    /// Replaces the record (and the script, when given).
    func update(_ automation: Automation, script: String? = nil) throws {
        guard let index = automations.firstIndex(where: { $0.id == automation.id }) else { return }
        var record = automation
        record.updatedAt = Date()
        if let script {
            // Language may have changed → file name may change; drop the old file.
            let old = automations[index]
            if old.scriptFileName != record.scriptFileName {
                try? fm.removeItem(at: scriptURL(for: old))
            }
            try writeScript(script, for: record)
        }
        automations[index] = record
        persist()
    }

    func setEnabled(_ enabled: Bool, id: UUID) {
        guard let index = automations.firstIndex(where: { $0.id == id }) else { return }
        automations[index].isEnabled = enabled
        automations[index].updatedAt = Date()
        automations[index].reschedule()
        persist()
    }

    /// Records the outcome of a run and schedules the next one.
    func recordRun(_ run: AutomationRunRecord, output: String, id: UUID) {
        guard let index = automations.firstIndex(where: { $0.id == id }) else { return }
        automations[index].lastRun = run
        if !run.wasDryRun {
            automations[index].reschedule(from: run.finishedAt)
        }
        appendLog(output, run: run, to: automations[index])
        persist()
    }

    /// Lets the scheduler advance a record whose fire time was missed (e.g. asleep)
    /// without running it twice.
    func setNextRun(_ date: Date?, id: UUID) {
        guard let index = automations.firstIndex(where: { $0.id == id }) else { return }
        automations[index].nextRunAt = date
        persist()
    }

    func delete(_ id: UUID) {
        guard let record = automation(id: id) else { return }
        try? fm.removeItem(at: folderURL(for: record))
        automations.removeAll { $0.id == id }
        persist()
    }

    /// Automations whose fire time has passed.
    func due(at date: Date = Date()) -> [Automation] {
        automations.filter { $0.isDue(at: date) }
    }

    /// The soonest upcoming fire time among enabled automations.
    var nextFireDate: Date? {
        automations.compactMap { $0.isEnabled ? $0.nextRunAt : nil }.min()
    }

    // MARK: Files

    private func writeScript(_ script: String, for automation: Automation) throws {
        let folder = folderURL(for: automation)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = scriptURL(for: automation)
        try script.write(to: url, atomically: true, encoding: .utf8)
        if automation.language == .shell {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
    }

    private func appendLog(_ output: String, run: AutomationRunRecord, to automation: Automation) {
        let url = logURL(for: automation)
        let stamp = run.startedAt.formatted(date: .numeric, time: .standard)
        let header = "==== \(stamp)\(run.wasDryRun ? " (dry run)" : "") → exit \(run.exitCode) ====\n"
        let chunk = header + output + (output.hasSuffix("\n") ? "" : "\n") + "\n"
        guard let data = chunk.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
        trimLogIfNeeded(url)
    }

    /// Keeps run.log from growing without bound (~256 KB cap, oldest runs dropped).
    private func trimLogIfNeeded(_ url: URL, cap: Int = 256 * 1024) {
        guard let attrs = try? fm.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int, size > cap,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let keep = String(text.suffix(cap * 3 / 4))
        // Start at a run boundary so the file still reads cleanly.
        let trimmed = keep.range(of: "==== ").map { String(keep[$0.lowerBound...]) } ?? keep
        try? trimmed.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { automations = []; return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        automations = ((try? decoder.decode([Automation].self, from: data)) ?? [])
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(automations) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}
