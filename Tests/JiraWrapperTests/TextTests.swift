import Foundation
import Testing
@testable import JiraWrapper

@Suite struct TextTests {
    /// The plain text of an ADF document.
    private func read(_ json: String) throws -> String {
        ADF.text(from: try JSONDecoder().decode(ADF.Node.self, from: Data(json.utf8)))
    }

    /// The account IDs that an ADF document mentions.
    private func mentions(_ json: String) throws -> [String] {
        ADF.mentions(in: try JSONDecoder().decode(ADF.Node.self, from: Data(json.utf8)))
    }

    /// A paragraph with this text, as JSON.
    private func paragraph(_ text: String) -> String {
        #"{"type":"paragraph","content":[{"type":"text","text":"\#(text)"}]}"#
    }

    /// A list item that holds these blocks, as JSON.
    private func item(_ blocks: String...) -> String {
        #"{"type":"listItem","content":[\#(blocks.joined(separator: ","))]}"#
    }

    @Test func paragraphsAreSeparatedByABlankLineAndHardBreaksAreNewLines() throws {
        let json = #"""
            {"type":"doc","version":1,"content":[
              {"type":"paragraph","content":[{"type":"text","text":"One"},{"type":"hardBreak"},{"type":"text","text":"two"}]},
              {"type":"paragraph","content":[{"type":"text","text":"Three"}]}]}
            """#
        #expect(try read(json) == "One\ntwo\n\nThree")
    }

    @Test func listsKeepTheirMarks() throws {
        let nested = #"{"type":"bulletList","content":[\#(item(paragraph("e")))]}"#
        let json = #"""
            {"type":"doc","version":1,"content":[
              {"type":"bulletList","content":[\#(item(paragraph("a"))),\#(item(paragraph("b")))]},
              {"type":"orderedList","attrs":{"order":3},"content":[\#(item(paragraph("c"))),\#(item(paragraph("d"), nested))]}]}
            """#
        #expect(try read(json) == "- a\n- b\n\n3. c\n4. d\n  - e")
    }

    @Test func tableCellsAreJoined() throws {
        func cell(_ type: String, _ text: String) -> String { #"{"type":"\#(type)","content":[\#(paragraph(text))]}"# }
        let json = #"""
            {"type":"doc","version":1,"content":[{"type":"table","content":[
              {"type":"tableRow","content":[\#(cell("tableHeader", "Name")),\#(cell("tableHeader", "Size"))]},
              {"type":"tableRow","content":[\#(cell("tableCell", "a.png")),\#(cell("tableCell", "2 KB"))]}]}]}
            """#
        #expect(try read(json) == "Name | Size\na.png | 2 KB")
    }

    @Test func mentionsEmojiAndLinksShowTheirText() throws {
        let json = #"""
            {"type":"doc","version":1,"content":[{"type":"paragraph","content":[
              {"type":"mention","attrs":{"id":"5b10ac8d82e05b22cc7d4ef5","text":"@Ben Ortiz"}},
              {"type":"text","text":" "},
              {"type":"emoji","attrs":{"shortName":":smile:","text":"😄"}},
              {"type":"text","text":" "},
              {"type":"emoji","attrs":{"shortName":":wave:"}},
              {"type":"text","text":" "},
              {"type":"inlineCard","attrs":{"url":"https://example.com/a"}},
              {"type":"text","text":" "},
              {"type":"text","text":"docs","marks":[{"type":"link","attrs":{"href":"https://example.com/docs"}}]}]}]}
            """#
        #expect(try read(json) == "@Ben Ortiz 😄 :wave: https://example.com/a docs")
    }

    @Test func picturesAreLeftOutAndTextInUnknownNodesIsKept() throws {
        let json = #"""
            {"type":"doc","version":1,"content":[
              \#(paragraph("Before")),
              {"type":"mediaSingle","attrs":{"layout":"center"},"content":[{"type":"media","attrs":{"id":"abc","type":"file","collection":"x"}}]},
              {"type":"futureBlock","content":[\#(paragraph("Inside"))]},
              {"type":"rule"},
              \#(paragraph("After"))]}
            """#
        #expect(try read(json) == "Before\n\nInside\n\nAfter")
    }

    @Test func cardsShowTheirAddress() throws {
        let json = #"""
            {"type":"doc","version":1,"content":[
              {"type":"blockCard","attrs":{"url":"https://example.com/a"}},
              {"type":"embedCard","attrs":{"url":"https://example.com/b","layout":"center"}},
              \#(paragraph("After"))]}
            """#
        #expect(try read(json) == "https://example.com/a\n\nhttps://example.com/b\n\nAfter")
    }

    @Test func quotesPanelsAndExpandsKeepTheirText() throws {
        let json = #"""
            {"type":"doc","version":1,"content":[
              {"type":"blockquote","content":[\#(paragraph("Quoted"))]},
              {"type":"panel","attrs":{"panelType":"info"},"content":[\#(paragraph("Note"))]},
              {"type":"expand","attrs":{"title":"More"},"content":[\#(paragraph("Hidden"))]},
              {"type":"codeBlock","content":[{"type":"text","text":"let a = 1\nlet b = 2"}]}]}
            """#
        #expect(try read(json) == "Quoted\n\nNote\n\nHidden\n\nlet a = 1\nlet b = 2")
    }

    @Test func headingsAndCodeAreBlocksOfText() throws {
        let json = #"""
            {"type":"doc","version":1,"content":[
              {"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"Title"}]},
              {"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let x = 1"}]}]}
            """#
        #expect(try read(json) == "Title\n\nlet x = 1")
    }

    @Test func anAttributeOfAnotherTypeIsIgnored() throws {
        let json = #"""
            {"type":"doc","version":1,"content":[{"type":"paragraph","content":[
              {"type":"mention","attrs":{"id":"x","text":42}},{"type":"text","text":" hi"}]}]}
            """#
        #expect(try read(json) == " hi")
    }

    @Test func mentionsAreReadWhereverTheyAre() throws {
        func paragraph(mentioning attributes: String) -> String {
            #"{"type":"paragraph","content":[{"type":"mention","attrs":\#(attributes)}]}"#
        }
        let list = item(paragraph(mentioning: #"{"id":"712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60"}"#))
        let cell = #"{"type":"tableCell","content":[\#(paragraph(mentioning: #"{"id":"c","text":"@Cy"}"#))]}"#
        let ben = paragraph(mentioning: #"{"id":"5b10ac8d82e05b22cc7d4ef5","text":"@Ben Ortiz"}"#)
        let json = #"""
            {"type":"doc","version":1,"content":[
              \#(ben),
              {"type":"bulletList","content":[\#(list)]},
              {"type":"table","content":[{"type":"tableRow","content":[\#(cell)]}]},
              {"type":"futureBlock","content":[\#(ben)]}]}
            """#
        #expect(try mentions(json) == [
            "5b10ac8d82e05b22cc7d4ef5", "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60", "c", "5b10ac8d82e05b22cc7d4ef5",
        ])
    }

    @Test(arguments: ["{}", #"{"text":"@Ann Lee"}"#, #"{"id":""}"#, #"{"id":42}"#])
    func aMentionWithoutAnIDIsLeftOut(attributes: String) throws {
        let json = #"{"type":"doc","version":1,"content":[{"type":"paragraph","content":[{"type":"mention","attrs":\#(attributes)}]}]}"#
        #expect(try mentions(json).isEmpty)
    }

    @Test func textBecomesAParagraphPerBlockAndAHardBreakPerLine() {
        #expect(ADF.document(for: "One\ntwo\n\nThree") == #"{"content":[{"content":[{"text":"One","type":"text"},{"type":"hardBreak"},{"text":"two","type":"text"}],"type":"paragraph"},{"content":[{"text":"Three","type":"text"}],"type":"paragraph"}],"type":"doc","version":1}"#)
    }

    @Test func noTextIsAnEmptyDocument() {
        #expect(ADF.document(for: "") == #"{"content":[],"type":"doc","version":1}"#)
    }

    @Test func slashesAndQuotesStayAsTheyAre() {
        #expect(ADF.document(for: #"a/b "c""#) == #"{"content":[{"content":[{"text":"a/b \"c\"","type":"text"}],"type":"paragraph"}],"type":"doc","version":1}"#)
    }

    @Test(arguments: [
        "One", "One\ntwo", "One\n\nTwo", "a\n\n\nb", "a\n\n\n\nb", "\nfirst", "last\n", "ends with a blank line\n\n",
        #"{"type":"doc","version":1,"content":[]}"#, "- not a list", "émoji 😄 / slash",
    ])
    func textThatGoesOutComesBackTheSame(text: String) throws {
        #expect(try read(ADF.document(for: text)) == text)
    }
}
