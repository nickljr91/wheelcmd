//
//  Changelog.swift
//  wheelcmd
//
//  The user-facing release notes bundled with the app (Changelog.md) and a small
//  parser for them. The same file feeds the in-app "What's New" window and, via
//  scripts/changelog-notes.sh, the GitHub release + Sparkle update notes.
//

import Foundation

// MARK: - Model

/// One `### Section` inside a release (or the untitled run of bullets before any section).
struct ChangelogSection: Equatable {
    var title: String?
    var items: [String]
}

/// One `## <version> — <date>` block of the changelog.
struct ChangelogRelease: Identifiable, Equatable {
    /// Marketing version string, e.g. `"2.18"`. `nil` for the `## Unreleased` section.
    var version: String?
    /// Date exactly as written after the dash, e.g. `"2026-10-21"`.
    var date: String?
    var sections: [ChangelogSection]

    var id: String { version ?? "unreleased" }
    var isUnreleased: Bool { version == nil }

    /// Every bullet in the release, sections flattened in order.
    var allItems: [String] { sections.flatMap(\.items) }
}

// MARK: - Parsing

enum Changelog {
    static let resourceName = "Changelog"
    static let resourceExtension = "md"

    /// The changelog shipped inside the app bundle (empty if the resource is missing).
    static func bundled(in bundle: Bundle = .main) -> [ChangelogRelease] {
        guard let url = bundle.url(forResource: resourceName, withExtension: resourceExtension),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        return parse(text)
    }

    /// Parses the Markdown changelog into releases, newest first as written.
    ///
    /// Grammar (deliberately small):
    /// - `## 2.18 — 2026-10-21` / `## [2.18] - 2026-10-21` / `## 2.18` starts a release.
    ///   `## Unreleased` / `## [Unreleased]` starts the unreleased block (version `nil`).
    /// - `### Title` starts a section inside the current release.
    /// - `- item` / `* item` adds a bullet; following indented or plain lines continue it.
    /// - Everything before the first `##` heading (the file's own instructions) is ignored.
    static func parse(_ markdown: String) -> [ChangelogRelease] {
        var releases: [ChangelogRelease] = []
        var current: ChangelogRelease?
        var section: ChangelogSection?

        func closeSection() {
            guard var release = current, let open = section else { return }
            if !open.items.isEmpty { release.sections.append(open) }
            current = release
            section = nil
        }
        func closeRelease() {
            closeSection()
            if let release = current { releases.append(release) }
            current = nil
        }

        for rawLine in markdown.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("## ") && !line.hasPrefix("### ") {
                closeRelease()
                let heading = String(line.dropFirst(3))
                current = release(fromHeading: heading)
                continue
            }
            guard current != nil else { continue }   // preamble before the first release

            if line.hasPrefix("### ") {
                closeSection()
                let title = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                section = ChangelogSection(title: title.isEmpty ? nil : title, items: [])
                continue
            }
            if line.isEmpty { continue }

            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                if section == nil { section = ChangelogSection(title: nil, items: []) }
                section?.items.append(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
                continue
            }

            // Continuation of the previous bullet (wrapped lines); a stray paragraph with no
            // bullet before it becomes its own item so nothing written is silently dropped.
            if section == nil { section = ChangelogSection(title: nil, items: []) }
            if let last = section?.items.indices.last {
                section?.items[last] += " " + line
            } else {
                section?.items.append(line)
            }
        }
        closeRelease()
        return releases
    }

    private static func release(fromHeading heading: String) -> ChangelogRelease {
        // Split "2.18 — 2026-10-21" / "[2.18] - 2026-10-21" / "2.18" into version + date.
        let separators: [String] = [" — ", " – ", " - "]
        var head = heading
        var date: String?
        for sep in separators {
            if let range = heading.range(of: sep) {
                head = String(heading[..<range.lowerBound])
                date = String(heading[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        head = head.trimmingCharacters(in: CharacterSet(charactersIn: "[] ").union(.whitespaces))
        if head.caseInsensitiveCompare("unreleased") == .orderedSame {
            return ChangelogRelease(version: nil, date: nil, sections: [])
        }
        return ChangelogRelease(version: head, date: date?.isEmpty == true ? nil : date, sections: [])
    }

    // MARK: Versions

    /// Numeric, component-wise version comparison: `"2.10" > "2.9"`, `"2.1" == "2.1.0"`.
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let lhs = components(of: a)
        let rhs = components(of: b)
        let count = max(lhs.count, rhs.count)
        for i in 0..<count {
            let l = i < lhs.count ? lhs[i] : 0
            let r = i < rhs.count ? rhs[i] : 0
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    private static func components(of version: String) -> [Int] {
        version
            .trimmingCharacters(in: .whitespaces)
            .split(separator: ".")
            .map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }
}
