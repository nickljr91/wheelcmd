//
//  AskInvocation.swift
//  wheelcmd
//
//  The ways *outside* the app that can open the Ask AI bar:
//    • `wheelcmd://ask[?q=<question>[&submit=0]]` — URL scheme (Raycast, Alfred,
//      Shortcuts "Open URL", `open` from a terminal). Registered in Info.plist
//      (CFBundleURLTypes) and routed through AppDelegate.application(_:open:).
//    • The "Ask wheelcmd" App Intent / App Shortcut — what native Spotlight (macOS 26
//      runs App Intents inline) and the Shortcuts app see.
//  Both normalise to an `AskRequest`, which `CommandPaletteController.handle` presents.
//

import AppIntents
import Foundation

// MARK: - Request

/// A normalised "open the Ask AI bar" request.
struct AskRequest: Equatable {
    /// The question to pre-fill, or nil for an empty bar.
    var prompt: String?
    /// Send the prompt immediately (one-shot). Ignored when `prompt` is nil/blank.
    var submit: Bool

    static let empty = AskRequest(prompt: nil, submit: false)

    init(prompt: String?, submit: Bool) {
        let trimmed = prompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.prompt = (trimmed?.isEmpty ?? true) ? nil : trimmed
        self.submit = self.prompt != nil && submit
    }

    /// The URL scheme the app registers.
    static let scheme = "wheelcmd"
    /// The `ask` host/path, i.e. `wheelcmd://ask`.
    static let askHost = "ask"

    /// Parses `wheelcmd://ask?q=…&submit=0|1`. Returns nil for any other URL.
    /// `q` is pre-filled; the default is to submit it right away, `submit=0` (or
    /// `false`/`no`) only pre-fills. Without `q` the bar opens empty.
    static func parse(_ url: URL) -> AskRequest? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        // Accept both `wheelcmd://ask` (host) and `wheelcmd:///ask` / `wheelcmd:ask` (path).
        let target = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
            .lowercased()
        guard target == askHost else { return nil }

        // Decode form-style: a literal "+" is a space (hand-typed `q=how+do+I`), so work
        // from the percent-encoded items and decode ourselves.
        let encodedItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .percentEncodedQueryItems ?? []
        func value(_ names: String...) -> String? {
            encodedItems.first(where: { names.contains($0.name) })?.value?
                .replacingOccurrences(of: "+", with: "%20")
                .removingPercentEncoding
        }
        let prompt = value("q", "prompt")
        let submitRaw = value("submit")?.lowercased()
        let submit = !["0", "false", "no"].contains(submitRaw ?? "1")
        return AskRequest(prompt: prompt, submit: submit)
    }

    /// Builds the URL for a request (handy for docs, tests and "copy link").
    var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = Self.askHost
        var items: [URLQueryItem] = []
        if let prompt {
            items.append(URLQueryItem(name: "q", value: prompt))
            if !submit { items.append(URLQueryItem(name: "submit", value: "0")) }
        }
        components.queryItems = items.isEmpty ? nil : items
        return components.url!
    }
}

// MARK: - App Intent

/// "Ask wheelcmd" — exposed to Spotlight, the Shortcuts app and Siri.
struct AskWheelcmdIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask wheelcmd"
    static var description = IntentDescription(
        "Opens the Ask AI bar. Pass a question to ask it straight away, or leave it empty to just open the bar.",
        categoryName: "Ask AI"
    )
    /// The bar is a window of ours, so the app must come forward.
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Question", requestValueDialog: "What do you want to ask?")
    var question: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Ask wheelcmd \(\.$question)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard AppSettings.shared.commandPaletteEnabled else {
            throw AskIntentError.disabled
        }
        CommandPaletteController.shared.handle(AskRequest(prompt: question, submit: true))
        return .result()
    }
}

enum AskIntentError: Error, CustomLocalizedStringResourceConvertible {
    case disabled

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .disabled:
            return "Ask AI is turned off. Enable it in wheelcmd → Settings → Ask AI."
        }
    }
}

/// Registers the intent as an App Shortcut so it shows up in Spotlight / Shortcuts
/// without the user having to build a shortcut first.
struct WheelcmdShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskWheelcmdIntent(),
            phrases: [
                "Ask \(.applicationName)",
                "Ask \(.applicationName) a question",
                "Open \(.applicationName) AI"
            ],
            shortTitle: "Ask AI",
            systemImageName: "sparkles"
        )
    }
}
