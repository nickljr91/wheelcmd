#!/bin/bash
set -e

# Extracts one version's section from wheelcmd/Changelog.md — the same file the app
# shows in its "What's New" window — so a release's notes are written once and
# reused for the GitHub release body and the Sparkle update dialog.
#
# Usage:
#   scripts/changelog-notes.sh <version>            # Markdown section to stdout
#   scripts/changelog-notes.sh <version> --html     # minimal HTML (for Sparkle's dialog)
#   scripts/changelog-notes.sh <version> --check    # exit 1 (silently) if no section exists
#
# A section is "## <version> — <date>" (or "## [<version>] - <date>"); it ends at
# the next "## " heading.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHANGELOG="${CHANGELOG:-$(dirname "${SCRIPT_DIR}")/wheelcmd/Changelog.md}"

VERSION="$1"
MODE="${2:-}"
if [ -z "${VERSION}" ]; then
    echo "Usage: $0 <version> [--html|--check]" >&2
    exit 2
fi
if [ ! -f "${CHANGELOG}" ]; then
    echo "Error: ${CHANGELOG} not found" >&2
    exit 1
fi

# Pull out the lines between "## <version>…" and the next "## " heading.
SECTION=$(awk -v ver="${VERSION}" '
    /^## / {
        if (found) exit
        heading = substr($0, 4)
        gsub(/^[\[ ]+|[\] ]+$/, "", heading)
        split(heading, parts, / (—|–|-) /)
        v = parts[1]; gsub(/^[\[ ]+|[\] ]+$/, "", v)
        if (v == ver) { found = 1 }
        next
    }
    found { print }
' "${CHANGELOG}")

# Trim leading/trailing blank lines.
SECTION=$(printf '%s\n' "${SECTION}" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' | sed '/./,$!d')

if [ -z "$(printf '%s' "${SECTION}" | tr -d '[:space:]')" ]; then
    if [ "${MODE}" = "--check" ]; then exit 1; fi
    echo "Error: no '## ${VERSION}' section with notes in ${CHANGELOG}" >&2
    exit 1
fi

case "${MODE}" in
    --check)
        exit 0
        ;;
    --html)
        # Tiny Markdown → HTML: ### headings, bullet lists (with wrapped lines), paragraphs, links.
        printf '%s\n' "${SECTION}" | awk '
            function esc(s) { gsub(/&/, "\\&amp;", s); gsub(/</, "\\&lt;", s); gsub(/>/, "\\&gt;", s); return s }
            function close_list() { if (inlist) { print "</ul>"; inlist = 0 } }
            function close_item() { if (item != "") { print "<li>" esc(item) "</li>"; item = "" } }
            /^### / { close_item(); close_list(); print "<h3>" esc(substr($0, 5)) "</h3>"; next }
            /^[-*] / { close_item(); if (!inlist) { print "<ul>"; inlist = 1 } item = substr($0, 3); next }
            /^[ \t]*$/ { close_item(); close_list(); next }
            { line = $0; sub(/^[ \t]+/, "", line)
              if (item != "") { item = item " " line } else { close_list(); print "<p>" esc(line) "</p>" } }
            END { close_item(); close_list() }
        ' | sed -E 's#\[([^]]+)\]\((https?://[^)" ]+)\)#<a href="\2">\1</a>#g'
        ;;
    "")
        printf '%s\n' "${SECTION}"
        ;;
    *)
        echo "Unknown option: ${MODE}" >&2
        exit 2
        ;;
esac
