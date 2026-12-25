import Foundation
import Testing
@testable import JiraWrapper

@Suite struct AccountTests {
    @Test func isInstalledLooksForACLI() {
        #expect(StubACLI().jira.account.isInstalled)
        #expect(!Jira(cli: JiraCLI(runner: StubACLI(), locate: { nil })).account.isInstalled)
    }

    @Test func theCurrentLoginIsReadFromAuthStatus() async throws {
        let acli = StubACLI()
        #expect(try await acli.jira.account.currentLogin() == Tracker.Login(site: "mysite.atlassian.net", email: "ann@example.com"))
        #expect(acli.calls == [.jira("auth", "status")])
    }

    @Test(arguments: [(CommandResult.loggedIn, true), (.loggedOut, false)])
    func anAccountIsAuthenticatedUntilACLIHasNoLogin(status: CommandResult, authenticated: Bool) async throws {
        let acli = StubACLI()
        acli.status = { status }
        #expect(try await acli.jira.account.isAuthenticated() == authenticated)
        #expect((try await acli.jira.account.currentLogin() != nil) == authenticated)
    }

    @Test func withoutAnAnswerFromJiraItSaysSo() async {
        let acli = StubACLI()
        acli.status = { .offline }
        await #expect(throws: Tracker.Error.failed("Jira can't be reached")) { try await acli.jira.account.isAuthenticated() }
    }

    @Test func aStatusThatCannotBeReadSaysSo() async {
        let acli = StubACLI()
        acli.status = { .output("✓ Authenticated\n") }
        await #expect(throws: Tracker.Error.failed("Jira sent an answer this app cannot read")) {
            try await acli.jira.account.currentLogin()
        }
    }

    @Test func loggingInGoesThroughTheCLI() async throws {
        let acli = StubACLI()
        try await acli.jira.account.logIn(site: "mysite.atlassian.net")
        #expect(acli.calls == [.jira("auth", "login", "--web", "--site", "mysite.atlassian.net", timeout: 600)])
        await #expect(throws: Tracker.Error.needsTerminal) { try await acli.jira.account.logIn(site: nil) }
    }

    @Test func loggingOutLogsOutTheLoginInUse() async throws {
        let acli = StubACLI()
        try await acli.jira.account.logOut()
        #expect(acli.calls == [.jira("auth", "status"), .jira("auth", "logout")])
    }

    @Test func loggingOutWithoutALoginDoesNothing() async throws {
        let acli = StubACLI()
        acli.status = { .loggedOut }
        try await acli.jira.account.logOut()
        #expect(acli.commands.isEmpty)
    }

    @Test func loggingOutWithoutAnAnswerFromJiraStillLogsOut() async throws {
        let acli = StubACLI()
        acli.status = { .offline }
        try await acli.jira.account.logOut()
        #expect(acli.commands == [.jira("auth", "logout")])
    }

    @Test func switchingNamesTheSiteAndTheEmail() async throws {
        let acli = StubACLI()
        try await acli.jira.account.switchTo(Tracker.Login(site: "other.atlassian.net", email: "ann@example.com"))
        #expect(acli.commands == [.jira("auth", "switch", "--site", "other.atlassian.net", "--email", "ann@example.com")])
    }

    // MARK: The person

    private static let ann = #"{"accountId":"712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60","displayName":"Ann Lee","emailAddress":"ann@example.com"}"#
    private static let ben = #"{"accountId":"5b10ac8d82e05b22cc7d4ef5","displayName":"Ben Ortiz"}"#

    /// The search for one work item whose `field` is the person who is logged in.
    private func search(_ field: String) -> StubACLI.Call {
        .jira("workitem", "search", "--jql", "\(field) = currentUser()", "--fields", "key,summary,\(field)", "--limit", "1", "--json")
    }

    @Test func theCurrentUserIsTheCreatorOfTheirWorkItem() async throws {
        let acli = StubACLI()
        acli.answers = [.output(#"[{"key":"TEAM-7","fields":{"summary":"s","creator":\#(Self.ann)}}]"#)]
        #expect(try await acli.jira.account.currentUser()
            == Tracker.User(id: "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60", name: "Ann Lee", email: "ann@example.com"))
        #expect(acli.calls == [search("creator")])
    }

    /// The work item they are assigned to has a creator too, who is someone else.
    @Test(arguments: [
        "[]", #"[{"key":"TEAM-7","fields":{"summary":"s","creator":null}}]"#,
        #"[{"key":"TEAM-7","fields":{"summary":"s","creator":{"displayName":"Former user"}}}]"#,
    ])
    func withoutACreatedWorkItemTheCurrentUserIsTheAssignee(first: String) async throws {
        let acli = StubACLI()
        acli.answers = [
            .output(first), .output(#"[{"key":"TEAM-9","fields":{"summary":"s","creator":\#(Self.ann),"assignee":\#(Self.ben)}}]"#),
        ]
        #expect(try await acli.jira.account.currentUser() == Tracker.User(id: "5b10ac8d82e05b22cc7d4ef5", name: "Ben Ortiz", email: nil))
        #expect(acli.calls == [search("creator"), search("assignee")])
    }

    @Test func withoutAWorkItemTheCurrentUserIsNotKnown() async throws {
        let acli = StubACLI()
        acli.answer = { .output("[]") }
        #expect(try await acli.jira.account.currentUser() == nil)
        #expect(acli.calls == [search("creator"), search("assignee")])
    }

    /// Jira found a work item of theirs, so nil, which says that there is none, would be wrong.
    @Test(arguments: [
        [#"[{"key":"TEAM-7","fields":{"summary":"s"}}]"#, "[]"], ["[]", #"[{"key":"TEAM-9","fields":{"summary":"s","assignee":null}}]"#],
    ])
    func aWorkItemThatNamesNoOneIsAnError(answers: [String]) async {
        let acli = StubACLI()
        acli.answers = answers.map { .output($0) }
        await #expect(throws: Tracker.Error.failed("Jira sent an answer this app cannot read")) {
            try await acli.jira.account.currentUser()
        }
    }

    /// nil would say that the person has no work items.
    @Test func aLoggedOutAccountIsAnError() async {
        let acli = StubACLI()
        acli.answer = { .loggedOut }
        await #expect(throws: Tracker.Error.loggedOut) { try await acli.jira.account.currentUser() }
        #expect(acli.calls == [search("creator")])
    }
}
