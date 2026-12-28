//
//  AutomationScheduler.swift
//  wheelcmd
//
//  Runs automations. In-app on purpose: wheelcmd is a login-item menu-bar app that is
//  practically always alive, and running scripts as *our* child process means TCC
//  prompts (Downloads/Desktop/Automation…) attribute to wheelcmd — which the user has
//  already granted — instead of to a bare `zsh` spawned by launchd.
//
//  Scheduling = one timer armed for the soonest `nextRunAt`, re-armed after every
//  store change, plus a catch-up pass on launch and on wake (timers don't fire while
//  the Mac sleeps). A missed slot runs once, then reschedules from "now".
//

import AppKit
import Combine
import Foundation

@MainActor
final class AutomationScheduler: ObservableObject {
    static let shared = AutomationScheduler(store: .shared)

    let store: AutomationStore

    /// IDs currently executing (prevents overlapping runs of the same automation).
    @Published private(set) var runningIDs: Set<UUID> = []

    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var wakeObserver: NSObjectProtocol?
    private var started = false

    init(store: AutomationStore) {
        self.store = store
    }

    deinit {
        timer?.invalidate()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    // MARK: Lifecycle

    /// Call once at launch. Catches up anything that was due while we weren't running.
    func start() {
        guard !started else { return }
        started = true

        store.$automations
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.arm() }
            .store(in: &cancellables)

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.catchUp()
                self?.arm()
            }
        }

        Task { @MainActor in
            await catchUp()
            arm()
        }
    }

    /// Runs every enabled automation whose fire time has passed (once each).
    func catchUp(now: Date = Date()) async {
        for automation in store.due(at: now) where !runningIDs.contains(automation.id) {
            _ = await run(automation, dryRun: false, triggeredManually: false)
        }
    }

    private func arm() {
        timer?.invalidate()
        timer = nil
        guard let next = store.nextFireDate else { return }
        let fireDate = max(next, Date().addingTimeInterval(1))
        let t = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                await self?.catchUp()
                self?.arm()
            }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Running

    /// Runs a saved automation now. Manual runs (wheel / Settings) don't need the
    /// record to be enabled.
    @discardableResult
    func run(id: UUID, dryRun: Bool = false) async -> AutomationRunRecord? {
        guard let automation = store.automation(id: id) else { return nil }
        return await run(automation, dryRun: dryRun, triggeredManually: true)
    }

    @discardableResult
    func run(_ automation: Automation, dryRun: Bool, triggeredManually: Bool) async -> AutomationRunRecord? {
        guard !runningIDs.contains(automation.id) else { return nil }
        let scriptURL = store.scriptURL(for: automation)
        guard FileManager.default.fileExists(atPath: scriptURL.path) else {
            let record = AutomationRunRecord(startedAt: Date(), finishedAt: Date(), exitCode: 127,
                                             wasDryRun: dryRun, outputTail: "Script file is missing.")
            store.recordRun(record, output: record.outputTail, id: automation.id)
            return record
        }

        runningIDs.insert(automation.id)
        defer { runningIDs.remove(automation.id) }

        let started = Date()
        let (exitCode, output) = await Self.execute(
            language: automation.language,
            scriptPath: scriptURL.path,
            dryRun: dryRun && automation.supportsDryRun
        )
        let record = AutomationRunRecord(
            startedAt: started,
            finishedAt: Date(),
            exitCode: exitCode,
            wasDryRun: dryRun,
            outputTail: String(output.suffix(2_000))
        )
        store.recordRun(record, output: output, id: automation.id)

        // A scheduled run failing in the background would otherwise be invisible.
        if !triggeredManually, exitCode != 0 {
            await NotificationHelper.showNotification(
                title: "Automation failed: \(automation.name)",
                message: "Exit code \(exitCode). See the run log in Settings → Automations."
            )
        }
        return record
    }

    /// Runs an unsaved draft (the review card's Dry run) from a temp file.
    func run(draft: AutomationDraft) async -> (exitCode: Int32, output: String) {
        let language = draft.resolvedLanguage
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wheelcmd-automation-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("script.\(language.fileExtension)")
        do {
            try draft.script.write(to: url, atomically: true, encoding: .utf8)
            if language == .shell {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
        } catch {
            return (1, "Couldn't write the script: \(error.localizedDescription)")
        }
        return await Self.execute(language: language, scriptPath: url.path,
                                  dryRun: draft.supportsDryRun ?? false)
    }

    /// Spawns the interpreter via `ShellExecutor` and collects combined output.
    private static func execute(language: AutomationLanguage, scriptPath: String, dryRun: Bool)
        async -> (exitCode: Int32, output: String) {
        let launch = language.launch(scriptPath: scriptPath, extraArguments: dryRun ? ["--dry-run"] : [])
        let collector = OutputCollector()
        let (_, exitCode) = await ShellExecutor.execute(
            command: launch.command,
            arguments: launch.arguments,
            captureOutput: { stdout, stderr in collector.append(stdout, stderr) }
        )
        return (exitCode, collector.text)
    }
}

/// Thread-safe accumulator for the readability-handler callbacks.
private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""

    func append(_ stdout: String, _ stderr: String) {
        lock.lock(); defer { lock.unlock() }
        buffer += stdout
        buffer += stderr
    }

    var text: String {
        lock.lock(); defer { lock.unlock() }
        return buffer
    }
}
