//
//  InspectorLogicTests.swift
//  SnifLeaf-macOSTests
//
//  The parts of the inspector that do not draw anything: reading headers, pretty
//  printing JSON, deciding how to show a body, and the saved section state.
//

import XCTest

final class InspectorFieldsTests: XCTestCase {

    func testFieldsKeepTheStoredOrder() {
        let fields = InspectorFormatting.fields(fromJSON: #"{"Host": "a.test", "Accept": "*/*", "Zeta": "1", "Cookie": "x"}"#)
        XCTAssertEqual(fields.map(\.name), ["Host", "Accept", "Zeta", "Cookie"])
        XCTAssertEqual(fields.map(\.value), ["a.test", "*/*", "1", "x"])
    }

    func testKeyThatAppearsInsideAValueDoesNotMoveIt() {
        let fields = InspectorFormatting.fields(fromJSON: #"{"Referer": "Host", "Host": "a.test"}"#)
        XCTAssertEqual(fields.map(\.name), ["Referer", "Host"])
    }

    func testKeysWithQuotesAreFound() {
        let fields = InspectorFormatting.fields(fromJSON: #"{"b": "2", "a\"q": "1"}"#)
        XCTAssertEqual(fields.map(\.name), ["b", "a\"q"])
    }

    func testValuesThatAreNotStrings() {
        let fields = InspectorFormatting.fields(fromJSON: #"{"n": 3, "on": true, "off": false, "none": null, "list": [1,2]}"#)
        XCTAssertEqual(fields.map(\.value), ["3", "true", "false", "", "[1,2]"])
    }

    func testMissingEmptyAndBrokenTextGiveNoFields() {
        XCTAssertTrue(InspectorFormatting.fields(fromJSON: nil).isEmpty)
        XCTAssertTrue(InspectorFormatting.fields(fromJSON: "").isEmpty)
        XCTAssertTrue(InspectorFormatting.fields(fromJSON: "{}").isEmpty)
        XCTAssertTrue(InspectorFormatting.fields(fromJSON: "{not json").isEmpty)
        XCTAssertTrue(InspectorFormatting.fields(fromJSON: "[1, 2]").isEmpty)
    }

    func testHeaderLookupIgnoresCase() {
        let fields = InspectorFormatting.fields(fromJSON: #"{"content-type": "application/json"}"#)
        XCTAssertEqual(InspectorFormatting.value(of: "Content-Type", in: fields), "application/json")
        XCTAssertNil(InspectorFormatting.value(of: "Accept", in: fields))
    }

    func testStatusText() {
        XCTAssertEqual(InspectorFormatting.statusText(for: 200), "OK")
        XCTAssertEqual(InspectorFormatting.statusText(for: 404), "Not Found")
        XCTAssertEqual(InspectorFormatting.statusText(for: 299), "Success")
        XCTAssertEqual(InspectorFormatting.statusText(for: 599), "Server Error")
        XCTAssertEqual(InspectorFormatting.statusText(for: 0), "")
    }

    func testURLParts() {
        XCTAssertEqual(
            InspectorFormatting.urlParts("https://a.test/p?x=1&y=2"),
            .init(scheme: "https://", main: "a.test/p", query: "?x=1&y=2")
        )
        XCTAssertEqual(InspectorFormatting.urlParts("a.test/p"), .init(scheme: "", main: "a.test/p", query: ""))
        XCTAssertEqual(InspectorFormatting.urlParts(""), .init(scheme: "", main: "", query: ""))
    }
}

final class JSONPrettyPrinterTests: XCTestCase {

    func testKeepsKeyOrderAndNumberSpelling() {
        let pretty = JSONPrettyPrinter.prettyPrinted(#"{"b":1,"a":[1,2.50,1e3]}"#)
        XCTAssertEqual(pretty, """
        {
          "b": 1,
          "a": [
            1,
            2.50,
            1e3
          ]
        }
        """)
    }

    func testEmptyContainersStayOnOneLine() {
        XCTAssertEqual(JSONPrettyPrinter.prettyPrinted(#"{"o":{},"l":[ ]}"#), """
        {
          "o": {},
          "l": []
        }
        """)
    }

    func testPunctuationInsideStringsIsLeftAlone() {
        let pretty = JSONPrettyPrinter.prettyPrinted(#"{"k":"a,b:{c}[d] \"q\" \\"}"#)
        XCTAssertEqual(pretty, """
        {
          "k": "a,b:{c}[d] \\"q\\" \\\\"
        }
        """)
    }

    func testAlreadyIndentedTextIsNormalised() {
        let pretty = JSONPrettyPrinter.prettyPrinted("{\n    \"a\" :   1 ,\n\t\"b\":[ true ,null ]\n}")
        XCTAssertEqual(pretty, """
        {
          "a": 1,
          "b": [
            true,
            null
          ]
        }
        """)
    }

    func testOnlyObjectsAndArraysArePrettyPrinted() {
        XCTAssertNil(JSONPrettyPrinter.prettyPrinted("42"))
        XCTAssertNil(JSONPrettyPrinter.prettyPrinted(#""text""#))
        XCTAssertNil(JSONPrettyPrinter.prettyPrinted("<html></html>"))
        XCTAssertNil(JSONPrettyPrinter.prettyPrinted(#"{"a":1"#))
        XCTAssertTrue(JSONPrettyPrinter.isJSONContainer("  [1]  "))
        XCTAssertFalse(JSONPrettyPrinter.isJSONContainer(""))
    }
}

final class JSONSyntaxTests: XCTestCase {

    func testKeyStringNumberLiteralAndPunctuation() {
        let tokens = JSONSyntax.tokens(in: #"  "id": 42, "ok": true, "s": "x""#)
        let kinds = tokens.filter { $0.kind != .plain }.map(\.kind)
        XCTAssertEqual(kinds, [.key, .punctuation, .number, .punctuation, .key, .punctuation, .literal, .punctuation, .key, .punctuation, .string])
        XCTAssertEqual(tokens.map(\.text).joined(), #"  "id": 42, "ok": true, "s": "x""#, "no text is lost")
    }

    func testEscapedQuoteDoesNotEndTheString() {
        let tokens = JSONSyntax.tokens(in: #""a\"b": "c""#)
        XCTAssertEqual(tokens.first, .init(kind: .key, text: #""a\"b""#))
    }

    func testPlainTextHasNoColours() {
        let tokens = JSONSyntax.tokens(in: "hello world")
        XCTAssertTrue(tokens.allSatisfy { $0.kind == .plain })
        XCTAssertEqual(tokens.map(\.text).joined(), "hello world")
    }
}

final class BodyPreviewTests: XCTestCase {

    func testEmptyBody() {
        XCTAssertEqual(BodyPreview.make(data: nil, contentType: nil).kind, .empty)
        XCTAssertEqual(BodyPreview.make(data: Data(), contentType: "application/json").kind, .empty)
    }

    func testJSONBodyHasBothForms() {
        let preview = BodyPreview.make(data: Data(#"{"a":1}"#.utf8), contentType: "application/json")
        XCTAssertEqual(preview.kind, .json)
        XCTAssertEqual(preview.raw, #"{"a":1}"#)
        XCTAssertEqual(preview.text(pretty: true), "{\n  \"a\": 1\n}")
        XCTAssertEqual(preview.text(pretty: false), #"{"a":1}"#)
        XCTAssertEqual(preview.byteCount, 7)
    }

    func testJSONIsFoundWithoutAContentType() {
        XCTAssertEqual(BodyPreview.make(data: Data("[1]".utf8), contentType: "text/plain").kind, .json)
    }

    func testTextBodyHasOnlyTheRawForm() {
        let preview = BodyPreview.make(data: Data("<html></html>".utf8), contentType: "text/html")
        XCTAssertEqual(preview.kind, .text)
        XCTAssertFalse(preview.hasPrettyForm)
        XCTAssertEqual(preview.text(pretty: true), "<html></html>")
    }

    func testBinaryByContentType() {
        let preview = BodyPreview.make(data: Data("looks like text".utf8), contentType: "image/png")
        XCTAssertEqual(preview.kind, .binary)
        XCTAssertEqual(preview.byteCount, 15)
        XCTAssertEqual(preview.raw, "")
    }

    func testBinaryByZeroByteOrBadUTF8() {
        XCTAssertEqual(BodyPreview.make(data: Data([0x41, 0x00, 0x42]), contentType: "text/plain").kind, .binary)
        XCTAssertEqual(BodyPreview.make(data: Data([0xFF, 0xFE, 0xFD]), contentType: nil).kind, .binary)
    }

    func testSVGIsText() {
        let preview = BodyPreview.make(data: Data("<svg/>".utf8), contentType: "image/svg+xml; charset=utf-8")
        XCTAssertEqual(preview.kind, .text)
    }

    func testLongBodiesAreCutForDisplay() {
        let lines = (0..<5_000).map { "line \($0)" }.joined(separator: "\n")
        let preview = BodyPreview.make(data: Data(lines.utf8), contentType: "text/plain")
        XCTAssertTrue(preview.isTruncated)
        XCTAssertEqual(preview.raw.split(separator: "\n", omittingEmptySubsequences: false).count, BodyPreview.maxDisplayLines)
        XCTAssertEqual(BodyPreview.fullText(of: Data(lines.utf8)), lines, "Copy still gets the whole body")
    }

    func testLongSingleLineIsCutByCharacters() {
        let text = String(repeating: "a", count: BodyPreview.maxDisplayCharacters + 10)
        let preview = BodyPreview.make(data: Data(text.utf8), contentType: nil)
        XCTAssertTrue(preview.isTruncated)
        XCTAssertLessThanOrEqual(preview.raw.count, BodyPreview.maxDisplayCharacters)
    }

    func testBodyAtTheLimitIsNotCut() {
        let text = String(repeating: "a", count: BodyPreview.maxDisplayCharacters)
        let preview = BodyPreview.make(data: Data(text.utf8), contentType: nil)
        XCTAssertFalse(preview.isTruncated)
        XCTAssertEqual(preview.raw.count, text.count)
    }

    func testVeryLargeJSONIsShownAsText() {
        let item = #"{"k":"0123456789012345678901234567890123456789"},"#
        let count = BodyPreview.maxJSONBytes / item.utf8.count + 10
        let text = "[" + String(repeating: item, count: count) + "1]"
        let preview = BodyPreview.make(data: Data(text.utf8), contentType: "application/json")
        XCTAssertEqual(preview.kind, .text)
        XCTAssertTrue(preview.isTruncated)
    }

    func testMediaTypeDropsParameters() {
        XCTAssertEqual(BodyPreview.make(data: Data("x".utf8), contentType: "text/html; charset=utf-8").mediaType, "text/html")
        XCTAssertEqual(BodyPreview.make(data: Data("x".utf8), contentType: "text/plain").mediaType, "text/plain")
        XCTAssertNil(BodyPreview.make(data: Data("x".utf8), contentType: nil).mediaType)
        XCTAssertNil(BodyPreview.make(data: Data("x".utf8), contentType: " ; q=1").mediaType)
    }

    func testFullTextOfBinaryOrEmpty() {
        XCTAssertNil(BodyPreview.fullText(of: nil))
        XCTAssertNil(BodyPreview.fullText(of: Data([0xFF, 0xFE])))
    }
}

final class InspectorStateTests: XCTestCase {

    func testCollapseStateRoundTrip() {
        var state = InspectorCollapseState()
        state.toggle(.responseBody)
        state.toggle(.requestHeaders)
        XCTAssertEqual(state.stored, "requestHeaders,responseBody")
        let restored = InspectorCollapseState(stored: state.stored)
        XCTAssertTrue(restored.isCollapsed(.responseBody))
        XCTAssertTrue(restored.isCollapsed(.requestHeaders))
        XCTAssertFalse(restored.isCollapsed(.general))
    }

    func testToggleTwiceOpensAgain() {
        var state = InspectorCollapseState()
        state.toggle(.general)
        state.toggle(.general)
        XCTAssertFalse(state.isCollapsed(.general))
        XCTAssertEqual(state.stored, "")
    }

    func testUnknownOrEmptyNamesAreIgnored() {
        let state = InspectorCollapseState(stored: "old,,general, responseBody")
        XCTAssertTrue(state.isCollapsed(.general))
        XCTAssertEqual(InspectorCollapseState(stored: "").stored, "")
    }

    func testBodyModeDefaultsToPretty() {
        XCTAssertEqual(BodyDisplayMode(stored: "raw"), .raw)
        XCTAssertEqual(BodyDisplayMode(stored: ""), .pretty)
        XCTAssertEqual(BodyDisplayMode(stored: "weird"), .pretty)
    }

    func testSelectionPolicy() {
        XCTAssertTrue(InspectorSelectionPolicy.keepsSelection(isInList: true, matchesFilters: false, totalCount: 10))
        XCTAssertTrue(InspectorSelectionPolicy.keepsSelection(isInList: false, matchesFilters: true, totalCount: 10),
                      "a row on a later page still belongs to the list")
        XCTAssertFalse(InspectorSelectionPolicy.keepsSelection(isInList: false, matchesFilters: false, totalCount: 10))
        XCTAssertFalse(InspectorSelectionPolicy.keepsSelection(isInList: false, matchesFilters: true, totalCount: 0),
                       "everything was cleared")
    }
}
