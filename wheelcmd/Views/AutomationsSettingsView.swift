//
//  AutomationsSettingsView.swift
//  wheelcmd
//
//  Settings → Automations: the scripts the AI created for the user. Enable/disable,
//  see the schedule and last run, run now, view the log, reveal the folder, delete.
//  New automations come from the Ask AI bar ("New automation…" just opens it with a
//  seed prompt).
//

import SwiftUI
import AppKit

extension Notification.Name {
    /// Switches the Settings window to the Automations tab.
    static let openAutomationsSettings = Notification.Name("openAutomationsSettings")
}

struct AutomationsSettingsView: View {
    @ObservedObject var store = AutomationStore.shared
    @ObservedObject var scheduler = AutomationScheduler.shared
    @ObservedObject var appSettings = AppSettings.shared

    @State private var logViewing: Automation?
    @State private var pendingDelete: Automation?

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Automations are scripts the AI writes for you and wheelcmd keeps and runs — on a schedule, or from the wheel.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Ask for one in plain words, e.g. “delete files in ~/Downloads older than 7 days every day at 9am”. You review the script before anything is saved; new automations start switched off.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        CommandPaletteController.shared.present(prompt: "Create an automation that ")
                    } label: {
                        Label("New automation…", systemImage: "sparkles")
                    }
                    .disabled(!appSettings.commandPaletteEnabled)
                    .help(appSettings.commandPaletteEnabled ? "Opens Ask AI." : "Enable Ask AI first (Settings → Ask AI).")
                }
            }

            Section("Your automations") {
                if store.automations.isEmpty {
                    Text("None yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.automations) { automation in
                        row(automation)
                    }
                }
            }

            Section {
                LabeledContent("Stored in") {
                    HStack(spacing: 8) {
                        Text(store.rootURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([store.rootURL]) }
                            .controlSize(.small)
                    }
                }
                Text("Scheduled runs happen while wheelcmd is running (it's a login item, so that's nearly always). A run missed while the Mac was asleep catches up once on wake. Failures post a notification.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Automations")
        .sheet(item: $logViewing) { automation in
            AutomationLogSheet(automation: automation, store: store)
        }
        .confirmationDialog(
            "Delete “\(pendingDelete?.name ?? "")”?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let pendingDelete { store.delete(pendingDelete.id) }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("This removes the script and its run log. Wheel items pointing at it will stop working.")
        }
    }

    // MARK: Row

    @ViewBuilder
    private func row(_ automation: Automation) -> some View {
        let isRunning = scheduler.runningIDs.contains(automation.id)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Toggle("", isOn: Binding(
                    get: { automation.isEnabled },
                    set: { store.setEnabled($0, id: automation.id) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(automation.schedule.isManual)
                .help(automation.schedule.isManual ? "Manual automations run from the wheel or “Run now”." : "")

                VStack(alignment: .leading, spacing: 2) {
                    Text(automation.name)
                        .font(.system(size: 13, weight: .semibold))
                    if !automation.description.isEmpty {
                        Text(automation.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    HStack(spacing: 6) {
                        Text(automation.schedule.summary)
                        if let next = automation.nextRunAt, automation.isEnabled {
                            Text("· next \(next.formatted(.relative(presentation: .named)))")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                lastRunBadge(automation)

                Menu {
                    Button("Run now") { Task { await scheduler.run(id: automation.id) } }
                        .disabled(isRunning)
                    if automation.supportsDryRun {
                        Button("Dry run") { Task { await scheduler.run(id: automation.id, dryRun: true) } }
                            .disabled(isRunning)
                    }
                    Divider()
                    Button("View run log…") { logViewing = automation }
                        .disabled(automation.lastRun == nil)
                    Button("Reveal script in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([store.scriptURL(for: automation)])
                    }
                    Button("Edit in Ask AI…") {
                        CommandPaletteController.shared.presentForEditing(automation)
                    }
                    .disabled(!appSettings.commandPaletteEnabled)
                    Divider()
                    Button("Delete…", role: .destructive) { pendingDelete = automation }
                } label: {
                    if isRunning {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .menuStyle(.borderlessButton)
                .frame(width: 28)
            }

            if let permissions = automation.needsPermissions {
                Label(permissions, systemImage: "lock.shield")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func lastRunBadge(_ automation: Automation) -> some View {
        if let run = automation.lastRun {
            HStack(spacing: 4) {
                Circle()
                    .fill(run.succeeded ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(run.finishedAt.formatted(.relative(presentation: .named)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .help(run.succeeded ? "Last run succeeded" : "Last run exited \(run.exitCode)")
        } else {
            Text("never run")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}

// MARK: - Log sheet

struct AutomationLogSheet: View {
    let automation: Automation
    let store: AutomationStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Run log — \(automation.name)")
                    .font(.headline)
                Spacer()
                Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([store.logURL(for: automation)]) }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            ScrollView {
                Text(store.log(for: automation) ?? "No runs recorded yet.")
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.textBackgroundColor)))
        }
        .padding(16)
        .frame(width: 640, height: 440)
    }
}
