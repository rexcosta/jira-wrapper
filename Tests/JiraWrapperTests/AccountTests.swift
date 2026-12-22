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
}
