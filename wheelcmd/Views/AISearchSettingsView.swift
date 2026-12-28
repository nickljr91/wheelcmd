//
//  AISearchSettingsView.swift
//  wheelcmd
//
//  Settings for the Ask AI bar: enable toggle, hotkey, how it's reached from the
//  wheel / Spotlight / Shortcuts, LLM provider + model, and the API key (stored in
//  the Keychain via APIKeyStore).
//

import SwiftUI
import AppKit

struct AISearchSettingsView: View {
    @ObservedObject var appSettings = AppSettings.shared
    @ObservedObject var history = ChatHistoryStore.shared

    @State private var apiKeyDraft = ""
    @State private var keyStatusToken = 0  // bump to recompute stored-key status
    @State private var viewingSession: ChatSession?

    // Apple Notes folder picker.
    @State private var notesFolders: [AppleNotesScript.Folder] = []
    @State private var notesFoldersLoading = false
    @State private var notesFoldersError: AppleNotesBridge.BridgeError?

    // Hotkey recorder session state.
    @State private var isEditingHotkey = false
    @State private var tempModifiers: Set<KeyModifier> = []
    @State private var tempKey = ""

    private var hasStoredKey: Bool {
        _ = keyStatusToken
        return APIKeyStore.shared.hasKey(for: appSettings.llmProvider)
    }

    var body: some View {
        Form {
            Section("Ask AI") {
                Toggle("Enable Ask AI", isOn: $appSettings.commandPaletteEnabled)
                    .toggleStyle(.switch)
                Text("A Spotlight-style bar for asking your AI anything. It isn't a file search — Spotlight already does that.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LabeledContent("Hotkey") {
                    HStack(spacing: Theme.Spacing.tight) {
                        Text(appSettings.searchHotkeyDisplay)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Radius.small)
                                    .fill(Color.accentColor.opacity(0.15))
                            )
                        Button("Change…") { startEditingHotkey() }
                        Button("Reset") {
                            appSettings.searchHotkeyModifiers = [.option]
                            appSettings.searchHotkeyKeyCode = "space"
                        }
                    }
                }

                if isEditingHotkey {
                    HotkeyRecorderView(
                        modifiers: $tempModifiers,
                        key: $tempKey,
                        onSave: saveHotkey,
                        onCancel: { isEditingHotkey = false }
                    )
                    Text("Tip: type the word \"space\" for the Space bar.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

            }

            Section("From the wheel") {
                Toggle("Type to ask while the wheel is open", isOn: $appSettings.wheelTypeToAskEnabled)
                    .toggleStyle(.switch)
                    .disabled(!appSettings.commandPaletteEnabled)
                Text("Open the wheel and just start typing: the wheel closes and your keystrokes land in the Ask AI bar. The wheel also gets an Ask button next to Screenshot and Record.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("From Spotlight & Shortcuts") {
                Text("Ask AI is an App Shortcut, so Spotlight and the Shortcuts app can run it: type \"Ask wheelcmd\" in Spotlight, or add the \"Ask wheelcmd\" action to a shortcut and pass it a question.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent("URL scheme") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("wheelcmd://ask")
                        Text("wheelcmd://ask?q=your+question")
                    }
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                }
                Text("The first opens an empty bar; the second asks immediately. Add &submit=0 to pre-fill without sending. Works from Raycast, Alfred, Shortcuts or a terminal (`open \"wheelcmd://ask?q=…\"`).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Provider") {
                Picker("Provider", selection: $appSettings.llmProvider) {
                    ForEach(LLMProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .pickerStyle(.menu)

                if appSettings.llmProvider == .anthropic {
                    Picker("Model", selection: $appSettings.llmModel) {
                        ForEach(LLMProvider.anthropicModels, id: \.self) { id in
                            Text(id).tag(id)
                        }
                    }
                    .pickerStyle(.menu)
                    Text("Sonnet / Haiku are faster and cheaper for quick answers.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    LabeledContent("Model") {
                        TextField("e.g. gpt-4o", text: $appSettings.llmModel)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }

            Section("Tools") {
                Toggle("Let the AI search the web", isOn: $appSettings.webSearchEnabled)
                    .toggleStyle(.switch)
                    .disabled(appSettings.llmProvider != .anthropic)
                if appSettings.llmProvider == .anthropic {
                    Text("Claude decides when to search and cites results in its answer. Adds a little latency and cost per search.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if appSettings.webSearchEnabled {
                        Toggle("Fast web search", isOn: $appSettings.webSearchFastMode)
                            .toggleStyle(.switch)
                        Text(appSettings.webSearchFastMode
                             ? "Fast: a plain web search (no result-filtering step). Much quicker."
                             : "Smart: Claude runs code to filter results before answering — higher quality, but slower (spins up a sandbox each time).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Web search is currently available for Claude only.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Save to Notes") {
                LabeledContent("Apple Notes folder") {
                    HStack(spacing: Theme.Spacing.tight) {
                        Picker("", selection: notesFolderSelection) {
                            Text("Default folder").tag("")
                            if !notesFolders.isEmpty {
                                Divider()
                                ForEach(notesFolders) { folder in
                                    Text(notesFolderLabel(folder)).tag(folder.id)
                                }
                            }
                            // Keep a stored folder selectable before the list has loaded.
                            if !appSettings.notesExportFolder.isEmpty,
                               !notesFolders.contains(where: { $0.id == storedFolderID }) {
                                Text(appSettings.notesExportFolder).tag(storedFolderID)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)

                        if notesFoldersLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Refresh") { loadNotesFolders() }
                        }
                    }
                }

                if let error = notesFoldersError {
                    HStack(spacing: Theme.Spacing.tight) {
                        Label(error.errorDescription ?? "Couldn't read your Notes folders.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        if error.isPermissionProblem {
                            Button("Open Privacy Settings") { AppleNotesBridge.openAutomationPrivacySettings() }
                                .controlSize(.small)
                        }
                    }
                }

                Text("Ask the AI to \"save this to my notes\", or use the note button on an answer, and wheelcmd writes it into Apple Notes here. The first time, macOS asks you to allow wheelcmd to control Notes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .onAppear { if notesFolders.isEmpty && !notesFoldersLoading { loadNotesFolders() } }

            Section("Chat history") {
                Toggle("Save chat history", isOn: $appSettings.saveChatHistory)
                    .toggleStyle(.switch)

                if appSettings.saveChatHistory {
                    if history.sessions.isEmpty {
                        Text("No saved chats yet. Ask the AI something and it'll appear here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(history.sessions.prefix(25)) { session in
                            Button { viewingSession = session } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(session.title)
                                            .lineLimit(1)
                                        Text("\(session.updatedAt.formatted(date: .abbreviated, time: .shortened)) · \(session.messages.count) messages")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Delete", role: .destructive) { history.delete(session.id) }
                            }
                        }

                        Button("Clear History", role: .destructive) { history.clearAll() }
                    }
                }

                Text("Saved locally on this Mac. History is for review only — it isn't fed back to the AI as memory yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("API Key") {
                LabeledContent("\(appSettings.llmProvider.displayName) key") {
                    HStack(spacing: Theme.Spacing.tight) {
                        SecureField("Paste your API key", text: $apiKeyDraft)
                            .textFieldStyle(.roundedBorder)
                        Button("Save") { saveKey() }
                            .buttonStyle(.borderedProminent)
                            .disabled(apiKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: hasStoredKey ? "checkmark.seal.fill" : "exclamationmark.triangle")
                        .foregroundStyle(hasStoredKey ? .green : .orange)
                    Text(hasStoredKey ? "A key is saved for this provider." : "No key saved yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if hasStoredKey {
                        Button("Remove") { removeKey() }
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                    Spacer()
                    Link("Get a key", destination: URL(string: appSettings.llmProvider.apiKeyURL)!)
                        .font(.caption)
                }
                Text("Keys are stored securely in your macOS Keychain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Ask AI")
        .sheet(item: $viewingSession) { session in
            ChatTranscriptView(session: session)
        }
        .onAppear { loadKeyDraft() }
        .onChange(of: appSettings.llmProvider) {
            ensureModelForProvider()
            loadKeyDraft()
        }
    }

    // MARK: - Actions

    private func loadKeyDraft() {
        apiKeyDraft = APIKeyStore.shared.key(for: appSettings.llmProvider) ?? ""
        keyStatusToken += 1
    }

    private func saveKey() {
        _ = APIKeyStore.shared.saveKey(apiKeyDraft, for: appSettings.llmProvider)
        keyStatusToken += 1
    }

    private func removeKey() {
        APIKeyStore.shared.deleteKey(for: appSettings.llmProvider)
        apiKeyDraft = ""
        keyStatusToken += 1
    }

    /// Keep the model id sensible for the newly-selected provider.
    private func ensureModelForProvider() {
        let provider = appSettings.llmProvider
        let current = appSettings.llmModel
        switch provider {
        case .anthropic:
            if !LLMProvider.anthropicModels.contains(current) {
                appSettings.llmModel = provider.defaultModel
            }
        case .openai:
            if current.isEmpty || LLMProvider.anthropicModels.contains(current) {
                appSettings.llmModel = provider.defaultModel
            }
        }
    }

    // MARK: Apple Notes folder

    /// Picker tag for the stored folder: "account<TAB>folder", or "" for the default.
    private var storedFolderID: String {
        appSettings.notesExportFolder.isEmpty
            ? "" : "\(appSettings.notesExportAccount)\t\(appSettings.notesExportFolder)"
    }

    private var notesFolderSelection: Binding<String> {
        Binding(
            get: { storedFolderID },
            set: { id in
                let parts = id.components(separatedBy: "\t")
                if parts.count == 2 {
                    appSettings.notesExportAccount = parts[0]
                    appSettings.notesExportFolder = parts[1]
                } else {
                    appSettings.notesExportAccount = ""
                    appSettings.notesExportFolder = ""
                }
            }
        )
    }

    /// Folder name, with the account appended only when several accounts exist.
    private func notesFolderLabel(_ folder: AppleNotesScript.Folder) -> String {
        let accounts = Set(notesFolders.map(\.account))
        return accounts.count > 1 ? "\(folder.name) (\(folder.account))" : folder.name
    }

    private func loadNotesFolders() {
        notesFoldersLoading = true
        notesFoldersError = nil
        Task {
            do {
                let folders = try await AppleNotesBridge.shared.listFolders()
                await MainActor.run {
                    notesFolders = folders
                    notesFoldersLoading = false
                }
            } catch {
                await MainActor.run {
                    notesFoldersError = (error as? AppleNotesBridge.BridgeError) ?? .script(error.localizedDescription)
                    notesFoldersLoading = false
                }
            }
        }
    }

    private func startEditingHotkey() {
        tempModifiers = Set(appSettings.searchHotkeyModifiers)
        tempKey = appSettings.searchHotkeyKeyCode
        isEditingHotkey = true
    }

    private func saveHotkey() {
        appSettings.searchHotkeyModifiers = Array(tempModifiers)
        appSettings.searchHotkeyKeyCode = tempKey.trimmingCharacters(in: .whitespaces).lowercased()
        isEditingHotkey = false
    }
}
