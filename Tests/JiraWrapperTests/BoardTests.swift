import Foundation
import Testing
@testable import JiraWrapper

@Suite struct BoardTests {
    let list = JiraWorkItems.listFields

    /// The boards in Fixtures/boards.json.
    let boards = [
        Tracker.Board(id: 1013, name: "Team Scrum", kind: .scrum, project: "TEAM"),
        Tracker.Board(id: 1333, name: "Ops Kanban", kind: .kanban, project: "OPS"),
        Tracker.Board(id: 1400, name: "Ann's board", kind: .simple, project: nil),
    ]

    /// The sprints in Fixtures/sprints.json, as listed on board 1013.
    let sprints = [
        Tracker.Sprint(
            id: 5204, name: "Sprint 11", state: .closed, goal: "Draft autosave", startsAt: Date(timeIntervalSince1970: 1_795_532_400),
            endsAt: Date(timeIntervalSince1970: 1_796_742_000), completedAt: Date(timeIntervalSince1970: 1_796_746_350), boardID: 1013
        ),
        Tracker.Sprint(
            id: 5205, name: "Sprint 12", state: .active, goal: "Ship checkout", startsAt: Date(timeIntervalSince1970: 1_796_742_048.5),
            endsAt: Date(timeIntervalSince1970: 1_797_951_600), completedAt: nil, boardID: 1013
        ),
        Tracker.Sprint(id: 5206, name: "Sprint 13", state: .future, goal: nil, startsAt: nil, endsAt: nil, completedAt: nil, boardID: 1013),
    ]

    /// The search for these keys, as `workItems(in:on:)` runs it.
    private func search(_ keys: [String]) -> StubACLI.Call {
        .jira("workitem", "search", "--jql", "key in (\(keys.joined(separator: ", ")))", "--fields", list, "--limit", String(keys.count), "--json")
    }

    // MARK: Boards

    @Test func searchReadsEveryBoardAndItsProject() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("boards")]
        #expect(try await acli.jira.boards.search(name: nil, project: nil, kind: nil, limit: 30) == boards)
        #expect(acli.calls == [.jira("board", "search", "--limit", "30", "--json")])  // A board has no URL: no site.
    }

    @Test(arguments: [(.scrum, "scrum"), (.kanban, "kanban"), (.simple, "simple"), (.other("next-gen"), "next-gen")] as [(Tracker.Board.Kind, String)])
    func searchPassesWhatNarrowsIt(kind: Tracker.Board.Kind, text: String) async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"{"values":[]}"#) }
        _ = try await acli.jira.boards.search(name: "Team", project: "TEAM", kind: kind, limit: 30)
        #expect(acli.commands == [.jira("board", "search", "--name", "Team", "--project", "TEAM", "--type", text, "--limit", "30", "--json")])
    }

    @Test func theShortSearchIsTheFirst30BoardsOfAProject() async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"{"values":[]}"#) }
        _ = try await acli.jira.boards.search(project: "TEAM")
        #expect(acli.commands == [.jira("board", "search", "--project", "TEAM", "--limit", "30", "--json")])
    }

    @Test(arguments: [(30, ["--limit", "30"], 30.0), (101, ["--limit", "101"], 120), (Int.max, ["--paginate"], 120)] as [(Int, [String], TimeInterval)])
    func searchLimits(limit: Int, flags: [String], timeout: TimeInterval) async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"{"values":[]}"#) }
        _ = try await acli.jira.boards.search(name: nil, project: nil, kind: nil, limit: limit)
        #expect(acli.commands == [StubACLI.Call(executable: "/bin/acli", arguments: ["jira", "board", "search"] + flags + ["--json"], timeout: timeout)])
    }

    @Test func aSearchReadsEveryPage() async throws {
        let acli = StubACLI()
        let page = String(decoding: fixture("boards"), as: UTF8.self)
        acli.answer = { .output(page + page) }
        #expect(try await acli.jira.boards.search(name: nil, project: nil, kind: nil, limit: .max) == boards + boards)
    }

    @Test func aProjectKeyInAnotherFormRunsNothing() async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.boards.search(project: "TEAM,OPS") }
        #expect(acli.calls.isEmpty)
    }

    @Test(arguments: [
        ("Team Project (TEAM)", "TEAM"), ("Team (Old) (TEAM)", "TEAM"), ("Team (TEAM) old", nil), ("Ann Lee", nil),
        ("Ann (Contractor)", nil), ("", nil),
    ] as [(String, String?)])
    func aBoardsProjectIsTheKeyInTheLastParentheses(location: String, project: String?) async throws {
        let acli = StubACLI()
        let answer = #"{"values":[{"id":1,"name":"B","type":"scrum","location":"\#(location)"}]}"#
        acli.answer = { .output(answer) }
        #expect(try await acli.jira.boards.search(name: nil, project: nil, kind: nil, limit: 30).first?.project == project)
    }

    @Test func aBoardWithoutALocationHasNoProject() async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"{"values":[{"id":1,"name":"B","type":"agility"}]}"#) }
        #expect(try await acli.jira.boards.search(name: nil, project: nil, kind: nil, limit: 30)
            == [Tracker.Board(id: 1, name: "B", kind: .other("agility"), project: nil)])
    }

    // MARK: Sprints

    @Test func sprintsReadsEveryStateAndStampsTheBoard() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("sprints")]
        #expect(try await acli.jira.boards.sprints(on: 1013, states: [.closed, .active, .future], limit: .max) == sprints)
        #expect(acli.calls == [.jira("board", "list-sprints", "--id", "1013", "--state", "active,future,closed", "--paginate", "--json", timeout: 120)])
    }

    @Test func theStatesAreNamedInOneOrder() async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"{"sprints":[]}"#) }
        _ = try await acli.jira.boards.sprints(on: 1013, states: [.closed, .active], limit: 30)
        #expect(acli.commands == [.jira("board", "list-sprints", "--id", "1013", "--state", "active,closed", "--limit", "30", "--json")])
    }

    @Test func theShortSprintsAreTheOnesThatArentClosed() async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"{"sprints":[]}"#) }
        _ = try await acli.jira.boards.sprints(on: 1013)
        #expect(acli.commands == [.jira("board", "list-sprints", "--id", "1013", "--state", "active,future", "--paginate", "--json", timeout: 120)])
    }

    @Test func sprintsReadEveryPage() async throws {
        let acli = StubACLI()
        let page = String(decoding: fixture("sprints"), as: UTF8.self)
        acli.answer = { .output(page + "\n" + page) }
        #expect(try await acli.jira.boards.sprints(on: 1013, states: [.closed, .active, .future], limit: .max) == sprints + sprints)
    }

    @Test func noStatesRunsNothing() async throws {
        let acli = StubACLI()
        #expect(try await acli.jira.boards.sprints(on: 1013, states: [], limit: 30).isEmpty)
        #expect(acli.calls.isEmpty)
    }

    @Test func anUnknownStateCannotBeRead() async {
        let acli = StubACLI()
        acli.answer = { .output(#"{"sprints":[{"id":1,"name":"S","state":"paused"}]}"#) }
        await #expect(throws: Tracker.Error.failed("Jira sent an answer this app cannot read")) {
            try await acli.jira.boards.sprints(on: 1013)
        }
    }

    @Test(arguments: [0, -1])
    func aBoardIDInAnotherFormRunsNothing(id: Int) async {
        let acli = StubACLI()
        let boards = acli.jira.boards
        await #expect(throws: Tracker.Error.notFound) { try await boards.sprints(on: id) }
        await #expect(throws: Tracker.Error.notFound) { try await boards.workItems(in: 5205, on: id) }
        await #expect(throws: Tracker.Error.notFound) { try await boards.workItems(in: id, on: 1013) }
        #expect(acli.calls.isEmpty)
    }

    // MARK: A sprint's work items

    @Test func workItemsKeepTheBoardsOrder() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("sprint-items"), .fixture("search")]
        #expect(try await acli.jira.boards.workItems(in: 5205, on: 1013) == [.team9, .team7InList])
        #expect(acli.commands == [
            .jira("sprint", "list-workitems", "--sprint", "5205", "--board", "1013", "--fields", "key,summary", "--paginate", "--json", timeout: 120),
            search(["TEAM-9", "TEAM-7"]),
        ])
    }

    @Test func workItemsPassTheQuery() async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"{"issues":[]}"#) }
        _ = try await acli.jira.boards.workItems(in: 5205, on: 1013, matching: "status = Done", limit: 30)
        #expect(acli.commands == [
            .jira("sprint", "list-workitems", "--sprint", "5205", "--board", "1013", "--jql", "status = Done", "--fields", "key,summary", "--limit", "30", "--json")
        ])
    }

    /// For `list-workitems`, `--limit` is the size of a page, and `--paginate` reads pages up to the limit.
    @Test func aSprintLimitOverAPageReadsEveryPage() async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"{"issues":[]}"#) }
        _ = try await acli.jira.boards.workItems(in: 5205, on: 1013, matching: nil, limit: 120)
        #expect(acli.commands == [
            .jira("sprint", "list-workitems", "--sprint", "5205", "--board", "1013", "--fields", "key,summary", "--limit", "120", "--paginate", "--json", timeout: 120)
        ])
    }

    @Test func aSprintThatComesBackShortIsAnError() async {
        let acli = StubACLI()
        acli.answers = [.output(#"{"issues":[{"key":"TEAM-1","fields":{"summary":"s"}}],"maxResults":1,"startAt":0,"total":150}"#)]
        await #expect(throws: Tracker.Error.failed("Jira gave only 1 of the 150 work items in sprint 5205")) {
            try await acli.jira.boards.workItems(in: 5205, on: 1013, matching: nil, limit: 120)
        }
        #expect(acli.commands.count == 1)
    }

    @Test func theSprintsKeysAreCutToTheLimit() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("sprint-items"), .output("[]")]
        _ = try await acli.jira.boards.workItems(in: 5205, on: 1013, matching: nil, limit: 1)
        #expect(acli.commands.last == search(["TEAM-9"]))
    }

    @Test func aSprintOf101WorkItemsTakesTwoSearches() async throws {
        let acli = StubACLI()
        func page(_ numbers: ClosedRange<Int>) -> String {
            #"{"issues":["# + numbers.map { #"{"key":"TEAM-\#($0)","fields":{"summary":"s"}}"# }.joined(separator: ",") + "]}"
        }
        acli.answers = [.output(page(1...100) + "\n" + page(101...101)), .output("[]"), .output("[]")]
        _ = try await acli.jira.boards.workItems(in: 5205, on: 1013)
        #expect(Array(acli.commands.dropFirst()) == [search((1...100).map { "TEAM-\($0)" }), search(["TEAM-101"])])
    }

    @Test(arguments: [#"{"issues":[],"maxResults":50,"startAt":0,"total":0}"#, ""])
    func anEmptySprintRunsOneCommand(answer: String) async throws {
        let acli = StubACLI()
        acli.answer = { .output(answer) }
        #expect(try await acli.jira.boards.workItems(in: 5205, on: 1013).isEmpty)
        #expect(acli.commands.count == 1)
    }

    @Test func aWorkItemTheSearchNoLongerFindsIsLeftOut() async throws {
        let acli = StubACLI()
        let onlyTeam7 = #"[{"key":"TEAM-7","fields":{"summary":"Crash when saving a draft","issuetype":{"name":"Bug"},"status":{"name":"In Progress","statusCategory":{"key":"indeterminate"}}}}]"#
        acli.answers = [.fixture("sprint-items"), .output(onlyTeam7)]
        #expect(try await acli.jira.boards.workItems(in: 5205, on: 1013).map(\.key) == ["TEAM-7"])
    }
}
