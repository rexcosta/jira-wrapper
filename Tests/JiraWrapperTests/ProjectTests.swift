import Foundation
import Testing
@testable import JiraWrapper

@Suite struct ProjectTests {
    let team = Tracker.Project(key: "TEAM", name: "Team Project", type: "software", url: URL(string: "https://mysite.atlassian.net/browse/TEAM")!)
    let ops = Tracker.Project(key: "OPS", name: "Operations", type: "service_desk", url: URL(string: "https://mysite.atlassian.net/browse/OPS")!)

    @Test func listReadsEveryProjectWithItsAddressOnTheSite() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("projects")]
        #expect(try await acli.jira.projects.list() == [team, ops])
        #expect(acli.commands == [.jira("project", "list", "--limit", "30", "--json")])
        #expect(acli.calls.filter { $0 == .jira("auth", "status") }.count == 1)
    }

    @Test(arguments: [(30, ["--limit", "30"], 30.0), (101, ["--limit", "101"], 120), (Int.max, ["--paginate"], 120)] as [(Int, [String], TimeInterval)])
    func theLimitChoosesTheFlagAndTheTimeLimit(limit: Int, flags: [String], timeout: TimeInterval) async throws {
        let acli = StubACLI()
        acli.answer = { .output("[]") }
        _ = try await acli.jira.projects.list(limit: limit)
        #expect(acli.commands == [StubACLI.Call(executable: "/bin/acli", arguments: ["jira", "project", "list"] + flags + ["--json"], timeout: timeout)])
    }

    @Test(arguments: [0, -1])
    func aLimitOfZeroOrLessRunsNothing(limit: Int) async throws {
        let acli = StubACLI()
        #expect(try await acli.jira.projects.list(limit: limit).isEmpty)
        #expect(acli.calls.isEmpty)
    }

    @Test(arguments: ["[]", ""])
    func anEmptyAnswerIsAnEmptyList(output: String) async throws {
        let acli = StubACLI()
        acli.answer = { .output(output) }
        #expect(try await acli.jira.projects.list().isEmpty)
    }

    @Test func aListReadsEveryPage() async throws {
        let acli = StubACLI()
        let page = String(decoding: fixture("projects"), as: UTF8.self)
        acli.answer = { .output(page + page) }
        #expect(try await acli.jira.projects.list(limit: .max) == [team, ops, team, ops])
    }

    @Test func aListIsCutToTheLimit() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("projects")]
        #expect(try await acli.jira.projects.list(limit: 1) == [team])
    }

    @Test func recentAsksForTheRecentOnes() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("projects")]
        #expect(try await acli.jira.projects.recent() == [team, ops])
        #expect(acli.commands == [.jira("project", "list", "--recent", "--json")])
    }

    @Test func getReadsTheProject() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("project")]
        #expect(try await acli.jira.projects.get("TEAM") == team)
        #expect(acli.commands == [.jira("project", "view", "--key", "TEAM", "--json")])
    }

    @Test(arguments: ["TEAM,OPS", "-T", ""])
    func aProjectKeyInAnotherFormRunsNothing(key: String) async {
        let acli = StubACLI()
        let projects = acli.jira.projects
        await #expect(throws: Tracker.Error.notFound) { try await projects.get(key) }
        await #expect(throws: Tracker.Error.notFound) { try await projects.workItemTypes(in: key) }
        #expect(acli.calls.isEmpty)
    }

    @Test func workItemTypesAreTheNamesInJirasOrder() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("project")]
        #expect(try await acli.jira.projects.workItemTypes(in: "TEAM") == ["Task", "Bug", "Story", "Epic", "Subtask"])
        #expect(acli.calls == [.jira("project", "view", "--key", "TEAM", "--json")])  // No URL, no site.
    }

    @Test func aProjectWithoutItsTypesCannotBeRead() async {
        let acli = StubACLI()
        acli.answer = { .output(#"{"key":"TEAM","name":"Team Project","projectTypeKey":"software"}"#) }
        await #expect(throws: Tracker.Error.failed("Jira sent an answer this app cannot read")) {
            try await acli.jira.projects.workItemTypes(in: "TEAM")
        }
    }
}
