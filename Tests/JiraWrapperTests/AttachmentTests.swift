import Foundation
import Testing
@testable import JiraWrapper

@Suite struct AttachmentTests {
    /// The attachments in Fixtures/view-attachments.json, with their addresses on the site, not on the internal host.
    let attachments = [
        Tracker.Attachment(
            id: "10010", fileName: "screenshot.png", size: 48213, mediaType: "image/png",
            author: Tracker.User(id: "5b10ac8d82e05b22cc7d4ef5", name: "Ben Ortiz", email: "ben@example.com"),
            createdAt: Date(timeIntervalSince1970: 1_796_464_800),
            url: URL(string: "https://mysite.atlassian.net/rest/api/3/attachment/content/10010")!
        ),
        Tracker.Attachment(
            id: "10011", fileName: "notes.txt", size: 12, mediaType: nil, author: nil, createdAt: Date(timeIntervalSince1970: 1_796_549_400.5),
            url: URL(string: "https://mysite.atlassian.net/rest/api/3/attachment/content/10011")!
        ),
    ]

    @Test func listReadsEveryAttachmentWithItsAddressOnTheSite() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("view-attachments")]
        #expect(try await acli.jira.attachments.list(on: "TEAM-7") == attachments)
        #expect(acli.commands == [.jira("workitem", "view", "TEAM-7", "--fields", "attachment", "--json")])
        #expect(acli.calls.filter { $0 == .jira("auth", "status") }.count == 1)
    }

    @Test func anAnswerWithoutAttachmentsCannotBeRead() async {
        let acli = StubACLI()
        acli.answer = { .output(#"{"key":"TEAM-7","fields":{}}"#) }
        await #expect(throws: Tracker.Error.failed("Jira sent an answer this app cannot read")) {
            try await acli.jira.attachments.list(on: "TEAM-7")
        }
    }

    @Test func aKeyInAnotherFormRunsNothing() async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) {
            try await acli.jira.attachments.list(on: Tracker.WorkItemKey(project: "-TEAM", number: 7))
        }
        #expect(acli.calls.isEmpty)
    }

    @Test func deleteRemovesTheAttachment() async throws {
        let acli = StubACLI()
        try await acli.jira.attachments.delete("10010")
        #expect(acli.commands == [.jira("workitem", "attachment", "delete", "--id", "10010")])
    }

    @Test func anIDInAnotherFormRunsNothing() async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.attachments.delete("1,2") }
        #expect(acli.calls.isEmpty)
    }

    @Test func aRefusedDeleteThrowsACLIsWords() async {
        let acli = StubACLI()
        acli.answer = { .output("✗ Failure: You can't delete this attachment\n") }
        await #expect(throws: Tracker.Error.failed("You can't delete this attachment")) {
            try await acli.jira.attachments.delete("10010")
        }
    }
}
