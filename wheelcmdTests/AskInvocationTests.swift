//
//  AskInvocationTests.swift
//  wheelcmdTests
//
//  The `wheelcmd://ask` URL scheme → AskRequest normalisation used by the URL
//  handler and the "Ask wheelcmd" App Intent.
//

import XCTest
@testable import wheelcmd

final class AskInvocationTests: XCTestCase {

    private func parse(_ string: String) -> AskRequest? {
        guard let url = URL(string: string) else {
            XCTFail("not a URL: \(string)")
            return nil
        }
        return AskRequest.parse(url)
    }

    // MARK: - Parsing

    func testParse_BareAsk_OpensEmptyBar() {
        let request = parse("wheelcmd://ask")
        XCTAssertEqual(request, .empty)
        XCTAssertNil(request?.prompt)
        XCTAssertEqual(request?.submit, false)
    }

    func testParse_WithQuestion_SubmitsByDefault() {
        let request = parse("wheelcmd://ask?q=how+do+I+list+open+ports")
        XCTAssertEqual(request?.prompt, "how do I list open ports")
        XCTAssertEqual(request?.submit, true)
    }

    func testParse_PercentEncodedQuestion_IsDecoded() {
        let request = parse("wheelcmd://ask?q=what%27s%20my%20IP%3F")
        XCTAssertEqual(request?.prompt, "what's my IP?")
    }

    func testParse_EncodedPlus_StaysAPlus() {
        // "%2B" is a literal plus; only a raw "+" is form-style space.
        XCTAssertEqual(parse("wheelcmd://ask?q=1%2B1%3D%3F")?.prompt, "1+1=?")
    }

    func testParse_SubmitZero_OnlyPrefills() {
        XCTAssertEqual(parse("wheelcmd://ask?q=hello&submit=0")?.submit, false)
        XCTAssertEqual(parse("wheelcmd://ask?q=hello&submit=false")?.submit, false)
        XCTAssertEqual(parse("wheelcmd://ask?q=hello&submit=no")?.submit, false)
        XCTAssertEqual(parse("wheelcmd://ask?q=hello&submit=1")?.submit, true)
    }

    func testParse_BlankQuestion_IsTreatedAsEmpty() {
        let request = parse("wheelcmd://ask?q=%20%20")
        XCTAssertNil(request?.prompt)
        XCTAssertEqual(request?.submit, false, "nothing to submit")
    }

    func testParse_PromptAlias_IsAccepted() {
        XCTAssertEqual(parse("wheelcmd://ask?prompt=hi")?.prompt, "hi")
    }

    func testParse_IsCaseInsensitiveOnSchemeAndHost() {
        XCTAssertNotNil(parse("WheelCmd://ASK?q=x"))
    }

    func testParse_PathForm_IsAccepted() {
        XCTAssertNotNil(parse("wheelcmd:///ask"))
    }

    func testParse_OtherHost_IsRejected() {
        XCTAssertNil(parse("wheelcmd://open?q=x"))
        XCTAssertNil(parse("wheelcmd://"))
    }

    func testParse_OtherScheme_IsRejected() {
        XCTAssertNil(parse("https://ask?q=x"))
        XCTAssertNil(parse("cleanshot://capture-area"))
    }

    // MARK: - Request semantics

    func testInit_TrimsAndNormalisesBlankPrompt() {
        let request = AskRequest(prompt: "  tidy me  ", submit: true)
        XCTAssertEqual(request.prompt, "tidy me")
        XCTAssertTrue(request.submit)

        let blank = AskRequest(prompt: "   ", submit: true)
        XCTAssertNil(blank.prompt)
        XCTAssertFalse(blank.submit, "submit is meaningless without a prompt")
    }

    // MARK: - URL building (round-trips)

    func testURL_RoundTrips() {
        let cases: [AskRequest] = [
            .empty,
            AskRequest(prompt: "list big files in ~/Downloads", submit: true),
            AskRequest(prompt: "draft, don't send", submit: false),
            AskRequest(prompt: "unicode ✓ & reserved=chars?", submit: true),
        ]
        for request in cases {
            XCTAssertEqual(AskRequest.parse(request.url), request, "\(request.url)")
        }
    }

    func testURL_EmptyRequest_IsBareAsk() {
        XCTAssertEqual(AskRequest.empty.url.absoluteString, "wheelcmd://ask")
    }
}
