//
//  NotesExportTests.swift
//  wheelcmdTests
//
//  Save to Notes: the Markdown → Notes-HTML emitter, the AppleScript builder (string
//  escaping, folder handling), the `save_to_notes` tool payload, and title derivation.
//  Nothing here talks to Notes.
//

import XCTest
@testable import wheelcmd

final class MarkdownHTMLTests: XCTestCase {

    func testHeadings_MapToH1ToH3_AndClamp() {
        XCTAssertEqual(MarkdownHTML.render("# Title"), "<h1>Title</h1>")
        XCTAssertEqual(MarkdownHTML.render("## Sub"), "<h2>Sub</h2>")
        XCTAssertEqual(MarkdownHTML.render("##### Deep"), "<h3>Deep</h3>")
    }

    func testParagraphs_AreDivs_SeparatedByBlankLine() {
        let html = MarkdownHTML.render("One\n\nTwo")
        XCTAssertEqual(html, "<div>One</div><div><br></div><div>Two</div>")
    }

    func testNoSpacerDirectlyAfterHeading() {
        let html = MarkdownHTML.render("# Title\nBody")
        XCTAssertEqual(html, "<h1>Title</h1><div>Body</div>")
    }

    func testLists() {
        XCTAssertEqual(MarkdownHTML.render("- a\n- b"), "<ul><li>a</li><li>b</li></ul>")
        XCTAssertEqual(MarkdownHTML.render("1. a\n2. b"), "<ol><li>a</li><li>b</li></ol>")
    }

    func testInline_BoldItalicCodeLink() {
        XCTAssertEqual(MarkdownHTML.inline("**bold** and *it* and `x < y`"),
                       "<b>bold</b> and <i>it</i> and <tt>x &lt; y</tt>")
        XCTAssertEqual(MarkdownHTML.inline("see [docs](https://a.b/c?x=1&y=2)"),
                       "see <a href=\"https://a.b/c?x=1&amp;y=2\">docs</a>")
    }

    func testInline_DoesNotItalicise_SnakeCaseOrAsterisksInsideWords() {
        XCTAssertEqual(MarkdownHTML.inline("file_name_here"), "file_name_here")
        XCTAssertEqual(MarkdownHTML.inline("2*3*4"), "2*3*4")
    }

    func testInline_UnmatchedBacktick_StaysLiteral() {
        XCTAssertEqual(MarkdownHTML.inline("a ` b"), "a ` b")
    }

    func testInline_NoStylingInsideCodeSpans() {
        XCTAssertEqual(MarkdownHTML.inline("`**not bold**`"), "<tt>**not bold**</tt>")
    }

    func testCodeBlock_KeepsLinesAndIndentation_Escaped() {
        let html = MarkdownHTML.render("```sh\necho \"<hi>\"\n  nested\n```")
        XCTAssertEqual(html, "<div><tt>echo &quot;&lt;hi&gt;&quot;<br>&nbsp;&nbsp;nested</tt></div>")
    }

    func testQuote() {
        XCTAssertEqual(MarkdownHTML.render("> wise"), "<blockquote>wise</blockquote>")
    }

    func testNoteBody_StartsWithEscapedTitle() {
        let html = MarkdownHTML.noteBody(title: "A & B", markdown: "text")
        XCTAssertTrue(html.hasPrefix("<h1>A &amp; B</h1>"))
        XCTAssertTrue(html.hasSuffix("<div>text</div>"))
    }
}

final class AppleNotesScriptTests: XCTestCase {

    func testQuoted_EscapesBackslashesAndQuotes() {
        XCTAssertEqual(AppleNotesScript.quoted(#"say "hi" \ bye"#), #""say \"hi\" \\ bye""#)
    }

    func testCreateNote_DefaultAccountAndFolder() {
        let script = AppleNotesScript.createNote(bodyHTML: "<h1>T</h1>", folder: "", account: "")
        XCTAssertTrue(script.contains("set theAccount to default account"))
        XCTAssertTrue(script.contains("set theTarget to theAccount"))
        XCTAssertFalse(script.contains("make new folder"))
        XCTAssertTrue(script.contains(#"make new note at theTarget with properties {body:"<h1>T</h1>"}"#))
        XCTAssertTrue(script.contains("return id of theNote as text"))
    }

    func testCreateNote_NamedFolder_IsLookedUpThenCreated() {
        let script = AppleNotesScript.createNote(bodyHTML: "x", folder: "AI \"Answers\"", account: "iCloud")
        XCTAssertTrue(script.contains(#"set theAccount to account "iCloud""#))
        XCTAssertTrue(script.contains(#"set theTarget to folder "AI \"Answers\"" of theAccount"#))
        XCTAssertTrue(script.contains(#"make new folder at theAccount with properties {name:"AI \"Answers\""}"#))
    }

    func testParseFolderList() {
        let output = "iCloud\tNotes\niCloud\tWork\nOn My Mac\tNotes\n\nbroken line\n"
        let folders = AppleNotesScript.parseFolderList(output)
        XCTAssertEqual(folders, [
            .init(account: "iCloud", name: "Notes"),
            .init(account: "iCloud", name: "Work"),
            .init(account: "On My Mac", name: "Notes")
        ])
        XCTAssertEqual(folders[0].id, "iCloud\tNotes")
    }

    func testClassify_PermissionAndGenericErrors() {
        XCTAssertTrue(AppleNotesBridge.classify("execution error: Not authorized to send Apple events to Notes. (-1743)").isPermissionProblem)
        if case .notesUnavailable = AppleNotesBridge.classify("execution error: Notes got an error: Application isn’t running. (-600)") {
        } else {
            XCTFail("-600 should be classified as unavailable")
        }
        if case .script(let msg) = AppleNotesBridge.classify("5:6: execution error: Something odd. (-2700)") {
            XCTAssertEqual(msg, "Something odd. (-2700)")
        } else {
            XCTFail("expected a generic script error")
        }
    }
}

final class SaveToNotesDraftTests: XCTestCase {

    func testDecode_FullPayload() {
        let json = #"{"title":"  Packing list ","body":"- socks\n- charger","folder":"Travel"}"#
        let draft = SaveToNotesDraft.decode(fromToolJSON: json)
        XCTAssertEqual(draft, SaveToNotesDraft(title: "Packing list", body: "- socks\n- charger", folder: "Travel"))
    }

    func testDecode_EmptyTitle_DerivedFromHeading_AndBlankFolderDropped() {
        let json = "{\"title\":\"\",\"body\":\"# Weekly plan\\nstuff\",\"folder\":\"  \"}"
        let draft = SaveToNotesDraft.decode(fromToolJSON: json)
        XCTAssertEqual(draft?.title, "Weekly plan")
        XCTAssertNil(draft?.folder)
    }

    func testDecode_MissingBody_IsRejected() {
        XCTAssertNil(SaveToNotesDraft.decode(fromToolJSON: #"{"title":"x"}"#))
        XCTAssertNil(SaveToNotesDraft.decode(fromToolJSON: "not json"))
    }

    func testDeriveTitle_PrefersHeading_StripsInlineMarkdown() {
        XCTAssertEqual(NotesExport.deriveTitle(fromMarkdown: "intro\n## **Setup** `steps`\n…", fallback: "q"),
                       "Setup steps")
    }

    func testDeriveTitle_FallsBackToQuestion_AndClips() {
        let long = String(repeating: "word ", count: 30)
        let title = NotesExport.deriveTitle(fromMarkdown: "no headings here", fallback: long)
        XCTAssertTrue(title.hasSuffix("…"))
        XCTAssertLessThanOrEqual(title.count, 61)
        XCTAssertEqual(NotesExport.deriveTitle(fromMarkdown: "", fallback: "  \n "), "Note")
    }
}
