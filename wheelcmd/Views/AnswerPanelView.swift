//
//  AnswerPanelView.swift
//  wheelcmd
//
//  The rounded card to the right of the search bar. Shows the session's conversation
//  (this session only — no persisted memory) and a follow-up input to keep chatting.
//

import SwiftUI

struct AnswerPanelView: View {
    @ObservedObject var model: CommandPaletteViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().opacity(0.5)
            thread
            Divider().opacity(0.5)
            followUpBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(VisualEffectBlur(material: .hudWindow))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 30, y: 14)
        .padding(18)
    }

    // MARK: Header

    private var hasAnswer: Bool {
        model.conversation.contains { $0.role == .assistant && !$0.text.isEmpty }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
            Text(model.providerName)
                .font(.system(size: 13, weight: .semibold))

            Spacer()

            if model.isStreaming {
                ProgressView().controlSize(.small)
                Button("Stop") { model.stopStreaming() }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }

            Button { model.saveLastAnswerToNotes() } label: {
                Image(systemName: "note.text.badge.plus")
            }
            .buttonStyle(.borderless)
            .disabled(model.isStreaming || !hasAnswer)
            .help("Save last answer to Apple Notes")

            Button { model.copyAnswer() } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .disabled(!hasAnswer)
            .help("Copy last answer")

            Button { model.controller?.dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.cancelAction)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: Conversation

    private var thread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(model.conversation) { message in
                        messageRow(message, isLast: message.id == model.conversation.last?.id)
                    }

                    if let error = model.errorText {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                    }

                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(16)
            }
            .onChange(of: model.conversation.last?.text) {
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: model.conversation.count) {
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    @ViewBuilder
    private func messageRow(_ message: CommandPaletteViewModel.ChatMessage, isLast: Bool) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .font(.system(size: 14))
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.accentColor.opacity(0.22))
                    )
            }
        case .assistant:
            if message.text.isEmpty {
                if let status = model.statusText, isLast {
                    HStack(spacing: 7) {
                        Image(systemName: "globe").foregroundStyle(Color.accentColor)
                        Text(status)
                        ProgressView().controlSize(.small)
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                } else if model.isStreaming && isLast {
                    Text("Thinking…")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
            } else {
                MarkdownText(text: message.text) { code, language in
                    model.saveScript(code: code, language: language)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let draft = message.automationDraft {
                AutomationReviewCard(message: message, draft: draft, model: model)
            }
            if let export = message.noteExport {
                NoteExportCard(messageID: message.id, export: export, model: model)
            }
        }
    }

    // MARK: Follow-up input

    private var followUpBar: some View {
        HStack(spacing: 8) {
            TextField("Ask a follow-up…", text: $model.followUp)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .onSubmit { model.sendFollowUp() }

            Button { model.sendFollowUp() } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 20))
            }
            .buttonStyle(.borderless)
            .disabled(model.isStreaming ||
                      model.followUp.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}


// MARK: - Note export card

/// Shown under an answer that was sent to Apple Notes (by the model's `save_to_notes`
/// call or the header button): saving → saved (Open in Notes) → or failed (Retry /
/// Allow in Settings when Automation permission is the problem).
struct NoteExportCard: View {
    let messageID: UUID
    let export: CommandPaletteViewModel.NoteExport
    @ObservedObject var model: CommandPaletteViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(iconColor)
                .frame(width: 18)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(export.draft.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                Text(statusText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            switch export.phase {
            case .saving:
                ProgressView().controlSize(.small)
            case .saved:
                Button("Open in Notes") { model.openSavedNote(messageID: messageID) }
                    .controlSize(.small)
            case .failed(_, let isPermission):
                HStack(spacing: 6) {
                    if isPermission {
                        Button("Allow…") { AppleNotesBridge.openAutomationPrivacySettings() }
                    }
                    Button("Retry") { model.retryNoteSave(messageID: messageID) }
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.yellow.opacity(0.10))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.yellow.opacity(0.25), lineWidth: 1))
        )
    }

    private var icon: String {
        switch export.phase {
        case .saving: return "note.text"
        case .saved: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var iconColor: Color {
        switch export.phase {
        case .saving: return .secondary
        case .saved: return .green
        case .failed: return .orange
        }
    }

    private var statusText: String {
        switch export.phase {
        case .saving:
            return "Saving to Apple Notes…"
        case .saved(let note):
            let folder = note.folder.isEmpty ? "Notes" : note.folder
            return "Saved to Apple Notes › \(folder)"
        case .failed(let message, _):
            return message
        }
    }
}

// MARK: - Automation review card

/// Shown when the model answers with a `create_automation` tool call. Nothing is
/// saved or run until the user clicks: Dry run executes the draft with `--dry-run`
/// from a temp file; Save stores it disabled; Save & enable schedules it.
struct AutomationReviewCard: View {
    let message: CommandPaletteViewModel.ChatMessage
    let draft: AutomationDraft
    @ObservedObject var model: CommandPaletteViewModel

    @State private var showScript = true

    private var schedule: AutomationSchedule { draft.schedule.resolved }
    private var isSaved: Bool { message.isSaved }
    /// Linked to a stored record → the buttons update it instead of adding another.
    private var isUpdate: Bool { message.linkedAutomationID != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.2.circlepath")
                    .foregroundStyle(Color.accentColor)
                Text(draft.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)
                Spacer()
                Text(draft.resolvedLanguage.displayName)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                    .foregroundStyle(.secondary)
            }

            if !draft.description.isEmpty {
                Text(draft.description)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Label(schedule.summary, systemImage: schedule.isManual ? "hand.tap" : "calendar.badge.clock")
                .font(.system(size: 12.5, weight: .medium))

            if let permissions = draft.needsPermissions?.nilIfEmpty {
                Label(permissions, systemImage: "lock.shield")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            DisclosureGroup(isExpanded: $showScript) {
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(draft.script.trimmingCharacters(in: .newlines))
                        .font(.system(size: 11.5, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(maxHeight: 220)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.25)))
            } label: {
                Text("Script").font(.system(size: 12, weight: .medium))
            }

            if message.isDryRunning {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text("Dry run in progress…").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            } else if let output = message.dryRunOutput {
                VStack(alignment: .leading, spacing: 4) {
                    Label(
                        (message.dryRunExitCode ?? 0) == 0 ? "Dry run finished" : "Dry run exited \(message.dryRunExitCode ?? -1)",
                        systemImage: (message.dryRunExitCode ?? 0) == 0 ? "checkmark.circle" : "xmark.octagon"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle((message.dryRunExitCode ?? 0) == 0 ? Color.green : Color.orange)
                    ScrollView {
                        Text(output)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(maxHeight: 140)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.25)))
                }
            }

            HStack(spacing: 8) {
                if isSaved {
                    Label(message.savedEnabled ? "Saved & enabled" : "Saved (disabled)",
                          systemImage: "checkmark.seal.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.green)
                    Text("· ask a change below to revise it")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Automations…") {
                        NotificationCenter.default.post(name: .openAutomationsSettings, object: nil)
                        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 12))
                } else {
                    Button("Dry run") { model.dryRunAutomation(messageID: message.id) }
                        .disabled(!(draft.supportsDryRun ?? false) || message.isDryRunning)
                        .help((draft.supportsDryRun ?? false)
                              ? "Run the script with --dry-run; it only prints what it would do."
                              : "This script doesn't declare a --dry-run mode.")
                    Spacer()
                    Button(isUpdate ? "Update" : "Save") {
                        model.saveAutomation(messageID: message.id, enable: false)
                    }
                    .help(isUpdate
                          ? "Replace the saved automation's script and schedule; keeps its current on/off state."
                          : "Store it in Settings → Automations, switched off.")
                    Button(isUpdate ? "Update & enable" : "Save & enable") {
                        model.saveAutomation(messageID: message.id, enable: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(schedule.isManual)
                    .help(schedule.isManual
                          ? "Manual automations don't need enabling — save, then run them from the wheel."
                          : (isUpdate ? "Replace the saved automation and switch it on." : "Store it and start the schedule."))
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(0.10))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1))
        )
    }
}
