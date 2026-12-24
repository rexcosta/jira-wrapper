import Foundation
import Testing
@testable import JiraWrapper

@Suite struct FilterTests {
    let ann = Tracker.User(id: "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60", name: "Ann Lee", email: nil)
    let ben = Tracker.User(id: "5b10ac8d82e05b22cc7d4ef5", name: "Ben Ortiz", email: nil)

    private func url(_ id: String) -> URL { URL(string: "https://mysite.atlassian.net/issues/?filter=\(id)")! }

    /// The filters in Fixtures/filters-mine.json. The second owner has no account ID, and the second ID is a number.
    var mine: [Tracker.Filter] {
        [
            Tracker.Filter(
                id: "10042", name: "My open bugs", query: "project = TEAM AND type = Bug AND statusCategory != Done ORDER BY priority DESC",
                owner: ann, isFavourite: true, url: url("10042")
            ),
            Tracker.Filter(
                id: "10043", name: "Done this week", query: "project = TEAM AND resolved >= -7d", owner: nil, isFavourite: false, url: url("10043")
            ),
        ]
    }

    /// The filters in Fixtures/filter-search.json: a search gives no query and no star.
    var found: [Tracker.Filter] {
        [
            Tracker.Filter(id: "33312", name: "My Open Bugs", query: nil, owner: ben, isFavourite: nil, url: url("33312")),
            Tracker.Filter(id: "29941", name: "Team Backlog", query: nil, owner: ann, isFavourite: nil, url: url("29941")),
        ]
    }

    // MARK: Lists

    @Test func mineReadsEveryFilter() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("filters-mine")]
        #expect(try await acli.jira.filters.mine() == mine)
        #expect(acli.commands == [.jira("filter", "list", "--my", "--json")])
        #expect(acli.calls.filter { $0 == .jira("auth", "status") }.count == 1)
    }

    @Test func favouritesAreFavouritesWhenTheAnswerDoesntSay() async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"{"values":[{"id":"10044","name":"Team backlog","owner":{"accountId":"5b10ac8d82e05b22cc7d4ef5","displayName":"Ben Ortiz"}}]}"#) }
        #expect(try await acli.jira.filters.favourites()
            == [Tracker.Filter(id: "10044", name: "Team backlog", query: nil, owner: ben, isFavourite: true, url: url("10044"))])
        #expect(acli.commands == [.jira("filter", "list", "--favourite", "--json")])
    }

    @Test func aBareListOfFiltersIsReadToo() async throws {
        let acli = StubACLI()
        acli.answer = { .output(#"[{"id":"10044","name":"Team backlog"}]"#) }
        #expect(try await acli.jira.filters.mine().map(\.id) == ["10044"])
    }

    @Test(arguments: [#"{"values":[]}"#, "[]", ""])
    func anEmptyAnswerIsAnEmptyList(output: String) async throws {
        let acli = StubACLI()
        acli.answer = { .output(output) }
        #expect(try await acli.jira.filters.mine().isEmpty)
        #expect(try await acli.jira.filters.search(name: nil, owner: nil, limit: 30).isEmpty)
    }

    // MARK: Searching

    @Test func searchHasNoQueryAndNoStar() async throws {
        let acli = StubACLI()
        acli.answers = [.fixture("filter-search")]
        #expect(try await acli.jira.filters.search(name: nil, owner: nil, limit: 30) == found)
        #expect(acli.commands == [.jira("filter", "search", "--limit", "30", "--json")])
    }

    @Test func searchPassesWhatNarrowsIt() async throws {
        let acli = StubACLI()
        acli.answer = { .output("[]") }
        _ = try await acli.jira.filters.search(name: "bugs", owner: "ann@example.com", limit: 30)
        #expect(acli.commands == [.jira("filter", "search", "--name", "bugs", "--owner", "ann@example.com", "--limit", "30", "--json")])
    }

    @Test(arguments: [(30, ["--limit", "30"], 30.0), (101, ["--limit", "101"], 120), (Int.max, ["--paginate"], 120)] as [(Int, [String], TimeInterval)])
    func searchLimits(limit: Int, flags: [String], timeout: TimeInterval) async throws {
        let acli = StubACLI()
        acli.answer = { .output("[]") }
        _ = try await acli.jira.filters.search(name: nil, owner: nil, limit: limit)
        #expect(acli.commands == [StubACLI.Call(executable: "/bin/acli", arguments: ["jira", "filter", "search"] + flags + ["--json"], timeout: timeout)])
    }

    @Test(arguments: [0, -1])
    func aLimitOfZeroOrLessRunsNothing(limit: Int) async throws {
        let acli = StubACLI()
        #expect(try await acli.jira.filters.search(name: nil, owner: nil, limit: limit).isEmpty)
        #expect(acli.calls.isEmpty)
    }

    @Test func aSearchReadsEveryPage() async throws {
        let acli = StubACLI()
        let page = String(decoding: fixture("filter-search"), as: UTF8.self)
        acli.answer = { .output(page + page) }
        #expect(try await acli.jira.filters.search(name: nil, owner: nil, limit: .max) == found + found)
    }

    // MARK: Starring

    @Test func addToFavouritesStarsTheFilter() async throws {
        let acli = StubACLI()
        try await acli.jira.filters.addToFavourites("10042")
        #expect(acli.commands == [.jira("filter", "add-favourite", "--filter-id", "10042")])
    }

    @Test func anIDInAnotherFormRunsNothing() async {
        let acli = StubACLI()
        await #expect(throws: Tracker.Error.notFound) { try await acli.jira.filters.addToFavourites("1,2") }
        #expect(acli.calls.isEmpty)
    }

    @Test func aRefusedStarThrowsACLIsWords() async {
        let acli = StubACLI()
        acli.answer = { .output("✗ Failure: You can't star this filter\n") }
        await #expect(throws: Tracker.Error.failed("You can't star this filter")) {
            try await acli.jira.filters.addToFavourites("10042")
        }
    }
}
