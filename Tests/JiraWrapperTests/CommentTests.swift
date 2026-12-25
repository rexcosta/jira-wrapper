import Foundation
import Testing
@testable import JiraWrapper

@Suite struct CommentTests {
    let view = StubACLI.Call.jira("workitem", "view", "TEAM-7", "--fields", "comment", "--json")
    let done = CommandResult.output(#"{"results":[{"id":"TEAM-7","status":"SUCCESS","message":"done"}],"totalCount":1,"successCount":1}"#)
    let badKey = Tracker.WorkItemKey(project: "-TEAM", number: 7)

    /// The comments in Fixtures/view-comments.json.
    let comments = [
        Tracker.Comment(
            id: "20001", workItem: "TEAM-7", author: Tracker.User(id: "5b10ac8d82e05b22cc7d4ef5", name: "Ben Ortiz", email: "ben@example.com"),
            body: "Reproduced on staging.\n\nLogs attached.", createdAt: Date(timeIntervalSince1970: 1_796_117_400),
            updatedAt: Date(timeIntervalSince1970: 1_796_117_400)
        ),
        Tracker.Comment(
            id: "20002", workItem: "TEAM-7", author: nil, body: "Fixed in @Ann Lee",
            mentions: ["712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60"], createdAt: Date(timeIntervalSince1970: 1_796_216_710.25),
            updatedAt: Date(timeIntervalSince1970: 1_796_281_200)
        ),
        Tracker.Comment(
            id: "20003", workItem: "TEAM-7",
            author: Tracker.User(id: "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60", name: "Ann Lee", email: nil), body: "Line one\nLine two",
            createdAt: Date(timeIntervalSince1970: 1_796_424_300), updatedAt: Date(timeIntervalSince1970: 1_796_424_300)
        ),
    ]

    /// The path after `--body-adf` in the last command the stub got.
    private static func bodyFile(of acli: StubACLI) -> String? {
        guard let arguments = acli.commands.last?.arguments, let flag = arguments.firstIndex(of: "--body-adf"),
            flag + 1 < arguments.count
        else { return nil }
        return arguments[flag + 1]
    }

    // MARK: Reading

    @Test func listReadsEveryCommentOldestFirst() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("view-comments")]
        #expect(try await acli.jira.comments.list(on: "TEAM-7") == comments)
        #expect(acli.calls == [view])  // A comment has no URL: no `auth status`.
    }

    @Test func theLimitKeepsTheNewestComments() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("view-comments")]
        #expect(try await acli.jira.comments.list(on: "TEAM-7", limit: 2) == Array(comments.suffix(2)))
    }

    @Test(arguments: [0, -1])
    func aLimitOfZeroOrLessRunsNothing(limit: Int) async throws {
        let acli = StubACLI()
        #expect(try await acli.jira.comments.list(on: "TEAM-7", limit: limit).isEmpty)
        #expect(acli.calls.isEmpty)
    }

    /// `view` may hold only part of a busy work item's comments. Fewer than the limit asks for is an error, not a short list.
    @Test func aPartOfTheCommentsIsAnError() async {
        let acli = StubACLI()
        acli.answer = { .output(Self.newest3Of250Comments) }
        await #expect(throws: Tracker.Error.failed("Jira gave only 3 of the 250 comments on TEAM-7")) {
            try await acli.jira.comments.list(on: "TEAM-7")
        }
    }

    @Test func aLimitAboveWhatJiraSentIsAnError() async {
        let acli = StubACLI()
        acli.answer = { .output(Self.newest3Of250Comments) }
        await #expect(throws: Tracker.Error.failed("Jira gave only 3 of the 250 comments on TEAM-7")) {
            try await acli.jira.comments.list(on: "TEAM-7", limit: 4)
        }
    }

    @Test(arguments: [(2, ["20249", "20250"]), (3, ["20248", "20249", "20250"])])
    func aPartOfTheCommentsIsEnoughForItsOwnNumber(limit: Int, ids: [String]) async throws {
        let acli = StubACLI()
        acli.answer = { .output(Self.newest3Of250Comments) }
        #expect(try await acli.jira.comments.list(on: "TEAM-7", limit: limit).map(\.id) == ids)
    }

    /// A work item with 250 comments, of which `view` holds the newest three, the oldest of them first.
    private static let newest3Of250Comments: String = {
        let comments = (20248...20250).map { id in
            #"{"id":"\#(id)","body":"Hi","created":"2026-12-01T09:30:00.000+0000","updated":"2026-12-01T09:30:00.000+0000"}"#
        }
        return #"{"key":"TEAM-7","fields":{"comment":{"comments":[\#(comments.joined(separator: ","))],"maxResults":3,"total":250,"startAt":0}}}"#
    }()

    /// The answer of `view` with one comment, whose `body` field is this JSON. Without it, the comment has no body.
    private static func oneComment(body: String?) -> String {
        let field = body.map { #""body":\#($0),"# } ?? ""
        return #"{"key":"TEAM-7","fields":{"comment":{"comments":[{"id":"20001",\#(field)"created":"2026-12-01T09:30:00.000+0000","updated":"2026-12-01T09:30:00.000+0000"}],"maxResults":1,"total":1,"startAt":0}}}"#
    }

    @Test func aPersonMentionedTwiceCountsOnce() async throws {
        let acli = StubACLI()
        func mention(_ id: String) -> String { #"{"type":"mention","attrs":{"id":"\#(id)"}}"# }
        let people = ["5b10ac8d82e05b22cc7d4ef5", "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60", "5b10ac8d82e05b22cc7d4ef5"]
        let paragraph = #"{"type":"paragraph","content":[\#(people.map(mention).joined(separator: ","))]}"#
        acli.answers = [.output(Self.oneComment(body: #"{"type":"doc","version":1,"content":[\#(paragraph)]}"#))]
        #expect(try await acli.jira.comments.list(on: "TEAM-7").map(\.mentions)
            == [["5b10ac8d82e05b22cc7d4ef5", "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60"]])
    }

    @Test func aPlainTextBodyKeepsItsMentions() async throws {
        let acli = StubACLI()
        let body = "Ask [~accountid:5b10ac8d82e05b22cc7d4ef5] or [~accountid:712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60], not [~accountid:5b10ac8d82e05b22cc7d4ef5]"
        acli.answers = [.output(Self.oneComment(body: #""\#(body)""#))]
        let comment = try #require(try await acli.jira.comments.list(on: "TEAM-7").first)
        #expect(comment.body == body)
        #expect(comment.mentions == ["5b10ac8d82e05b22cc7d4ef5", "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60"])
    }

    @Test(arguments: [nil, "null"])
    func aCommentWithoutABodyMentionsNoOne(body: String?) async throws {
        let acli = StubACLI()
        acli.answers = [.output(Self.oneComment(body: body))]
        let comment = try #require(try await acli.jira.comments.list(on: "TEAM-7").first)
        #expect(comment.body == "")
        #expect(comment.mentions.isEmpty)
    }

    @Test func anAnswerWithoutCommentsCannotBeRead() async {
        let acli = StubACLI()
        acli.answer = { .output(#"{"key":"TEAM-7","fields":{}}"#) }
        await #expect(throws: Tracker.Error.failed("Jira sent an answer this app cannot read")) {
            try await acli.jira.comments.list(on: "TEAM-7")
        }
    }

    @Test func aKeyInAnotherFormRunsNothing() async {
        let acli = StubACLI()
        let comments = acli.jira.comments
        let key = badKey
        await #expect(throws: Tracker.Error.notFound) { try await comments.list(on: key) }
        await #expect(throws: Tracker.Error.notFound) { try await comments.add(to: key, body: "Hi") }
        await #expect(throws: Tracker.Error.notFound) { try await comments.update("20001", on: key, body: "Hi") }
        await #expect(throws: Tracker.Error.notFound) { try await comments.delete("20001", on: key) }
        #expect(acli.calls.isEmpty)
    }

    // MARK: Adding

    @Test func addSendsTheBodyAsADocument() async throws {
        let acli = StubACLI()
        acli.answers = [done]
        try await acli.jira.comments.add(to: "TEAM-7", body: "Looks good\nShip it")
        #expect(acli.commands == [.jira(
            "workitem", "comment", "create", "--key", "TEAM-7", "--body",
            #"{"content":[{"content":[{"text":"Looks good","type":"text"},{"type":"hardBreak"},{"text":"Ship it","type":"text"}],"type":"paragraph"}],"type":"doc","version":1}"#,
            "--json"
        )])
    }

    @Test func addAcceptsTheNewCommentAsTheAnswer() async throws {
        let acli = StubACLI()
        acli.answers = [.output(#"{"id":"20004","body":{"content":[],"type":"doc","version":1},"created":"2026-12-05T10:00:00.000+0000"}"#)]
        try await acli.jira.comments.add(to: "TEAM-7", body: "Looks good")
    }

    @Test func anAddThatJiraRefusedThrowsItsWords() async {
        let acli = StubACLI()
        acli.answers = [.output(#"{"results":[{"id":"TEAM-7","status":"FAILURE","message":"Comment body can not be empty!"}],"totalCount":1,"successCount":0}"#)]
        await #expect(throws: Tracker.Error.failed("Comment body can not be empty!")) {
            try await acli.jira.comments.add(to: "TEAM-7", body: "")
        }
    }

    @Test(arguments: ["{}", "ok\n", #"{"id":""}"#])
    func anAddWhoseAnswerCannotBeReadMayNotHaveBeenMade(answer: String) async {
        let acli = StubACLI()
        acli.answers = [.output(answer)]
        await #expect(throws: Tracker.Error.failed("Jira's answer could not be read, so the change may not have been made")) {
            try await acli.jira.comments.add(to: "TEAM-7", body: "Looks good")
        }
    }

    // MARK: Changing

    @Test func updateSendsTheBodyInAFileOnlyThePersonCanRead() async throws {
        let acli = StubACLI()
        acli.answer = { [acli] in
            let path = try #require(Self.bodyFile(of: acli))
            #expect(try String(contentsOfFile: path, encoding: .utf8)
                == #"{"content":[{"content":[{"text":"Fixed","type":"text"}],"type":"paragraph"}],"type":"doc","version":1}"#)
            #expect(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int == 0o600)
            #expect(URL(fileURLWithPath: path).deletingLastPathComponent().path(percentEncoded: false)
                == FileManager.default.temporaryDirectory.path(percentEncoded: false))
            return .output("✓ Comment 20001 updated\n")
        }
        try await acli.jira.comments.update("20001", on: "TEAM-7", body: "Fixed")

        let path = try #require(Self.bodyFile(of: acli))
        #expect(acli.commands == [.jira("workitem", "comment", "update", "--key", "TEAM-7", "--id", "20001", "--body-adf", path)])
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test func theFileIsRemovedWhenTheUpdateFails() async throws {
        let acli = StubACLI()
        acli.answer = { .error("Comment not found") }
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.comments.update("20001", on: "TEAM-7", body: "Fixed") }
        #expect(!FileManager.default.fileExists(atPath: try #require(Self.bodyFile(of: acli))))
    }

    @Test func theFileIsRemovedWhenTheUpdateIsCancelled() async throws {
        let acli = StubACLI()
        acli.answer = { throw CancellationError() }
        await #expect(throws: Tracker.Error.cancelled) { try await acli.jira.comments.update("20001", on: "TEAM-7", body: "Fixed") }
        #expect(!FileManager.default.fileExists(atPath: try #require(Self.bodyFile(of: acli))))
    }

    @Test(arguments: ["update", "delete"])
    func aChangeThatACLIRefusedThrowsItsWords(change: String) async {
        let acli = StubACLI()
        acli.answer = { .output("✗ Failure: You can't edit this comment\n") }
        let comments = acli.jira.comments
        await #expect(throws: Tracker.Error.failed("You can't edit this comment")) {
            if change == "update" {
                try await comments.update("20001", on: "TEAM-7", body: "Fixed")
            } else {
                try await comments.delete("20001", on: "TEAM-7")
            }
        }
    }

    @Test func deleteRemovesTheComment() async throws {
        let acli = StubACLI()
        try await acli.jira.comments.delete("20001", on: "TEAM-7")
        #expect(acli.commands == [.jira("workitem", "comment", "delete", "--key", "TEAM-7", "--id", "20001")])
    }

    @Test func anIDInAnotherFormRunsNothing() async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.comments.update("1,2", on: "TEAM-7", body: "Fixed") }
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.comments.delete("1,2", on: "TEAM-7") }
        #expect(acli.calls.isEmpty)
    }

    @Test func aVagueChangeIsNotTriedAgain() async {
        let acli = StubACLI()
        acli.answer = { .error("command execution failed") }
        await #expect(throws: Tracker.Error.failed("command execution failed")) {
            try await acli.jira.comments.delete("20001", on: "TEAM-7")
        }
        #expect(acli.commands.count == 1)
        #expect(acli.calls.contains(.jira("auth", "status")))
    }
}
