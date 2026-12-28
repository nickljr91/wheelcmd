//
//  LLMClient.swift
//  wheelcmd
//
//  Streaming LLM clients for the command palette's "Ask AI" mode. Swift has no
//  official Anthropic/OpenAI SDK, so these talk raw HTTPS + Server-Sent Events via
//  URLSession.bytes(for:). One provider is active at a time (chosen in Settings).
//

import Foundation

// MARK: - Provider

/// The LLM providers the command palette can talk to. New providers slot in by
/// adding a case + a matching LLMProviderClient.
enum LLMProvider: String, CaseIterable, Identifiable {
    case anthropic
    case openai

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .anthropic: return "Claude (Anthropic)"
        case .openai: return "OpenAI"
        }
    }

    /// Keychain account used by APIKeyStore.
    var keychainAccount: String {
        switch self {
        case .anthropic: return "llmAnthropicKey"
        case .openai: return "llmOpenAIKey"
        }
    }

    /// A sensible default model id for a fresh install.
    var defaultModel: String {
        switch self {
        // Guidance: default to the most capable Claude model. Sonnet/Haiku are
        // offered in the picker for faster, cheaper quick answers.
        case .anthropic: return "claude-opus-4-8"
        case .openai: return "gpt-4o"
        }
    }

    /// Known Claude model ids surfaced in the Settings picker. OpenAI uses a free
    /// text field instead (model catalog changes often).
    static let anthropicModels: [String] = [
        "claude-opus-4-8",
        "claude-sonnet-5",
        "claude-haiku-4-5"
    ]

    /// Where to get an API key, shown as a Settings hint.
    var apiKeyURL: String {
        switch self {
        case .anthropic: return "https://console.anthropic.com/settings/keys"
        case .openai: return "https://platform.openai.com/api-keys"
        }
    }
}

// MARK: - Errors

enum LLMError: LocalizedError {
    case missingKey(LLMProvider)
    case http(status: Int, body: String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .missingKey(let provider):
            return "No \(provider.displayName) API key set. Add one in Settings → Ask AI."
        case .http(let status, let body):
            let detail = body.isEmpty ? "" : " — \(body.prefix(300))"
            return "The provider returned an error (HTTP \(status))\(detail)"
        case .network(let message):
            return "Network error: \(message)"
        }
    }
}

// MARK: - Stream events

/// What the model emits while answering. `toolStarted` lets the UI show activity
/// like "Searching the web…"; `toolCall` is a completed *client* tool invocation
/// (name + the JSON input the model produced) for the app to act on.
enum LLMStreamEvent {
    case text(String)
    case toolStarted(label: String)
    case toolCall(name: String, inputJSON: String)
}

// MARK: - Client tools

/// A tool the *app* implements. Sent to the provider as a tool definition; when the
/// model calls it, the stream yields `.toolCall` and the app acts (we don't loop a
/// tool_result back — the call itself is the deliverable, e.g. a reviewed automation).
struct LLMToolSpec {
    let name: String
    let description: String
    /// JSON Schema (object) for the tool input.
    let inputSchema: [String: Any]

    /// Anthropic `tools[]` entry.
    var anthropicDefinition: [String: Any] {
        ["name": name, "description": description, "input_schema": inputSchema]
    }

    /// OpenAI chat-completions `tools[]` entry.
    var openAIDefinition: [String: Any] {
        ["type": "function",
         "function": ["name": name, "description": description, "parameters": inputSchema]]
    }

    /// Lets the AI hand back a complete, scheduled automation instead of a code block.
    /// The schema mirrors `AutomationDraft` (snake_case keys).
    static let createAutomation = LLMToolSpec(
        name: "create_automation",
        description: """
        Create (or revise) an automation: a script wheelcmd stores and runs on a schedule         or on demand. Call this whenever the user wants something to happen automatically,         repeatedly, at a time, or as a reusable one-tap action on their Mac — e.g. "delete         files in X every day at 9", "back up Y weekly", "clean my Downloads". Also call it         when they ask to change an automation you already proposed (send the full updated         definition). The user reviews it before anything is saved or run. Prefer moving         files to the Trash over rm; support a --dry-run flag that only prints what would         happen; keep scripts self-contained for macOS.
        """,
        inputSchema: [
            "type": "object",
            "properties": [
                "name": ["type": "string", "description": "Short title, e.g. 'Clean Downloads nightly'."],
                "description": ["type": "string", "description": "One or two sentences on what it does and any caveats."],
                "language": ["type": "string", "enum": ["shell", "applescript", "python", "javascript", "swift"],
                             "description": "Interpreter. Default shell (zsh/bash)."],
                "script": ["type": "string", "description": "The complete script, with shebang for shell scripts."],
                "schedule": [
                    "type": "object",
                    "properties": [
                        "kind": ["type": "string", "enum": ["manual", "interval", "daily", "weekly"]],
                        "interval_seconds": ["type": "integer", "description": "For kind=interval; minimum 60."],
                        "hour": ["type": "integer", "minimum": 0, "maximum": 23, "description": "Local hour for daily/weekly."],
                        "minute": ["type": "integer", "minimum": 0, "maximum": 59],
                        "weekdays": ["type": "array", "items": ["type": "integer", "minimum": 1, "maximum": 7],
                                     "description": "For kind=weekly: 1=Sunday … 7=Saturday."]
                    ],
                    "required": ["kind"]
                ],
                "needs_permissions": ["type": "string",
                                      "description": "Permissions the script needs (e.g. Full Disk Access), or omit."],
                "supports_dry_run": ["type": "boolean",
                                     "description": "True if the script accepts --dry-run and only prints its plan."]
            ],
            "required": ["name", "description", "script", "schedule"]
        ]
    )

    /// Lets the AI file its answer straight into the user's notes app (Apple Notes).
    /// The app writes the note as soon as the call arrives and shows a confirmation
    /// card; the body is Markdown rendered to Notes HTML (see `MarkdownHTML`).
    static let saveToNotes = LLMToolSpec(
        name: "save_to_notes",
        description: """
        Save content as a new note in the user's notes app (Apple Notes). Call this only         when the user asks for something to be saved, written, put or filed into their         notes — e.g. "save this to my notes", "write a note with…", "put that in Apple         Notes". Put the complete content in `body` as Markdown (headings, lists, bold,         links, code blocks are kept); do not repeat it in your reply — just say in one         sentence what you saved. Only set `folder` when the user named one.
        """,
        inputSchema: [
            "type": "object",
            "properties": [
                "title": ["type": "string", "description": "Short note title (one line)."],
                "body": ["type": "string", "description": "The full note content in Markdown."],
                "folder": ["type": "string",
                           "description": "Notes folder to file it in, only if the user named one. Otherwise omit."]
            ],
            "required": ["title", "body"]
        ]
    )
}

/// System guidance sent with every AI request: concise Markdown + macOS-first scripts.
let llmSystemPrompt = """
You are a fast assistant embedded in wheelcmd, a macOS menu-bar app. Keep answers \
concise and formatted in Markdown.

This is a macOS-only tool. When asked to write a script or command, default to something \
that runs on macOS with no extra setup: a zsh or bash shell script (using tools available \
on macOS), or AppleScript / osascript when that fits better. Include a shebang for shell \
scripts. Only use another language or platform if the user explicitly asks for it. Briefly \
note if a script needs special permissions or Homebrew.

Automations: when the user wants something done automatically, on a schedule, repeatedly, \
or as a reusable one-tap action (e.g. "every day at 9", "each week", "whenever I need to"), \
do NOT just paste a script — call the create_automation tool with the full definition. \
Safety rules for those scripts: move files to the Trash (e.g. via osascript "tell app \
\"Finder\" to delete") instead of rm when deleting user files, accept a --dry-run flag that \
only prints what would happen, never prompt for input, and set needs_permissions if the \
script touches protected folders or controls other apps. Say in one or two sentences what \
you created; the user reviews and enables it themselves.

Notes: when the user asks for something to be saved, written or put into their notes \
(Apple Notes), call the save_to_notes tool with a short title and the complete content as \
Markdown in body — don't also paste that content in your reply, just confirm in one \
sentence. Don't call it unless they asked for a note.
"""

/// One turn in a conversation, sent to the provider.
struct LLMMessage {
    let role: String   // "user" | "assistant"
    let content: String
}

// MARK: - Client protocol

protocol LLMProviderClient {
    /// Streams the assistant's answer for the given conversation (full history each
    /// call — the APIs are stateless). `tools` are client tools the model may call.
    func stream(messages: [LLMMessage], tools: [LLMToolSpec]) -> AsyncThrowingStream<LLMStreamEvent, Error>
}

// MARK: - Shared SSE helpers

private enum SSE {
    /// Extracts the JSON payload from a `data: {...}` SSE line, or nil for
    /// comments/blank lines/`[DONE]`.
    static func payload(from line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let value = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if value.isEmpty || value == "[DONE]" { return nil }
        return value
    }

    /// Reads a status code and (on failure) the whole body so we can surface a
    /// useful error instead of an empty stream.
    static func validate(_ response: URLResponse, bytes: URLSession.AsyncBytes) async throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            var body = ""
            for try await line in bytes.lines { body += line + "\n" }
            throw LLMError.http(status: http.statusCode, body: body.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

// MARK: - Anthropic

struct AnthropicClient: LLMProviderClient {
    let apiKey: String
    let model: String
    var webSearch: Bool = false
    /// Fast = basic web search (no code-execution result filtering). Slower "smart"
    /// mode uses the dynamic-filtering variant where the model supports it.
    var webSearchFast: Bool = true

    /// Models that support the dynamic-filtering web search variant. Others (e.g.
    /// Haiku) fall back to the basic tool.
    private static let dynamicFilterModels: Set<String> = [
        "claude-opus-4-8", "claude-opus-4-7", "claude-opus-4-6",
        "claude-sonnet-5", "claude-sonnet-4-6"
    ]

    static func label(forClientTool name: String) -> String {
        switch name {
        case LLMToolSpec.createAutomation.name: return "Drafting automation…"
        case LLMToolSpec.saveToNotes.name: return "Writing your note…"
        default: return "Running \(name)…"
        }
    }

    private var webSearchTool: [String: Any] {
        // Basic variant runs no code-execution filtering → much lower latency.
        let type: String
        if webSearchFast {
            type = "web_search_20250305"
        } else {
            type = Self.dynamicFilterModels.contains(model)
                ? "web_search_20260209"
                : "web_search_20250305"
        }
        // Cap searches so a quick answer can't spin through many rounds.
        return ["type": type, "name": "web_search", "max_uses": 3]
    }

    func stream(messages: [LLMMessage], tools: [LLMToolSpec]) -> AsyncThrowingStream<LLMStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
                    request.httpMethod = "POST"
                    request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                    request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
                    request.setValue("application/json", forHTTPHeaderField: "content-type")

                    let hasTools = webSearch || !tools.isEmpty
                    var body: [String: Any] = [
                        "model": model,
                        // Tool calls carry whole scripts → give them room.
                        "max_tokens": hasTools ? 4096 : 1024,
                        "stream": true,
                        // No `thinking` param → fast quick answers.
                        "system": llmSystemPrompt,
                        "messages": messages.map { ["role": $0.role, "content": $0.content] }
                    ]
                    var toolDefs: [[String: Any]] = []
                    if webSearch {
                        // Server-side tool — Anthropic runs it inside this response.
                        toolDefs.append(webSearchTool)
                    }
                    toolDefs += tools.map { $0.anthropicDefinition }
                    if !toolDefs.isEmpty { body["tools"] = toolDefs }
                    request.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    try await SSE.validate(response, bytes: bytes)

                    // Client tool_use blocks arrive as a start (name) + input_json_delta
                    // fragments + stop; accumulate per content-block index.
                    var pendingTools: [Int: (name: String, json: String)] = [:]

                    readLoop: for try await line in bytes.lines {
                        guard let payload = SSE.payload(from: line),
                              let data = payload.data(using: .utf8),
                              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                        else { continue }

                        let index = obj["index"] as? Int ?? -1
                        switch obj["type"] as? String {
                        case "content_block_start":
                            guard let block = obj["content_block"] as? [String: Any] else { break }
                            switch block["type"] as? String {
                            case "server_tool_use":
                                // A server tool (e.g. web_search) is running — signal the UI.
                                let name = block["name"] as? String ?? "tool"
                                let label = name == "web_search" ? "Searching the web…" : "Running \(name)…"
                                continuation.yield(.toolStarted(label: label))
                            case "tool_use":
                                let name = block["name"] as? String ?? "tool"
                                pendingTools[index] = (name, "")
                                continuation.yield(.toolStarted(label: Self.label(forClientTool: name)))
                            default:
                                break
                            }
                        case "content_block_delta":
                            guard let delta = obj["delta"] as? [String: Any] else { break }
                            if let text = delta["text"] as? String {
                                continuation.yield(.text(text))
                            } else if let partial = delta["partial_json"] as? String,
                                      var pending = pendingTools[index] {
                                pending.json += partial
                                pendingTools[index] = pending
                            }
                        case "content_block_stop":
                            if let pending = pendingTools.removeValue(forKey: index) {
                                continuation.yield(.toolCall(name: pending.name,
                                                             inputJSON: pending.json.isEmpty ? "{}" : pending.json))
                            }
                        case "message_stop":
                            break readLoop
                        default:
                            break
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let error as LLMError {
                    continuation.finish(throwing: error)
                } catch {
                    continuation.finish(throwing: LLMError.network(error.localizedDescription))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - OpenAI

struct OpenAIClient: LLMProviderClient {
    let apiKey: String
    let model: String

    func stream(messages: [LLMMessage], tools: [LLMToolSpec]) -> AsyncThrowingStream<LLMStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
                    request.httpMethod = "POST"
                    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")

                    // Prepend the system prompt (macOS-first scripts, etc.).
                    var openAIMessages: [[String: String]] = [["role": "system", "content": llmSystemPrompt]]
                    openAIMessages += messages.map { ["role": $0.role, "content": $0.content] }

                    var body: [String: Any] = [
                        "model": model,
                        "stream": true,
                        "messages": openAIMessages
                    ]
                    if !tools.isEmpty {
                        body["tools"] = tools.map { $0.openAIDefinition }
                    }
                    request.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    try await SSE.validate(response, bytes: bytes)

                    // Function calls stream as `tool_calls[i]` deltas: the name on the
                    // first chunk, then argument fragments. Flush when the stream ends.
                    var pendingTools: [Int: (name: String, json: String)] = [:]
                    var announced = Set<Int>()

                    for try await line in bytes.lines {
                        guard let payload = SSE.payload(from: line),
                              let data = payload.data(using: .utf8),
                              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let choices = obj["choices"] as? [[String: Any]],
                              let delta = choices.first?["delta"] as? [String: Any]
                        else { continue }
                        if let text = delta["content"] as? String {
                            continuation.yield(.text(text))
                        }
                        if let calls = delta["tool_calls"] as? [[String: Any]] {
                            for call in calls {
                                let index = call["index"] as? Int ?? 0
                                let function = call["function"] as? [String: Any] ?? [:]
                                var pending = pendingTools[index] ?? ("", "")
                                if let name = function["name"] as? String, !name.isEmpty { pending.name = name }
                                if let args = function["arguments"] as? String { pending.json += args }
                                pendingTools[index] = pending
                                if !announced.contains(index), !pending.name.isEmpty {
                                    announced.insert(index)
                                    continuation.yield(.toolStarted(label: AnthropicClient.label(forClientTool: pending.name)))
                                }
                            }
                        }
                    }
                    for index in pendingTools.keys.sorted() {
                        let pending = pendingTools[index]!
                        guard !pending.name.isEmpty else { continue }
                        continuation.yield(.toolCall(name: pending.name,
                                                     inputJSON: pending.json.isEmpty ? "{}" : pending.json))
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let error as LLMError {
                    continuation.finish(throwing: error)
                } catch {
                    continuation.finish(throwing: LLMError.network(error.localizedDescription))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Service

/// Resolves the active provider + key + model from settings and returns a stream.
enum LLMService {
    static func stream(messages: [LLMMessage], tools: [LLMToolSpec] = []) -> AsyncThrowingStream<LLMStreamEvent, Error> {
        let settings = AppSettings.shared
        let provider = settings.llmProvider

        guard let key = APIKeyStore.shared.key(for: provider), !key.isEmpty else {
            return AsyncThrowingStream { $0.finish(throwing: LLMError.missingKey(provider)) }
        }

        let model = settings.llmModel.trimmingCharacters(in: .whitespaces).isEmpty
            ? provider.defaultModel
            : settings.llmModel

        let client: LLMProviderClient
        switch provider {
        case .anthropic:
            // Web search is currently an Anthropic server-side tool.
            client = AnthropicClient(apiKey: key, model: model,
                                     webSearch: settings.webSearchEnabled,
                                     webSearchFast: settings.webSearchFastMode)
        case .openai:
            client = OpenAIClient(apiKey: key, model: model)
        }
        return client.stream(messages: messages, tools: tools)
    }
}
