//
//  CommandPaletteController.swift
//  wheelcmd
//
//  The Ask AI bar: a borderless Spotlight-style prompt field (top-centre) that
//  streams an LLM answer into a rounded card to its right. File/app search is
//  deliberately NOT here any more — that's Spotlight's job. The bar is reached via
//  its hotkey, the wheel's Ask quick action, type-to-ask from the wheel, the
//  `wheelcmd://ask` URL scheme and the "Ask wheelcmd" App Intent (see AskInvocation).
//

import AppKit
import SwiftUI
import Combine

// MARK: - View model

@MainActor
final class CommandPaletteViewModel: ObservableObject {
    struct ChatMessage: Identifiable {
        enum Role { case user, assistant }
        let id = UUID()
        let role: Role
        var text: String
        /// Set when the model answered with a `create_automation` tool call: the
        /// review card renders from this.
        var automationDraft: AutomationDraft?
        /// The stored record this draft belongs to. Set once a draft is saved, and
        /// carried forward to later drafts in the thread (and seeded when editing an
        /// existing automation) so revisions **update** that record instead of
        /// creating a new one.
        var linkedAutomationID: UUID?
        /// This exact draft has been written to the store.
        var isSaved = false
        var savedEnabled = false
        var isDryRunning = false
        var dryRunOutput: String?
        var dryRunExitCode: Int32?
        /// Set when this answer was (or is being) saved to the user's notes app —
        /// from a `save_to_notes` tool call or the card's Save to Notes button.
        var noteExport: NoteExport?

        /// What the provider sees for this turn. Drafts are flattened to text so a
        /// follow-up ("make it 8pm instead") has the full definition in context.
        var contentForModel: String {
            var parts: [String] = []
            if !text.isEmpty { parts.append(text) }
            if let note = noteExport {
                let whereTo = note.draft.folder.map { " in folder “\($0)”" } ?? ""
                parts.append("""
                [Saved to Apple Notes\(whereTo) via save_to_notes]
                title: \(note.draft.title)
                \(note.draft.body)
                """)
            }
            guard let draft = automationDraft else {
                return parts.joined(separator: "\n\n")
            }
            parts.append("""
            [Proposed automation via create_automation]
            name: \(draft.name)
            schedule: \(draft.schedule.resolved.summary)
            language: \(draft.resolvedLanguage.rawValue)
            description: \(draft.description)
            ```\(draft.resolvedLanguage.rawValue)
            \(draft.script)
            ```
            """)
            return parts.joined(separator: "\n\n")
        }
    }

    /// A note being written to Apple Notes and how that went.
    struct NoteExport {
        enum Phase: Equatable {
            case saving
            case saved(AppleNotesBridge.SavedNote)
            case failed(message: String, isPermission: Bool)
        }
        var draft: SaveToNotesDraft
        var phase: Phase = .saving
    }

    @Published var query: String = ""
    @Published var conversation: [ChatMessage] = []   // this session only, no memory
    @Published var followUp: String = ""
    @Published var isStreaming: Bool = false
    @Published var errorText: String?
    @Published var statusText: String?   // e.g. "Searching the web…"

    weak var controller: CommandPaletteController?

    private var streamTask: Task<Void, Never>?
    private(set) var currentSessionID = UUID()   // one per conversation thread

    /// Non-nil while the thread was opened from Settings → "Edit in Ask AI": the top
    /// bar then continues the thread (so the user can just type the change) instead
    /// of starting a fresh one, and the record stays linked.
    @Published private(set) var editingAutomationID: UUID?

    var providerName: String { AppSettings.shared.llmProvider.displayName }

    /// The prompt as it would be sent.
    var prompt: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Enter: send the prompt to the LLM (or show the maps card for a directions query).
    func submit() {
        let prompt = self.prompt
        guard !prompt.isEmpty else { return }
        if editingAutomationID != nil {
            // Editing an automation: the bar is the "describe the change" field.
            guard !isStreaming else { return }
            query = ""
            sendTurn(userText: prompt)
            return
        }
        // A directions/place query goes to the maps card, not the LLM.
        if let destination = MapsQuery.parse(prompt) {
            controller?.showMap(destination: destination)
            return
        }
        // Top-bar submit starts a fresh session thread.
        conversation = []
        currentSessionID = UUID()
        sendTurn(userText: prompt)
    }

    /// Opens a thread seeded with an existing automation (its script included) so the
    /// user can describe a change and the model's next `create_automation` call lands
    /// on the *same* record.
    func startEditing(_ automation: Automation, script: String) {
        stopStreaming()
        errorText = nil
        statusText = nil
        query = ""
        followUp = ""
        editingAutomationID = automation.id
        // Keep history continuity with the session that created it when we have it.
        currentSessionID = automation.sourceSessionID ?? UUID()

        let draft = AutomationDraft(
            name: automation.name,
            description: automation.description,
            language: automation.language.rawValue,
            script: script,
            schedule: AutomationDraft.Schedule(from: automation.schedule),
            needsPermissions: automation.needsPermissions,
            supportsDryRun: automation.supportsDryRun
        )
        var seeded = ChatMessage(role: .assistant, text: "Here's the current “\(automation.name)” automation. Tell me what to change.")
        seeded.automationDraft = draft
        seeded.linkedAutomationID = automation.id
        seeded.isSaved = true
        seeded.savedEnabled = automation.isEnabled
        conversation = [
            ChatMessage(role: .user, text: "I want to revise my automation “\(automation.name)”."),
            seeded
        ]
        controller?.showAnswerPanel()
    }

    /// True when the current query would open the maps card.
    var isMapsQuery: Bool {
        MapsQuery.parse(prompt) != nil
    }

    /// Continue this session's conversation with a follow-up.
    func sendFollowUp() {
        let text = followUp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isStreaming else { return }
        followUp = ""
        sendTurn(userText: text)
    }

    private func sendTurn(userText: String) {
        streamTask?.cancel()
        errorText = nil
        statusText = nil

        conversation.append(ChatMessage(role: .user, text: userText))
        conversation.append(ChatMessage(role: .assistant, text: ""))
        let assistantIndex = conversation.count - 1

        // Full history each call (APIs are stateless), minus the empty placeholder.
        let history = conversation.prefix(assistantIndex).map {
            LLMMessage(role: $0.role == .user ? "user" : "assistant", content: $0.contentForModel)
        }

        isStreaming = true
        controller?.showAnswerPanel()

        streamTask = Task { [weak self] in
            do {
                for try await event in LLMService.stream(messages: history, tools: [.createAutomation, .saveToNotes]) {
                    if Task.isCancelled { break }
                    guard let self, self.conversation.indices.contains(assistantIndex) else { break }
                    switch event {
                    case .text(let chunk):
                        self.statusText = nil   // answer is arriving now
                        self.conversation[assistantIndex].text += chunk
                    case .toolStarted(let label):
                        self.statusText = label
                    case .toolCall(let name, let json):
                        self.statusText = nil
                        self.handleToolCall(name: name, inputJSON: json, messageIndex: assistantIndex)
                    }
                }
            } catch {
                self?.errorText = (error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription
            }
            self?.statusText = nil
            self?.isStreaming = false
            self?.persistCurrentSession()
        }
    }

    // MARK: Client tools

    private func handleToolCall(name: String, inputJSON: String, messageIndex: Int) {
        if name == LLMToolSpec.saveToNotes.name {
            guard let draft = SaveToNotesDraft.decode(fromToolJSON: inputJSON) else {
                errorText = "The AI tried to save a note but its content couldn't be read. Try asking again."
                return
            }
            saveNote(messageID: conversation[messageIndex].id, draft: draft)
            return
        }
        guard name == LLMToolSpec.createAutomation.name else { return }
        guard let draft = AutomationDraft.decode(fromToolJSON: inputJSON) else {
            errorText = "The AI proposed an automation but its definition couldn't be read. Try asking again."
            return
        }
        conversation[messageIndex].automationDraft = draft
        // A revision in the same thread targets the record an earlier draft was saved
        // to (or the one we're editing), never a fresh record.
        conversation[messageIndex].linkedAutomationID = editingAutomationID
            ?? conversation.prefix(messageIndex).reversed().compactMap(\.linkedAutomationID).first
        conversation[messageIndex].isSaved = false
        conversation[messageIndex].dryRunOutput = nil
        conversation[messageIndex].dryRunExitCode = nil
    }

    /// Review card → Save / Save & enable (new drafts) or Update / Update & enable
    /// (drafts linked to a stored record). Nothing runs until enabled.
    func saveAutomation(messageID: UUID, enable: Bool) {
        guard let index = conversation.firstIndex(where: { $0.id == messageID }),
              let draft = conversation[index].automationDraft else { return }
        let store = AutomationStore.shared
        do {
            var record = draft.toAutomation(sourceSessionID: currentSessionID)
            if let linkedID = conversation[index].linkedAutomationID,
               let existing = store.automation(id: linkedID) {
                // Update in place: same id/folder/log, createdAt preserved. "Update"
                // keeps the current switch state; "Update & enable" turns it on.
                record.id = existing.id
                record.createdAt = existing.createdAt
                record.lastRun = existing.lastRun
                record.sourceSessionID = existing.sourceSessionID ?? currentSessionID
                record.isEnabled = enable || (existing.isEnabled && !record.schedule.isManual)
                record.reschedule()
                try store.update(record, script: draft.script)
            } else {
                record = try store.add(record, script: draft.script)
                if enable { store.setEnabled(true, id: record.id) }
            }
            let saved = store.automation(id: record.id) ?? record
            conversation[index].linkedAutomationID = saved.id
            conversation[index].isSaved = true
            conversation[index].savedEnabled = saved.isEnabled
            errorText = nil
        } catch {
            errorText = "Couldn't save the automation: \(error.localizedDescription)"
        }
    }

    /// Review card → Dry run: executes the unsaved draft with `--dry-run` from a temp file.
    func dryRunAutomation(messageID: UUID) {
        guard let index = conversation.firstIndex(where: { $0.id == messageID }),
              let draft = conversation[index].automationDraft,
              !conversation[index].isDryRunning else { return }
        conversation[index].isDryRunning = true
        conversation[index].dryRunOutput = nil
        Task { [weak self] in
            let result = await AutomationScheduler.shared.run(draft: draft)
            guard let self, let i = self.conversation.firstIndex(where: { $0.id == messageID }) else { return }
            self.conversation[i].isDryRunning = false
            self.conversation[i].dryRunExitCode = result.exitCode
            self.conversation[i].dryRunOutput = result.output.isEmpty ? "(no output)" : result.output
        }
    }

    /// Saves the current thread to history (upsert by session id) once it has an answer.
    private func persistCurrentSession() {
        guard AppSettings.shared.saveChatHistory else { return }
        let stored = conversation
            .filter { !$0.contentForModel.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { StoredChatMessage(role: $0.role == .user ? .user : .assistant, text: $0.contentForModel) }
        guard stored.contains(where: { $0.role == .assistant }) else { return }

        let now = Date()
        let existing = ChatHistoryStore.shared.sessions.first { $0.id == currentSessionID }
        let session = ChatSession(
            id: currentSessionID,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now,
            provider: AppSettings.shared.llmProvider.displayName,
            messages: stored
        )
        ChatHistoryStore.shared.upsert(session)
    }

    func stopStreaming() {
        streamTask?.cancel()
        isStreaming = false
    }

    // MARK: Save to Notes

    /// The card's Save to Notes button: files the last answer under a title taken from
    /// its first heading, else the question that produced it.
    func saveLastAnswerToNotes() {
        guard let index = conversation.lastIndex(where: { $0.role == .assistant && !$0.text.isEmpty }) else { return }
        let question = conversation.prefix(index).last(where: { $0.role == .user })?.text ?? ""
        let title = NotesExport.deriveTitle(fromMarkdown: conversation[index].text, fallback: question)
        saveNote(messageID: conversation[index].id,
                 draft: SaveToNotesDraft(title: title, body: conversation[index].text, folder: nil))
    }

    /// Writes the draft to Apple Notes right away and tracks progress on the message.
    func saveNote(messageID: UUID, draft: SaveToNotesDraft) {
        guard let index = conversation.firstIndex(where: { $0.id == messageID }) else { return }
        conversation[index].noteExport = NoteExport(draft: draft, phase: .saving)

        let settings = AppSettings.shared
        // A folder the user named in the prompt wins over the Settings default; it
        // lives in the default account unless Settings points at a specific one.
        let folder = draft.folder ?? settings.notesExportFolder
        let account = settings.notesExportAccount

        Task { [weak self] in
            let phase: NoteExport.Phase
            do {
                let saved = try await AppleNotesBridge.shared.createNote(
                    title: draft.title, markdown: draft.body, folder: folder, account: account)
                phase = .saved(saved)
            } catch let error as AppleNotesBridge.BridgeError {
                phase = .failed(message: error.errorDescription ?? "Couldn't save the note.",
                                isPermission: error.isPermissionProblem)
            } catch {
                phase = .failed(message: error.localizedDescription, isPermission: false)
            }
            guard let self, let i = self.conversation.firstIndex(where: { $0.id == messageID }) else { return }
            self.conversation[i].noteExport?.phase = phase
            if case .saved = phase { self.persistCurrentSession() }
        }
    }

    func retryNoteSave(messageID: UUID) {
        guard let index = conversation.firstIndex(where: { $0.id == messageID }),
              let draft = conversation[index].noteExport?.draft else { return }
        saveNote(messageID: messageID, draft: draft)
    }

    func openSavedNote(messageID: UUID) {
        guard let message = conversation.first(where: { $0.id == messageID }),
              case .saved(let note)? = message.noteExport?.phase else { return }
        AppleNotesBridge.shared.showNote(id: note.id)
    }

    func copyAnswer() {
        guard let last = conversation.last(where: { $0.role == .assistant }) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(last.text, forType: .string)
    }

    /// Writes an AI-generated code block to the configured folder as a script and
    /// reveals it in Finder. Shell scripts are made executable.
    func saveScript(code: String, language: String?) {
        let ext = Self.scriptExtension(for: language)
        let folder = AppSettings.shared.aiScriptSaveFolderExpanded
        let fm = FileManager.default
        try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)

        let stamp = Self.timestampFormatter.string(from: Date())
        var url = URL(fileURLWithPath: folder)
            .appendingPathComponent("script-\(stamp)")
            .appendingPathExtension(ext)
        var counter = 2
        while fm.fileExists(atPath: url.path) {
            url = URL(fileURLWithPath: folder)
                .appendingPathComponent("script-\(stamp)-\(counter)")
                .appendingPathExtension(ext)
            counter += 1
        }

        do {
            try code.write(to: url, atomically: true, encoding: .utf8)
            if ext == "sh" || ext == "command" {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            errorText = "Couldn't save the script: \(error.localizedDescription)"
        }
    }

    private static func scriptExtension(for language: String?) -> String {
        switch (language ?? "").lowercased() {
        case "bash", "sh", "shell", "zsh": return "sh"
        case "command": return "command"
        case "applescript", "osascript": return "applescript"
        case "python", "py": return "py"
        case "javascript", "js", "node": return "js"
        case "ruby", "rb": return "rb"
        case "swift": return "swift"
        case "perl", "pl": return "pl"
        default: return "sh"   // "a macOS script" → default to shell
        }
    }

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f
    }()

    func reset() {
        stopStreaming()
        editingAutomationID = nil
        query = ""
        followUp = ""
        conversation = []
        errorText = nil
        statusText = nil
    }
}

// MARK: - Panels

/// The search bar — must become key to accept typing.
final class SearchBarPanel: NSPanel {
    var onCancel: (() -> Void)?

    init<Content: View>(rootView: Content) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 480),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .modalPanel
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = contentRect(forFrameRect: frame)
        contentView = hosting
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Esc
    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// The streaming-answer card — floats beside the bar, doesn't need key focus for typing
/// but may become key so its buttons work.
final class AnswerPanel: NSPanel {
    var onCancel: (() -> Void)?

    init<Content: View>(rootView: Content) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 480),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .modalPanel
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // The response window is user-movable (Spotlight-ish, but repositionable).
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = contentRect(forFrameRect: frame)
        contentView = hosting
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Esc — the card is key after the user clicks a button in it, so the search
    // bar's handler no longer sees the key.
    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

// MARK: - Controller

@MainActor
final class CommandPaletteController {
    static let shared = CommandPaletteController()

    private let model = CommandPaletteViewModel()
    private var searchPanel: SearchBarPanel?
    private var answerPanel: AnswerPanel?
    private var mapPanel: AnswerPanel?
    private var mapModel: MapDirectionsViewModel?   // retain for location callbacks
    private var isVisible = false
    private var clickOutsideMonitor: Any?

    private let searchSize = NSSize(width: 680, height: 480)
    private let answerSize = NSSize(width: 440, height: 480)
    private let gap: CGFloat = 16

    private init() {
        model.controller = self
        NotificationCenter.default.addObserver(
            self, selector: #selector(appResignedActive),
            name: NSApplication.didResignActiveNotification, object: nil
        )
    }

    func toggle() {
        isVisible ? dismiss() : present()
    }

    /// Shows the bar. `prompt` pre-fills the field (caret at the end, so the user can
    /// keep typing — this is what type-to-ask from the wheel uses); `submit` sends it
    /// straight away (URL scheme / App Intent one-shots). If the bar is already up, a
    /// non-empty prompt replaces the current one.
    func present(prompt: String = "", submit: Bool = false) {
        if isVisible {
            guard !prompt.isEmpty else { return }
            model.stopStreaming()
            model.query = prompt
            if submit { model.submit() }
            searchPanel?.makeKeyAndOrderFront(nil)
            return
        }
        isVisible = true
        model.reset()
        model.query = prompt

        let panel = SearchBarPanel(rootView: CommandPaletteView(model: model))
        panel.onCancel = { [weak self] in self?.dismiss() }
        positionSearchPanel(panel)
        searchPanel = panel

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installClickOutsideMonitor()

        if submit, !model.prompt.isEmpty {
            model.submit()
        }
    }

    /// Settings → "Edit in Ask AI": opens the bar with the answer card already showing
    /// the stored automation, so the user just types the change. The next proposal
    /// updates that record.
    func presentForEditing(_ automation: Automation) {
        let script = AutomationStore.shared.script(for: automation) ?? ""
        if !isVisible {
            present()
        }
        model.startEditing(automation, script: script)
        searchPanel?.makeKeyAndOrderFront(nil)
    }

    /// Clicking anywhere that isn't one of our panels (another of our windows, e.g.
    /// Settings, or the desktop) closes the bar. Clicks in other apps are covered by
    /// `appResignedActive`.
    private func installClickOutsideMonitor() {
        removeClickOutsideMonitor()
        clickOutsideMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.isVisible else { return event }
            let ours: [NSWindow?] = [self.searchPanel, self.answerPanel, self.mapPanel]
            if let window = event.window, ours.contains(where: { $0 === window }) {
                return event
            }
            // Popovers / menus spawned by our panels have their own windows; keep those.
            if let window = event.window, ours.contains(where: { $0 != nil && window.parent === $0 }) {
                return event
            }
            self.dismiss()
            return event
        }
    }

    private func removeClickOutsideMonitor() {
        if let clickOutsideMonitor {
            NSEvent.removeMonitor(clickOutsideMonitor)
        }
        clickOutsideMonitor = nil
    }

    /// Entry point for the URL scheme and the App Intent.
    func handle(_ request: AskRequest) {
        present(prompt: request.prompt ?? "", submit: request.submit)
    }

    func dismiss() {
        guard isVisible else { return }
        isVisible = false
        removeClickOutsideMonitor()
        model.stopStreaming()
        answerPanel?.orderOut(nil)
        answerPanel = nil
        mapPanel?.orderOut(nil)
        mapPanel = nil
        mapModel = nil
        searchPanel?.orderOut(nil)
        searchPanel = nil
    }

    /// Shows the embedded directions card to the right of the bar.
    func showMap(destination: String) {
        guard let search = searchPanel else { return }
        // Replace any conversation card.
        answerPanel?.orderOut(nil)
        answerPanel = nil

        let viewModel = MapDirectionsViewModel(destination: destination)
        mapModel = viewModel
        let panel = AnswerPanel(rootView: MapCardView(model: viewModel))
        panel.onCancel = { [weak self] in self?.dismiss() }
        mapPanel?.orderOut(nil)
        mapPanel = panel
        positionAnswerPanel(panel, relativeTo: search)
        panel.orderFront(nil)
    }

    /// Shows the answer card to the right of the bar (or below, if it would clip).
    func showAnswerPanel() {
        guard let search = searchPanel else { return }
        // Replace any maps card.
        mapPanel?.orderOut(nil)
        mapPanel = nil
        mapModel = nil
        if let existing = answerPanel {
            // Already shown — keep wherever the user dragged it.
            existing.orderFront(nil)
            return
        }
        let panel = AnswerPanel(rootView: AnswerPanelView(model: model))
        panel.onCancel = { [weak self] in self?.dismiss() }
        answerPanel = panel
        positionAnswerPanel(panel, relativeTo: search)
        panel.orderFront(nil)
    }

    // MARK: Positioning

    private func activeScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    private func positionSearchPanel(_ panel: NSPanel) {
        let visible = activeScreen().visibleFrame
        // Upper third, horizontally centred (Spotlight-like).
        let x = visible.midX - searchSize.width / 2
        let y = visible.maxY - searchSize.height - visible.height * 0.12
        panel.setFrame(NSRect(x: x, y: y, width: searchSize.width, height: searchSize.height),
                       display: true)
    }

    private func positionAnswerPanel(_ panel: NSPanel, relativeTo search: NSPanel) {
        let visible = activeScreen().visibleFrame
        let searchFrame = search.frame
        var x = searchFrame.maxX + gap
        var y = searchFrame.maxY - answerSize.height

        // Clip to the right edge → drop below the bar instead.
        if x + answerSize.width > visible.maxX {
            x = searchFrame.minX
            y = searchFrame.minY - answerSize.height - gap
        }
        // Keep on-screen vertically.
        y = max(visible.minY + gap, min(y, visible.maxY - answerSize.height))
        panel.setFrame(NSRect(x: x, y: y, width: answerSize.width, height: answerSize.height),
                       display: true)
    }

    @objc private func appResignedActive() {
        dismiss()
    }
}
