import Foundation
import Testing
@testable import JiraWrapper

/// acli prints one JSON document per page, back to back, for its paged lists.
@Suite struct PagesTests {
    private func documents(_ text: String) -> [String] {
        JiraCLI.documents(in: Data(text.utf8)).map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func oneDocumentIsOneDocument() {
        #expect(documents(#"{"a":1}"#) == [#"{"a":1}"#])
    }

    @Test(arguments: [("{\"values\":[1]}\n{\"values\":[2]}", 2), (#"{"a":1}{"b":2}"#, 2), ("[1]\n[2]\n[3]", 3)])
    func pagesBackToBackAreSplit(text: String, count: Int) {
        #expect(documents(text).count == count)
    }

    @Test func bracesInStringsDoNotEndADocument() {
        #expect(documents(#"{"s":"} ] \" {"}{"t":1}"#) == [#"{"s":"} ] \" {"}"#, #"{"t":1}"#])
    }

    @Test func aNoticeBeforeTheJSONIsSkipped() {
        #expect(documents("Try twg\n[1]") == ["[1]"])
    }

    @Test(arguments: ["", "\n \n"])
    func nothingIsNoDocuments(text: String) {
        #expect(documents(text).isEmpty)
    }

    @Test func textAfterTheJSONIsADocumentOfItsOwn() {
        #expect(documents("[1]\ndone\n") == ["[1]", "done"])
    }

    @Test func itemsReadsArraysAndEnvelopes() throws {
        #expect(try JiraCLI.items(Int.self, under: "values", in: Data("{\"values\":[1,2]}\n[3]".utf8)) == [1, 2, 3])
    }

    @Test func anEnvelopeWithoutItsListCannotBeRead() {
        #expect(throws: DecodingError.self) { try JiraCLI.items(Int.self, under: "values", in: Data(#"{"total":0}"#.utf8)) }
        #expect(throws: DecodingError.self) { try JiraCLI.items(Int.self, under: nil, in: Data(#"{"values":[1]}"#.utf8)) }
    }
}
