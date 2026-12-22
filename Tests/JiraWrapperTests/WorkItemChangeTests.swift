import Foundation
import Testing
@testable import JiraWrapper

@Suite struct WorkItemChangeTests {
    let view = StubACLI.Call.jira("workitem", "view", "TEAM-7", "--fields", JiraWorkItems.fullFields, "--json")
    let created = CommandResult.output(
        #"{"id":"10007","key":"TEAM-7","self":"https://api.atlassian.com/ex/jira/0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b/rest/api/3/issue/10007"}"#
    )
    let done = CommandResult.output(#"{"results":[{"id":"TEAM-7","status":"SUCCESS","message":"done"}],"totalCount":1,"successCount":1}"#)

    // MARK: Creating

    @Test func createMakesTheWorkItemAndReadsItBack() async throws {
        let acli = StubACLI()
        acli.answers = [created, .fixture("view")]
        let item = try await acli.jira.workItems.create(
            in: "TEAM", type: "Bug", summary: "Crash when saving a draft", description: "Steps:\nOpen a draft", assignee: .me,
            labels: ["crash", "drafts"], parent: "TEAM-1"
        )
        #expect(item == .team7)
        #expect(acli.commands == [
            .jira("workitem", "create", "--project", "TEAM", "--type", "Bug", "--summary", "Crash when saving a draft",
                  "--description", #"{"content":[{"content":[{"text":"Steps:","type":"text"},{"type":"hardBreak"},{"text":"Open a draft","type":"text"}],"type":"paragraph"}],"type":"doc","version":1}"#,
                  "--assignee", "@me", "--label", "crash,drafts", "--parent", "TEAM-1", "--json"),
            view,
        ])
    }

    @Test func theShortCreateSendsOnlyTheSummary() async throws {
        let acli = StubACLI()
        acli.answers = [created, .fixture("view")]
        _ = try await acli.jira.workItems.create(in: "TEAM", type: "Task", summary: "Write it")
        #expect(acli.commands.first == .jira("workitem", "create", "--project", "TEAM", "--type", "Task", "--summary", "Write it", "--json"))
    }

    @Test func createForNobodyRemovesTheProjectsDefaultAssignee() async throws {
        let acli = StubACLI()
        acli.answers = [created, done, .fixture("view")]
        _ = try await acli.jira.workItems.create(
            in: "TEAM", type: "Bug", summary: "Crash", description: nil, assignee: .nobody, labels: [], parent: nil
        )
        #expect(acli.commands == [
            .jira("workitem", "create", "--project", "TEAM", "--type", "Bug", "--summary", "Crash", "--json"),
            .jira("workitem", "assign", "--key", "TEAM-7", "--remove-assignee", "--yes", "--json"),
            view,
        ])
    }

    @Test func aWorkItemThatWasCreatedButNotReadNamesItsKey() async {
        let acli = StubACLI()
        acli.answers = [created]
        acli.answer = { throw CommandError.timedOut }
        await #expect(throws: Tracker.Error.failed("TEAM-7 was created, but could not be read: The server took too long to answer")) {
            try await acli.jira.workItems.create(in: "TEAM", type: "Bug", summary: "Crash")
        }
    }

    @Test func aCancelAfterTheWorkItemWasCreatedStillNamesIt() async {
        let acli = StubACLI()
        acli.answers = [created]
        acli.answer = { throw CancellationError() }
        await #expect(throws: Tracker.Error.failed("TEAM-7 was created, but could not be read: Cancelled")) {
            try await acli.jira.workItems.create(in: "TEAM", type: "Bug", summary: "Crash")
        }
    }

    @Test func aCreateWhoseAnswerCannotBeReadSaysAWorkItemMayExist() async {
        let acli = StubACLI()
        acli.answers = [.output(#"{"id":"10007","self":"https://api.atlassian.com/ex/jira/0f1e2d3c/rest/api/3/issue/10007"}"#)]
        let warning = "A work item was probably created in TEAM, but Jira's answer could not be read: look for it before you create it again"
        await #expect(throws: Tracker.Error.failed(warning)) {
            try await acli.jira.workItems.create(in: "TEAM", type: "Bug", summary: "Crash")
        }
        #expect(acli.commands.count == 1)
    }

    @Test func aRefusedCreateReadsNothingBack() async {
        let acli = StubACLI()
        acli.answer = {
            .output(#"{"results":[{"status":"FAILURE","message":"Field 'reporter' is required."}],"totalCount":1,"successCount":0}"#)
        }
        await #expect(throws: Tracker.Error.failed("Field 'reporter' is required.")) {
            try await acli.jira.workItems.create(in: "TEAM", type: "Bug", summary: "Crash")
        }
        #expect(acli.commands.count == 1)
    }

    @Test func aCreateIsNeverTriedAgain() async {
        let acli = StubACLI()
        acli.answer = { .error("command execution failed") }
        await #expect(throws: Tracker.Error.failed("command execution failed")) {
            try await acli.jira.workItems.create(in: "TEAM", type: "Bug", summary: "Crash")
        }
        #expect(acli.commands.count == 1)
    }

    @Test func anAssigneeThatCouldNotBeRemovedNamesTheNewWorkItem() async {
        let acli = StubACLI()
        let refused = CommandResult.output(
            #"{"results":[{"id":"TEAM-7","status":"FAILURE","message":"You do not have permission to assign work items."}],"totalCount":1,"successCount":0}"#
        )
        acli.answers = [created, refused]
        let words = "TEAM-7 was created, but its assignee could not be removed: You do not have permission to assign work items."
        await #expect(throws: Tracker.Error.failed(words)) {
            try await acli.jira.workItems.create(
                in: "TEAM", type: "Bug", summary: "Crash", description: nil, assignee: .nobody, labels: [], parent: nil
            )
        }
        #expect(acli.commands.count == 2)
    }

    // MARK: Updating

    @Test func updateChangesOnlyWhatIsGiven() async throws {
        let acli = StubACLI()
        acli.answers = [done, .fixture("view")]
        _ = try await acli.jira.workItems.update("TEAM-7", summary: "Crash on save", description: nil, type: nil, labels: nil)
        #expect(acli.commands == [.jira("workitem", "edit", "--key", "TEAM-7", "--summary", "Crash on save", "--yes", "--json"), view])
    }

    @Test func updateSendsEachFieldItIsGiven() async throws {
        let acli = StubACLI()
        acli.answers = [done, .fixture("view")]
        _ = try await acli.jira.workItems.update("TEAM-7", summary: "S", description: "Line", type: "Task", labels: ["a", "b"])
        #expect(acli.commands.first == .jira(
            "workitem", "edit", "--key", "TEAM-7", "--summary", "S",
            "--description", #"{"content":[{"content":[{"text":"Line","type":"text"}],"type":"paragraph"}],"type":"doc","version":1}"#,
            "--type", "Task", "--labels", "a,b", "--yes", "--json"
        ))
    }

    @Test func anEmptyDescriptionClearsIt() async throws {
        let acli = StubACLI()
        acli.answers = [done, .fixture("view")]
        _ = try await acli.jira.workItems.update("TEAM-7", summary: nil, description: "", type: nil, labels: nil)
        #expect(acli.commands.first == .jira(
            "workitem", "edit", "--key", "TEAM-7", "--description", #"{"content":[],"type":"doc","version":1}"#, "--yes", "--json"
        ))
    }

    @Test func noLabelsRemovesTheLabelsTheWorkItemHas() async throws {
        let acli = StubACLI()
        acli.answers = [.output(#"{"key":"TEAM-7","fields":{"labels":["crash","drafts"]}}"#), done, .fixture("view")]
        _ = try await acli.jira.workItems.update("TEAM-7", summary: nil, description: nil, type: nil, labels: [])
        #expect(acli.commands == [
            .jira("workitem", "view", "TEAM-7", "--fields", "labels", "--json"),
            .jira("workitem", "edit", "--key", "TEAM-7", "--remove-labels", "crash,drafts", "--yes", "--json"),
            view,
        ])
    }

    @Test func noLabelsOnAWorkItemWithoutLabelsOnlyReadsIt() async throws {
        let acli = StubACLI()
        acli.answers = [.output(#"{"key":"TEAM-7","fields":{"labels":[]}}"#), .fixture("view")]
        _ = try await acli.jira.workItems.update("TEAM-7", summary: nil, description: nil, type: nil, labels: [])
        #expect(acli.commands == [.jira("workitem", "view", "TEAM-7", "--fields", "labels", "--json"), view])
    }

    @Test func updateWithNothingToChangeOnlyReadsTheWorkItem() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("view")]
        #expect(try await acli.jira.workItems.update("TEAM-7", summary: nil, description: nil, type: nil, labels: nil) == .team7)
        #expect(acli.commands == [view])
    }

    @Test func aWorkItemThatWasChangedButNotReadSaysSo() async {
        let acli = StubACLI()
        acli.answers = [done]
        acli.answer = { throw CommandError.timedOut }
        await #expect(throws: Tracker.Error.failed("TEAM-7 was changed, but could not be read: The server took too long to answer")) {
            try await acli.jira.workItems.update("TEAM-7", summary: "S", description: nil, type: nil, labels: nil)
        }
    }

    // MARK: Assigning and moving

    @Test(arguments: [
        (Tracker.Assignee.me, ["--assignee", "@me"]), (.projectDefault, ["--assignee", "default"]),
        (.user("ben@example.com"), ["--assignee", "ben@example.com"]), (.nobody, ["--remove-assignee"]),
    ])
    func eachAssigneeGoesAsACLINamesIt(assignee: Tracker.Assignee, flags: [String]) async throws {
        let acli = StubACLI()
        let done = done
        acli.answer = { done }
        try await acli.jira.workItems.assign("TEAM-7", to: assignee)
        #expect(acli.commands == [StubACLI.Call(
            executable: "/bin/acli", arguments: ["jira", "workitem", "assign", "--key", "TEAM-7"] + flags + ["--yes", "--json"], timeout: 30
        )])
    }

    @Test func transitionMovesToTheStatusNamed() async throws {
        let acli = StubACLI()
        acli.answers = [done]
        try await acli.jira.workItems.transition("TEAM-7", to: "In Review")
        #expect(acli.commands == [.jira("workitem", "transition", "--key", "TEAM-7", "--status", "In Review", "--yes", "--json")])
    }

    @Test func aTransitionTheWorkflowRefusesGivesJirasReason() async {
        let acli = StubACLI()
        acli.answer = {
            .output(#"{"results":[{"id":"TEAM-7","status":"FAILURE","message":"No allowed transitions found for given status"}],"totalCount":1,"successCount":0}"#)
        }
        await #expect(throws: Tracker.Error.failed("No allowed transitions found for given status")) {
            try await acli.jira.workItems.transition("TEAM-7", to: "Done")
        }
    }

    @Test func aChangeOnAMissingWorkItemIsNotFound() async {
        let acli = StubACLI()
        acli.answer = {
            .output(#"{"results":[{"id":"TEAM-7","status":"FAILURE","message":"Issue does not exist or you do not have permission to see it."}],"totalCount":1,"successCount":0}"#)
        }
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.workItems.assign("TEAM-7", to: .me) }
    }

    @Test func aChangeIsNeverTriedAgain() async {
        let acli = StubACLI()
        acli.answer = { .error("command execution failed") }
        await #expect(throws: Tracker.Error.failed("command execution failed")) {
            try await acli.jira.workItems.transition("TEAM-7", to: "Done")
        }
        #expect(acli.commands.count == 1)
    }

    @Test func aChangeWhileLoggedOutIsLoggedOut() async {
        let acli = StubACLI()
        acli.answer = { .error("command execution failed") }
        acli.status = { .loggedOut }
        await #expect(throws: Tracker.Error.loggedOut) { try await acli.jira.workItems.transition("TEAM-7", to: "Done") }
    }

    @Test(arguments: [
        "",
        #"{"results":[{"id":"TEAM-7","status":"ERROR","message":"Something went wrong"}]}"#,
        #"{"results":[{"id":"TEAM-7","status":"FAILURE","message":"No allowed transitions found for given status"}],"totalCount":1,"successCount":0}"#
            + "\nYou're using an outdated version 1.3.43-stable. Update to the latest version 1.3.50-stable.\n",
    ])
    func aChangeWithoutAWordOfSuccessIsNotReportedAsDone(output: String) async {
        let acli = StubACLI()
        acli.answer = { .output(output) }
        await #expect(throws: Tracker.Error.failed("Jira's answer could not be read, so the change may not have been made")) {
            try await acli.jira.workItems.transition("TEAM-7", to: "Done")
        }
    }

    @Test func aRefusedUpdateReadsNothingBack() async {
        let acli = StubACLI()
        acli.answer = {
            .output(#"{"results":[{"id":"TEAM-7","status":"FAILURE","message":"Field 'summary' cannot be set."}],"totalCount":1,"successCount":0}"#)
        }
        await #expect(throws: Tracker.Error.failed("Field 'summary' cannot be set.")) {
            try await acli.jira.workItems.update("TEAM-7", summary: "S", description: nil, type: nil, labels: nil)
        }
        #expect(acli.commands == [.jira("workitem", "edit", "--key", "TEAM-7", "--summary", "S", "--yes", "--json")])
    }

    // MARK: What people type

    @Test(arguments: ["a b", "a,b", #"say "hi""#, ""])
    func aLabelACLIWouldSplitIsRefusedBeforeRunning(label: String) async {
        let acli = StubACLI()
        let refused = Tracker.Error.failed("A label can't be empty or have a space, a comma or a double quote")
        await #expect(throws: refused) {
            try await acli.jira.workItems.create(in: "TEAM", type: "Task", summary: "s", description: nil, assignee: nil, labels: [label], parent: nil)
        }
        await #expect(throws: refused) {
            try await acli.jira.workItems.update("TEAM-7", summary: nil, description: nil, type: nil, labels: [label])
        }
        #expect(acli.calls.isEmpty)
    }

    @Test(arguments: ["", "default", "@me", "a,b"])
    func aUserACLIWouldReadAsSomethingElseIsNotFound(user: String) async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.workItems.assign("TEAM-7", to: .user(user)) }
        await #expect(throws: Tracker.Error.notFound) {
            try await acli.jira.workItems.create(in: "TEAM", type: "Task", summary: "s", description: nil, assignee: .user(user), labels: [], parent: nil)
        }
        #expect(acli.calls.isEmpty)
    }

    @Test(arguments: ["TEAM,OPS", "-x", "", "TE AM"])
    func aProjectKeyInAnotherFormIsNotFound(project: String) async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.workItems.create(in: project, type: "Task", summary: "s") }
        #expect(acli.calls.isEmpty)
    }

    @Test func aParentKeyInAnotherFormIsNotFound() async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) {
            try await acli.jira.workItems.create(
                in: "TEAM", type: "Task", summary: "s", description: nil, assignee: nil, labels: [],
                parent: Tracker.WorkItemKey(project: "-x", number: 1)
            )
        }
        #expect(acli.calls.isEmpty)
    }

    @Test func textPeopleTypeGoesAsOneArgument() async throws {
        let acli = StubACLI()
        acli.answers = [created, .fixture("view")]
        let summary = "-v \"quoted\" $HOME\nsecond line"
        _ = try await acli.jira.workItems.create(in: "TEAM", type: "Task", summary: summary)
        #expect(acli.commands.first == .jira("workitem", "create", "--project", "TEAM", "--type", "Task", "--summary", summary, "--json"))
    }

    @Test func textThatLooksLikeJSONStaysText() async throws {
        let acli = StubACLI()
        acli.answers = [done, .fixture("view")]
        _ = try await acli.jira.workItems.update(
            "TEAM-7", summary: nil, description: #"{"type":"doc","version":1,"content":[]}"#, type: nil, labels: nil
        )
        #expect(acli.commands.first == .jira(
            "workitem", "edit", "--key", "TEAM-7",
            "--description", #"{"content":[{"content":[{"text":"{\"type\":\"doc\",\"version\":1,\"content\":[]}","type":"text"}],"type":"paragraph"}],"type":"doc","version":1}"#,
            "--yes", "--json"
        ))
    }
}
