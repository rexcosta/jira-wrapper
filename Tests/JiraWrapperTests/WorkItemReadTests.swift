import Foundation
import Testing
@testable import JiraWrapper

@Suite struct WorkItemReadTests {
    let list = JiraWorkItems.listFields
    let full = JiraWorkItems.fullFields

    /// A list with one work item that has only the fields every item has, and `extra`, as acli prints it.
    private func oneItem(category: String = "new", _ extra: String = "") -> String {
        #"[{"key":"TEAM-1","fields":{"summary":"s","issuetype":{"name":"Task"},"status":{"name":"X","statusCategory":{"key":"\#(category)"}}\#(extra)}}]"#
    }

    @Test func getReadsEveryFieldAndTheDetails() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("view")]
        #expect(try await acli.jira.workItems.get("TEAM-7") == .team7)  // its url comes from the site, not from `self`
        #expect(acli.commands == [.jira("workitem", "view", "TEAM-7", "--fields", full, "--json")])
        #expect(acli.calls.filter { $0 == .jira("auth", "status") }.count == 1)
    }

    @Test func aSearchReadsEveryKindOfWorkItemWithoutDetails() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("search")]
        #expect(try await acli.jira.workItems.search(matching: "project = TEAM") == [.team7InList, .team9])
        #expect(acli.commands == [.jira("workitem", "search", "--jql", "project = TEAM", "--fields", list, "--limit", "30", "--json")])
    }

    @Test(arguments: [
        (30, ["--limit", "30"], 30.0), (100, ["--limit", "100"], 30), (101, ["--limit", "101"], 120), (Int.max, ["--paginate"], 120),
    ] as [(Int, [String], TimeInterval)])
    func theLimitChoosesTheFlagAndTheTimeLimit(limit: Int, flags: [String], timeout: TimeInterval) async throws {
        let acli = StubACLI()
        acli.answer = { .output("[]") }
        _ = try await acli.jira.workItems.search(matching: "project = TEAM", limit: limit)
        #expect(acli.commands == [StubACLI.Call(
            executable: "/bin/acli", arguments: ["jira", "workitem", "search", "--jql", "project = TEAM", "--fields", list] + flags + ["--json"],
            timeout: timeout
        )])
    }

    @Test(arguments: [0, -1])
    func aLimitOfZeroOrLessRunsNothing(limit: Int) async throws {
        let acli = StubACLI()
        #expect(try await acli.jira.workItems.search(matching: "project = TEAM", limit: limit).isEmpty)
        #expect(acli.calls.isEmpty)
    }

    @Test(arguments: ["[]", "", "\n"])
    func anEmptyAnswerIsAnEmptyList(output: String) async throws {
        let acli = StubACLI()
        acli.answer = { .output(output) }
        #expect(try await acli.jira.workItems.search(matching: "project = TEAM").isEmpty)
    }

    @Test func aFilterSearchesWithTheFilter() async throws {
        let acli = StubACLI()
        acli.answer = { .output("[]") }
        _ = try await acli.jira.workItems.search(filter: "10042")
        #expect(acli.commands == [.jira("workitem", "search", "--filter", "10042", "--fields", list, "--limit", "30", "--json")])
    }

    @Test(arguments: ["", "1,2", "-x"])
    func aFilterIDInAnotherFormRunsNothing(filter: String) async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.workItems.search(filter: filter) }
        #expect(acli.calls.isEmpty)
    }

    /// The search is for the account ID as text: Jira doesn't support `currentUser()` there, which finds one person only.
    @Test func aSearchForAPersonAsksForCommentsThatMentionThem() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("search")]
        let ann = "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60"
        #expect(try await acli.jira.workItems.search(mentioning: ann) == [.team7InList, .team9])
        let query = #"comment ~ "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60" ORDER BY updated DESC"#
        #expect(acli.commands == [.jira("workitem", "search", "--jql", query, "--fields", list, "--limit", "30", "--json")])
    }

    /// An empty list would say that no one mentions the person.
    @Test(arguments: ["", "ann@example.com"])
    func aPersonWithoutAnAccountIDRunsNothing(person: String) async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.workItems.search(mentioning: person) }
        #expect(acli.calls.isEmpty)
    }

    @Test func aSearchReadsEveryPage() async throws {
        let acli = StubACLI()
        let first = oneItem()
        let second = first.replacingOccurrences(of: "TEAM-1", with: "TEAM-2")
        acli.answer = { .output(first + "\n" + second) }
        #expect(try await acli.jira.workItems.search(matching: "project = TEAM").map(\.key) == ["TEAM-1", "TEAM-2"])
    }

    @Test func aSearchIsCutToTheLimit() async throws {
        let acli = StubACLI()
        let first = oneItem()
        let second = first.replacingOccurrences(of: "TEAM-1", with: "TEAM-2")
        acli.answer = { .output(first + second) }
        #expect(try await acli.jira.workItems.search(matching: "project = TEAM", limit: 1).map(\.key) == ["TEAM-1"])
    }

    @Test func assignedToMeAsksForOpenWorkItemsNewestFirst() async throws {
        let acli = StubACLI()
        acli.answer = { .output("[]") }
        _ = try await acli.jira.workItems.assignedToMe()
        let query = "assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC"
        #expect(acli.commands == [.jira("workitem", "search", "--jql", query, "--fields", list, "--limit", "30", "--json")])
    }

    @Test func countReadsTheNumberACLIPrints() async throws {
        let acli = StubACLI()
        acli.answer = { .output("✓ Number of work items in the search: 2710\n") }
        #expect(try await acli.jira.workItems.count(matching: "project = TEAM") == 2710)
        #expect(acli.calls == [.jira("workitem", "search", "--jql", "project = TEAM", "--count")])
    }

    @Test func aCountThatCannotBeReadSaysSo() async {
        let acli = StubACLI()
        acli.answer = { .output("done\n") }
        await #expect(throws: Tracker.Error.failed("Jira sent an answer this app cannot read")) {
            try await acli.jira.workItems.count(matching: "project = TEAM")
        }
    }

    @Test(arguments: [("new", .toDo), ("indeterminate", .inProgress), ("done", .done), ("undefined", .toDo)] as [(String, Tracker.Status.Category)])
    func eachStatusCategoryIsRead(key: String, category: Tracker.Status.Category) async throws {
        let acli = StubACLI()
        let answer = oneItem(category: key)
        acli.answer = { .output(answer) }
        #expect(try await acli.jira.workItems.search(matching: "project = TEAM").map(\.status.category) == [category])
    }

    @Test func aDescriptionInPlainTextIsKept() async throws {
        let acli = StubACLI()
        let plain = oneItem(#","description":"Plain words""#).dropLast()
        let blank = oneItem(#","description":" \n ""#).dropFirst()
        let answer = plain + "," + blank
        acli.answer = { .output(String(answer)) }
        #expect(try await acli.jira.workItems.search(matching: "project = TEAM").map(\.description) == ["Plain words", nil])
    }

    @Test func aWorkItemWhoseTextLooksLikeAFailureStillReads() async throws {
        let acli = StubACLI()
        // Go's JSON encoder leaves U+0085 unescaped, and Swift counts it as a line break.
        let summary = "Fix it\u{85}✗ Error: unauthorized"
        let answer = #"[{"key":"TEAM-1","fields":{"summary":""# + summary
            + #"","issuetype":{"name":"Task"},"status":{"name":"X","statusCategory":{"key":"new"}}}}]"#
        acli.answer = { .output(answer) }
        #expect(try await acli.jira.workItems.search(matching: "project = TEAM").map(\.summary) == [summary])
    }

    @Test func aKeyInAnotherFormIsNotFoundWithoutRunningACLI() async {
        let acli = StubACLI()
        let keys = [Tracker.WorkItemKey(project: "-x", number: 1), .init(project: "TEAM", number: 0), .init(project: "TEAM,OPS", number: 1)]
        for key in keys {
            await #expect(throws: Tracker.Error.notFound) { try await acli.jira.workItems.get(key) }
        }
        #expect(acli.calls.isEmpty)
    }

    @Test func anUnknownWorkItemIsNotFound() async {
        let acli = StubACLI()
        acli.answer = { .error("Issue does not exist or you do not have permission to see it.") }
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.workItems.get("TEAM-7") }
    }

    @Test func aVagueFailureWhileLoggedOutIsLoggedOut() async {
        let acli = StubACLI()
        acli.answer = { .error("failed to fetch work item details") }
        acli.status = { .loggedOut }
        await #expect(throws: Tracker.Error.loggedOut) { try await acli.jira.workItems.get("TEAM-7") }
    }

    @Test func aVagueFailureWithoutAnAnswerFromJiraSaysSo() async {
        let acli = StubACLI()
        acli.answer = { .error("failed to fetch work item details") }
        acli.status = { .offline }
        await #expect(throws: Tracker.Error.failed("Jira can't be reached")) { try await acli.jira.workItems.get("TEAM-7") }
    }

    @Test func aVagueFailureWhileLoggedInIsReadOnceMore() async throws {
        let acli = StubACLI()
        acli.answers = [.error("failed to fetch work item details"), .fixture("view")]
        #expect(try await acli.jira.workItems.get("TEAM-7") == .team7)
        #expect(acli.commands.count == 2)
    }

    @Test func aSiteLookupThatFailsByChanceIsAskedOnceMore() async throws {
        let acli = StubACLI()
        let asked = Received<Int>()
        acli.status = {
            asked.add(1)
            return asked.values.count == 1 ? .offline : .loggedIn
        }
        acli.answers = [.fixture("view")]
        #expect(try await acli.jira.workItems.get("TEAM-7") == .team7)
        #expect(asked.values.count == 2)
    }

    @Test func whenTheCommandAndTheSiteLookupBothFailTheCommandsErrorWins() async {
        let acli = StubACLI()
        acli.status = { .offline }
        acli.answer = { .error("Issue does not exist or you do not have permission to see it.") }
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.workItems.get("TEAM-7") }
    }

    @Test func aSecondVagueFailureGivesACLIsWords() async {
        let acli = StubACLI()
        acli.answer = { .error("failed to fetch work item details") }
        await #expect(throws: Tracker.Error.failed("failed to fetch work item details")) { try await acli.jira.workItems.get("TEAM-7") }
        #expect(acli.commands.count == 2)
    }

    @Test func anOfflineSearchIsExplainedToo() async {
        let acli = StubACLI()
        acli.answer = { .error("failed to parse JQL") }
        acli.status = { .offline }
        await #expect(throws: Tracker.Error.failed("Jira can't be reached")) {
            try await acli.jira.workItems.search(matching: "project = TEAM")
        }
    }

    @Test func aQueryJiraCannotParseIsNotTriedAgain() async {
        let acli = StubACLI()
        let words = "failed to parse JQL query: error in jql query: expecting either a value, list or function but got '='. you must surround '=' in quotation marks to use it as a value. (line 1, character 7)"
        acli.answer = { .error(words) }
        await #expect(throws: Tracker.Error.failed(words)) { try await acli.jira.workItems.search(matching: "foo = = bar") }
        #expect(acli.commands.count == 1)
    }

    @Test func aSearchWithoutARestrictionGivesJirasWords() async {
        let acli = StubACLI()
        let words = "Unbounded JQL queries are not allowed here. Please add a search restriction to your query."
        acli.answer = { .error(words) }
        await #expect(throws: Tracker.Error.failed(words)) { try await acli.jira.workItems.search(matching: "order by created") }
    }
}
