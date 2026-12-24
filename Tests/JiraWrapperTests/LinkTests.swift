import Foundation
import Testing
@testable import JiraWrapper

@Suite struct LinkTests {
    let blocks = Tracker.LinkType(id: "10000", name: "Blocks", outward: "blocks", inward: "is blocked by")
    let relates = Tracker.LinkType(id: "10003", name: "Relates", outward: "relates to", inward: "relates to")
    let badKey = Tracker.WorkItemKey(project: "-TEAM", number: 7)

    @Test func listReadsBothDirections() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("view-links")]
        #expect(try await acli.jira.links.list(on: "TEAM-7") == [
            Tracker.Link(id: "90002", type: blocks, direction: .inward, other: "TEAM-6"),
            Tracker.Link(id: "90003", type: relates, direction: .outward, other: "TEAM-5"),
        ])
        #expect(acli.calls == [.jira("workitem", "view", "TEAM-7", "--fields", "issuelinks", "--json")])  // No URL, no site.
    }

    @Test(arguments: [
        #"{"id":"90004","type":{"id":"10000","name":"Blocks","inward":"is blocked by","outward":"blocks"}}"#,
        #"{"id":"90004","type":{"id":"10000","name":"Blocks","inward":"is blocked by","outward":"blocks"},"inwardIssue":{"key":"TEAM-1"},"outwardIssue":{"key":"TEAM-2"}}"#,
        #"{"id":"90004","type":{"id":"10000","name":"Blocks","inward":"is blocked by","outward":"blocks"},"inwardIssue":{"key":"nonsense"}}"#,
    ])
    func aLinkWithoutTheOtherWorkItemCannotBeRead(link: String) async {
        let acli = StubACLI()
        let answer = #"{"key":"TEAM-7","fields":{"issuelinks":["# + link + "]}}"
        acli.answer = { .output(answer) }
        await #expect(throws: Tracker.Error.failed("Jira sent an answer this app cannot read")) {
            try await acli.jira.links.list(on: "TEAM-7")
        }
    }

    @Test func anAnswerWithoutLinksCannotBeRead() async {
        let acli = StubACLI()
        acli.answer = { .output(#"{"key":"TEAM-7","fields":{}}"#) }
        await #expect(throws: Tracker.Error.failed("Jira sent an answer this app cannot read")) {
            try await acli.jira.links.list(on: "TEAM-7")
        }
    }

    @Test func createPutsFromAfterIn() async throws {
        let acli = StubACLI()
        try await acli.jira.links.create(from: "TEAM-7", to: "TEAM-9", type: "Blocks")
        #expect(acli.commands == [.jira("workitem", "link", "create", "--in", "TEAM-7", "--out", "TEAM-9", "--type", "Blocks", "--yes")])
    }

    @Test(arguments: ["create", "delete"])
    func aRefusedLinkThrowsACLIsWords(change: String) async {
        let acli = StubACLI()
        acli.answer = { .output("✗ Failure: These work items can't be linked\n") }
        let links = acli.jira.links
        await #expect(throws: Tracker.Error.failed("These work items can't be linked")) {
            if change == "create" {
                try await links.create(from: "TEAM-7", to: "TEAM-9", type: "Blocks")
            } else {
                try await links.delete("90002")
            }
        }
    }

    @Test func deleteRemovesTheLink() async throws {
        let acli = StubACLI()
        try await acli.jira.links.delete("90002")
        #expect(acli.commands == [.jira("workitem", "link", "delete", "--id", "90002", "--yes")])
    }

    @Test func anIDInAnotherFormRunsNothing() async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.links.delete("1,2") }
        #expect(acli.calls.isEmpty)
    }

    @Test func keysInAnotherFormRunNothing() async {
        let acli = StubACLI()
        let links = acli.jira.links
        let key = badKey
        await #expect(throws: Tracker.Error.notFound) { try await links.list(on: key) }
        await #expect(throws: Tracker.Error.notFound) { try await links.create(from: key, to: "TEAM-9", type: "Blocks") }
        await #expect(throws: Tracker.Error.notFound) { try await links.create(from: "TEAM-7", to: key, type: "Blocks") }
        #expect(acli.calls.isEmpty)
    }

    @Test func typesAreTheNames() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("link-types")]
        #expect(try await acli.jira.links.types() == ["Blocks", "Cloners", "Duplicate", "Relates"])
        #expect(acli.calls == [.jira("workitem", "link", "type", "--json")])
    }
}
