//
//  NotesExport.swift
//  wheelcmd
//
//  "Save to Notes": writes an Ask AI answer into the user's notes app. Apple Notes is
//  the first (and so far only) destination. Notes has no framework or URL scheme for
//  creating notes; its official API is the AppleScript dictionary, whose note body is
//  HTML. So an answer goes Markdown → a small HTML subset → `osascript` (run as a
//  child process so the UI never blocks while Notes launches; Automation TCC is
//  attributed to wheelcmd, which must carry `NSAppleEventsUsageDescription`).
//
//  Everything that builds strings (HTML, AppleScript) is pure and unit-tested; the
//  bridge is the only part that talks to Notes.
//

import Foundation
import AppKit

// MARK: - Destination

/// Which notes app answers are saved to. One case today; the enum exists so other
/// apps (Obsidian, Bear, …) slot in without reshaping the settings or the tool.
enum NotesDestination: String, CaseIterable, Identifiable {
    case appleNotes

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .appleNotes: return "Apple Notes"
        }
    }
}

// MARK: - Tool payload

/// Input of the `save_to_notes` client tool (snake_case keys, mirrors the schema).
struct SaveToNotesDraft: Equatable {
    var title: String
    /// Markdown. Rendered to HTML for Apple Notes.
    var body: String
    /// Folder the model asked for, if the user named one. Falls back to Settings.
    var folder: String?

    /// Decodes the JSON the model produced. Trims the title; an empty title is
    /// derived from the body's first heading or line.
    static func decode(fromToolJSON json: String) -> SaveToNotesDraft? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = object["body"] as? String else { return nil }
        let rawTitle = (object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = rawTitle.isEmpty ? NotesExport.deriveTitle(fromMarkdown: body, fallback: "Note") : rawTitle
        let folder = (object["folder"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return SaveToNotesDraft(title: title, body: body, folder: folder?.isEmpty == false ? folder : nil)
    }
}

// MARK: - Helpers

enum NotesExport {
    /// Title for a note built from an answer: the first Markdown heading, else the
    /// fallback (usually the user's question), clipped to a sane length.
    static func deriveTitle(fromMarkdown markdown: String, fallback: String, maxLength: Int = 60) -> String {
        for line in markdown.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("#") else { continue }
            let text = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { return clip(stripInlineMarkdown(text), to: maxLength) }
        }
        let fallbackLine = fallback
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        if !fallbackLine.isEmpty { return clip(stripInlineMarkdown(fallbackLine), to: maxLength) }
        return "Note"
    }

    private static func clip(_ s: String, to maxLength: Int) -> String {
        guard s.count > maxLength else { return s }
        let cut = s.prefix(maxLength)
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > maxLength / 2 {
            return String(cut[..<space]) + "…"
        }
        return String(cut) + "…"
    }

    private static func stripInlineMarkdown(_ s: String) -> String {
        s.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "__", with: "")
    }
}

// MARK: - Markdown → Notes HTML

/// Renders the Markdown subset `MarkdownParser` understands into the HTML Apple Notes
/// accepts for a note body. Notes maps h1/h2/h3 to Title/Heading/Subheading, keeps
/// `<b>`/`<i>`/`<a>`/`<tt>`, and treats `<div>` as a paragraph (its own export format).
/// `<pre>` loses its line breaks in Notes, so code is emitted as `<tt>` lines joined
/// with `<br>` and indentation preserved with `&nbsp;`.
enum MarkdownHTML {
    /// Full note body: an `<h1>` title line (Notes takes the first line as the note's
    /// name) followed by the rendered Markdown.
    static func noteBody(title: String, markdown: String) -> String {
        "<h1>\(escape(title))</h1>" + render(markdown)
    }

    static func render(_ markdown: String) -> String {
        let blocks = MarkdownParser.parse(markdown)
        var html = ""
        for (index, block) in blocks.enumerated() {
            // A blank line between blocks mirrors how answers look in the palette,
            // except straight after a heading, which Notes already spaces.
            if index > 0, case .heading = blocks[index - 1] {
                // no spacer after a heading
            } else if index > 0 {
                html += "<div><br></div>"
            }
            html += render(block)
        }
        return html
    }

    static func render(_ block: MarkdownBlock) -> String {
        switch block {
        case .heading(let level, let text):
            let tag = "h\(min(max(level, 1), 3))"
            return "<\(tag)>\(inline(text))</\(tag)>"
        case .paragraph(let text):
            return "<div>\(inline(text))</div>"
        case .bullet(let items):
            return "<ul>" + items.map { "<li>\(inline($0))</li>" }.joined() + "</ul>"
        case .ordered(let items):
            return "<ol>" + items.map { "<li>\(inline($0))</li>" }.joined() + "</ol>"
        case .quote(let text):
            return "<blockquote>\(inline(text))</blockquote>"
        case .code(_, let code):
            let lines = code.components(separatedBy: "\n").map { line -> String in
                let leading = line.prefix(while: { $0 == " " }).count
                let rest = escape(String(line.dropFirst(leading)))
                return String(repeating: "&nbsp;", count: leading) + rest
            }
            return "<div><tt>" + lines.joined(separator: "<br>") + "</tt></div>"
        }
    }

    /// Inline Markdown (code spans, bold, italic, links) → HTML, escaping everything else.
    static func inline(_ text: String) -> String {
        // Split on backticks: odd segments are code spans and get no further styling.
        let segments = text.components(separatedBy: "`")
        var out = ""
        for (i, segment) in segments.enumerated() {
            if i % 2 == 0 {
                out += styled(segment)
            } else if i < segments.count - 1 {
                out += "<tt>\(escape(segment))</tt>"   // a closing backtick follows
            } else {
                out += styled("`" + segment)           // unmatched trailing backtick: literal
            }
        }
        return out
    }

    private static func styled(_ raw: String) -> String {
        var s = escape(raw)
        s = replace(in: s, pattern: #"\[([^\]]+)\]\((https?://[^)\s]+)\)"#, with: "<a href=\"$2\">$1</a>")
        s = replace(in: s, pattern: #"\*\*(.+?)\*\*"#, with: "<b>$1</b>")
        s = replace(in: s, pattern: #"__(.+?)__"#, with: "<b>$1</b>")
        s = replace(in: s, pattern: #"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])"#, with: "<i>$1</i>")
        s = replace(in: s, pattern: #"(?<![\w_])_(?!\s)(.+?)(?<!\s)_(?![\w_])"#, with: "<i>$1</i>")
        return s
    }

    private static func replace(in s: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return s }
        return regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

// MARK: - AppleScript builder (pure)

/// Builds the AppleScript sent to Notes. Account/folder names and the HTML body are
/// embedded as AppleScript string literals, so they are escaped here.
enum AppleNotesScript {
    /// A folder as Notes reports it. `account` is the owning account's name
    /// (iCloud, On My Mac, Gmail, …); the same folder name can exist in several.
    struct Folder: Equatable, Hashable, Identifiable {
        var account: String
        var name: String
        var id: String { "\(account)\t\(name)" }
        var displayName: String { name }
    }

    /// Escapes a Swift string for use inside an AppleScript `"…"` literal.
    static func quoted(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Creates a note. Empty `folder` → the account's default folder; empty `account`
    /// → the default account. A named folder that doesn't exist is created. Returns
    /// the new note's id (an `x-coredata://…` URL) on stdout.
    static func createNote(bodyHTML: String, folder: String, account: String) -> String {
        let target = account.isEmpty ? "default account" : "account \(quoted(account))"
        var lines = ["tell application \"Notes\"",
                     "    set theAccount to \(target)"]
        if folder.isEmpty {
            lines.append("    set theTarget to theAccount")
        } else {
            lines += ["    try",
                      "        set theTarget to folder \(quoted(folder)) of theAccount",
                      "    on error",
                      "        set theTarget to make new folder at theAccount with properties {name:\(quoted(folder))}",
                      "    end try"]
        }
        lines += ["    set theNote to make new note at theTarget with properties {body:\(quoted(bodyHTML))}",
                  "    return id of theNote as text",
                  "end tell"]
        return lines.joined(separator: "\n")
    }

    /// Lists every account's top-level folders, one `account<TAB>folder` per line.
    static let listFolders = """
    tell application "Notes"
        set out to {}
        repeat with acc in accounts
            set accName to name of acc
            repeat with f in folders of acc
                set end of out to accName & tab & (name of f)
            end repeat
        end repeat
        set AppleScript's text item delimiters to linefeed
        return out as text
    end tell
    """

    /// Brings Notes forward on the given note.
    static func showNote(id: String) -> String {
        """
        tell application "Notes"
            show note id \(quoted(id))
            activate
        end tell
        """
    }

    /// Parses `listFolders` output.
    static func parseFolderList(_ output: String) -> [Folder] {
        output.components(separatedBy: "\n").compactMap { line in
            let parts = line.components(separatedBy: "\t")
            guard parts.count >= 2 else { return nil }
            let account = parts[0].trimmingCharacters(in: .whitespaces)
            let name = parts[1...].joined(separator: "\t").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            return Folder(account: account, name: name)
        }
    }
}

// MARK: - Bridge

/// Runs AppleScript against Notes via `/usr/bin/osascript` off the main thread.
final class AppleNotesBridge {
    static let shared = AppleNotesBridge()

    enum BridgeError: LocalizedError {
        /// The user declined the "wheelcmd wants to control Notes" prompt (or it was
        /// never answered, e.g. during a background run). AppleEvent error -1743.
        case notPermitted
        case notesUnavailable
        case script(String)

        var errorDescription: String? {
            switch self {
            case .notPermitted:
                return "wheelcmd isn't allowed to control Notes. Allow it under System Settings → Privacy & Security → Automation."
            case .notesUnavailable:
                return "Apple Notes couldn't be reached. Make sure it's installed and signed in."
            case .script(let detail):
                return detail.isEmpty ? "Notes returned an error." : detail
            }
        }

        var isPermissionProblem: Bool {
            if case .notPermitted = self { return true }
            return false
        }
    }

    struct SavedNote: Equatable {
        let id: String
        let folder: String
        let account: String
    }

    private init() {}

    /// Creates a note with the rendered Markdown and returns its Notes id.
    func createNote(title: String, markdown: String, folder: String, account: String) async throws -> SavedNote {
        let body = MarkdownHTML.noteBody(title: title, markdown: markdown)
        let script = AppleNotesScript.createNote(bodyHTML: body, folder: folder, account: account)
        let id = try await run(script).trimmingCharacters(in: .whitespacesAndNewlines)
        return SavedNote(id: id, folder: folder, account: account)
    }

    func listFolders() async throws -> [AppleNotesScript.Folder] {
        AppleNotesScript.parseFolderList(try await run(AppleNotesScript.listFolders))
    }

    func showNote(id: String) {
        Task { _ = try? await run(AppleNotesScript.showNote(id: id)) }
    }

    /// Opens System Settings on the Automation pane.
    static func openAutomationPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: osascript

    private func run(_ script: String) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-"]
            let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr
            do {
                try process.run()
            } catch {
                throw BridgeError.script(error.localizedDescription)
            }
            stdin.fileHandleForWriting.write(Data(script.utf8))
            try? stdin.fileHandleForWriting.close()
            let outData = stdout.fileHandleForReading.readDataToEndOfFile()
            let errData = stderr.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            let out = String(decoding: outData, as: UTF8.self)
            let err = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard process.terminationStatus == 0 else {
                throw Self.classify(err)
            }
            return out
        }.value
    }

    static func classify(_ stderr: String) -> BridgeError {
        if stderr.contains("-1743") || stderr.localizedCaseInsensitiveContains("not authorized") {
            return .notPermitted
        }
        // -600 procNotFound / -10810 launch failed: Notes itself couldn't be reached.
        if stderr.contains("-600") || stderr.contains("-10810") {
            return .notesUnavailable
        }
        // osascript prefixes "123:456: execution error: …"; keep just the message.
        let message = stderr.components(separatedBy: "execution error:").last?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? stderr
        return .script(message)
    }
}
