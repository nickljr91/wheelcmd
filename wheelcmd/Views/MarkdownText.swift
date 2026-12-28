//
//  MarkdownText.swift
//  wheelcmd
//
//  A lightweight block-level Markdown renderer for AI answers (headings, bold/italic,
//  lists, code blocks). SwiftUI's `Text(AttributedString(markdown:))` only handles
//  inline styling, so we split into blocks ourselves and render each, using the
//  built-in inline parser inside paragraphs. Code blocks get Copy + Save actions.
//

import SwiftUI
import AppKit

// MARK: - Blocks

enum MarkdownBlock {
    case heading(level: Int, text: String)
    case paragraph(String)
    case bullet([String])
    case ordered([String])
    case code(language: String?, code: String)
    case quote(String)
}

enum MarkdownParser {
    static func parse(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let lines = text.components(separatedBy: "\n")
        var i = 0
        var paragraph: [String] = []

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph = []
            }
        }

        while i < lines.count {
            let raw = lines[i]
            let trimmed = raw.trimmingCharacters(in: .whitespaces)

            // Fenced code block
            if trimmed.hasPrefix("```") {
                flushParagraph()
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[i]); i += 1
                }
                if i < lines.count { i += 1 } // consume closing fence
                blocks.append(.code(language: lang.isEmpty ? nil : lang,
                                    code: code.joined(separator: "\n")))
                continue
            }

            // Heading
            if trimmed.hasPrefix("#") {
                flushParagraph()
                let hashes = trimmed.prefix(while: { $0 == "#" })
                let level = min(hashes.count, 3)
                let content = trimmed.dropFirst(hashes.count).trimmingCharacters(in: .whitespaces)
                blocks.append(.heading(level: level, text: String(content)))
                i += 1; continue
            }

            // Blockquote
            if trimmed.hasPrefix(">") {
                flushParagraph()
                blocks.append(.quote(String(trimmed.dropFirst(1)).trimmingCharacters(in: .whitespaces)))
                i += 1; continue
            }

            // Unordered list (group consecutive items)
            if isBullet(trimmed) {
                flushParagraph()
                var items: [String] = []
                while i < lines.count, isBullet(lines[i].trimmingCharacters(in: .whitespaces)) {
                    items.append(String(lines[i].trimmingCharacters(in: .whitespaces).dropFirst(2)))
                    i += 1
                }
                blocks.append(.bullet(items)); continue
            }

            // Ordered list
            if isOrdered(trimmed) {
                flushParagraph()
                var items: [String] = []
                while i < lines.count, isOrdered(lines[i].trimmingCharacters(in: .whitespaces)) {
                    items.append(orderedContent(lines[i].trimmingCharacters(in: .whitespaces)))
                    i += 1
                }
                blocks.append(.ordered(items)); continue
            }

            // Blank line → paragraph break
            if trimmed.isEmpty {
                flushParagraph(); i += 1; continue
            }

            paragraph.append(trimmed)
            i += 1
        }

        flushParagraph()
        return blocks
    }

    private static func isBullet(_ s: String) -> Bool {
        s.hasPrefix("- ") || s.hasPrefix("* ") || s.hasPrefix("+ ")
    }
    private static func isOrdered(_ s: String) -> Bool {
        let digits = s.prefix(while: { $0.isNumber })
        return !digits.isEmpty && s.dropFirst(digits.count).hasPrefix(". ")
    }
    private static func orderedContent(_ s: String) -> String {
        let digits = s.prefix(while: { $0.isNumber })
        return String(s.dropFirst(digits.count + 2))
    }
}

// MARK: - View

struct MarkdownText: View {
    let text: String
    /// (code, language) → save it as a script. Shows a Save button on code blocks.
    var onSaveScript: ((String, String?) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(MarkdownParser.parse(text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            inline(text)
                .font(.system(size: headingSize(level), weight: .bold))
                .padding(.top, 2)

        case .paragraph(let text):
            inline(text)
                .font(.system(size: 14))
                .fixedSize(horizontal: false, vertical: true)

        case .bullet(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items.indices, id: \.self) { idx in
                    HStack(alignment: .top, spacing: 7) {
                        Text("•").font(.system(size: 14))
                        inline(items[idx]).font(.system(size: 14))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .ordered(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items.indices, id: \.self) { idx in
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(idx + 1).").font(.system(size: 14, weight: .medium))
                        inline(items[idx]).font(.system(size: 14))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .quote(let text):
            inline(text)
                .font(.system(size: 14)).italic()
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Rectangle().frame(width: 2).foregroundStyle(.secondary.opacity(0.5))
                }

        case .code(let language, let code):
            codeBlock(language: language, code: code)
        }
    }

    private func inline(_ string: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attr = try? AttributedString(markdown: string, options: options) {
            return Text(attr)
        }
        return Text(string)
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 20
        case 2: return 17
        default: return 15
        }
    }

    private func codeBlock(language: String?, code: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text((language?.isEmpty == false ? language! : "code"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button { copy(code) } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Copy code")
                if let onSaveScript {
                    Button { onSaveScript(code, language) } label: {
                        Label("Save", systemImage: "arrow.down.circle")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .help("Save as a script to your download folder")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.08))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 12.5, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
            }
        }
        .background(Color.primary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func copy(_ code: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(code, forType: .string)
    }
}
