import Foundation
import Testing
@testable import JiraWrapper

/// The live tests' helpers, over the stub. They decide what is deleted on a real site, so they are checked here, where
/// they can run.
@Suite struct LiveHelperTests {
    let created = CommandResult.output(
        #"{"id":"10007","key":"TEAM-7","self":"https://api.atlassian.com/ex/jira/0f1e2d3c/rest/api/3/issue/10007"}"#
    )
    let deleted = CommandResult.output(#"{"results":[{"id":"TEAM-7","status":"SUCCESS","message":"deleted"}],"totalCount":1,"successCount":1}"#)
    let delete = StubACLI.Call.jira("workitem", "delete", "--key", "TEAM-7", "--yes", "--json")

    /// The live tests over the stub, with TEAM as the scratch project.
    private func live(_ acli: StubACLI) -> LiveTests { LiveTests(jira: acli.jira, project: "TEAM") }

    /// Whether an issue's comment holds these words.
    private static func says(_ words: String) -> @Sendable (Issue) -> Bool {
        { issue in issue.comments.contains { $0.rawValue.contains(words) } }
    }

    // MARK: Making and deleting

    @Test func aWorkItemMadeBeforeAFailureIsDeleted() async {
        let acli = StubACLI()
        acli.answers = [.fixture("project"), created, .fixture("view"), deleted]
        let live = live(acli)
        await #expect(throws: Tracker.Error.timedOut) {
            try await live.deletingAfterwards { made in
                _ = try await live.create(made)
                throw Tracker.Error.timedOut
            }
        }
        #expect(acli.commands.last == delete)
    }

    @Test func aWorkItemCreatedButNotReadIsStillDeleted() async {
        let acli = StubACLI()
        acli.answers = [.fixture("project"), created, .error("unexpected answer"), deleted]
        let live = live(acli)
        await #expect(throws: Tracker.Error.failed("TEAM-7 was created, but could not be read: unexpected answer")) {
            try await live.deletingAfterwards { made in _ = try await live.create(made) }
        }
        #expect(acli.commands.last == delete)
    }

    @Test func aCreateThatMayHaveMadeAWorkItemSaysWhatToLookFor() async {
        let acli = StubACLI()
        acli.answers = [.fixture("project"), .output(#"{"id":"10007"}"#)]
        let live = live(acli)
        await withKnownIssue {
            do {
                try await live.deletingAfterwards { made in _ = try await live.create(made) }
            } catch {}
        } matching: { Self.says("may be left in TEAM: look for the summary \"jira-wrapper live test\"")($0) }
        #expect(!acli.commands.contains { $0.arguments.contains("delete") })
    }

    @Test func aWorkItemOutsideTheProjectIsNeverDeleted() async throws {
        let acli = StubACLI()
        let live = live(acli)
        try await withKnownIssue {
            try await live.deletingAfterwards { made in made.keys.append("OPS-1") }
        } matching: { Self.says("OPS-1 is not in TEAM")($0) }
        #expect(acli.calls.isEmpty)
    }

    @Test func aDeleteWhoseAnswerCantBeReadIsCheckedWithARead() async throws {
        let acli = StubACLI()
        acli.answers = [.output("✓ Work item TEAM-7 deleted\n"), .error("Issue does not exist or you do not have permission to see it.")]
        try await live(acli).deletingAfterwards { made in made.keys.append("TEAM-7") }
        #expect(acli.commands == [delete, .jira("workitem", "view", "TEAM-7", "--fields", JiraWorkItems.fullFields, "--json")])
    }

    @Test func aWorkItemStillThereAfterItsDeleteIsReported() async throws {
        let acli = StubACLI()
        acli.answers = [.output("done\n"), .fixture("view")]
        let live = live(acli)
        try await withKnownIssue {
            try await live.deletingAfterwards { made in made.keys.append("TEAM-7") }
        } matching: { Self.says("TEAM-7 is still there after its delete")($0) }
    }

    // MARK: The other helpers

    @Test func aRefusalMustBeJirasReason() async {
        let live = live(StubACLI())
        let failed = await live.expectRefusal("Updating a comment") { () throws(Tracker.Error) in throw .failed("No such comment") }
        #expect(failed == "Updating a comment: No such comment")
        let notFound = await live.expectRefusal("Deleting a link") { () throws(Tracker.Error) in throw .notFound }
        #expect(notFound == "Deleting a link: not found")
        await withKnownIssue {
            _ = await live.expectRefusal("Deleting an attachment") { () throws(Tracker.Error) in throw .needsTerminal }
        } matching: { Self.says("may not work at all")($0) }
        await withKnownIssue {
            _ = await live.expectRefusal("Starring a filter") {}
        } matching: { Self.says("should have refused it")($0) }
    }

    /// The package can't write a mention, so the live tests send the document themselves.
    @Test func aMentionIsSentAsADocument() async throws {
        let acli = StubACLI()
        try await live(acli).mention("abc", on: "TEAM-7")
        #expect(acli.commands == [.jira(
            "workitem", "comment", "create", "--key", "TEAM-7", "--body",
            #"{"content":[{"content":[{"attrs":{"id":"abc"},"type":"mention"}],"type":"paragraph"}],"type":"doc","version":1}"#,
            "--json"
        )])
    }

    @Test func aProjectWithTaskGetsTask() async {
        let acli = StubACLI()
        acli.answers = [.fixture("project")]
        #expect(await live(acli).workItemType() == "Task")
    }

    @Test func aProjectWithoutTaskGetsItsFirstType() async {
        let acli = StubACLI()
        acli.answer = { .output(#"{"issueTypes":[{"name":"Story"},{"name":"Bug"}]}"#) }
        #expect(await live(acli).workItemType() == "Story")
    }

    /// Check 19 doubts `issueTypes`: when the types can't be read, the other live tests still run, with "Task".
    @Test func aProjectWhoseTypesCantBeReadGetsTask() async {
        let acli = StubACLI()
        acli.answer = { .output(#"{"key":"TEAM"}"#) }
        #expect(await live(acli).workItemType() == "Task")
    }
}
