import Foundation
import Testing
@testable import JiraWrapper

@Suite struct WorkItemKeyTests {
    @Test(arguments: [("TEAM-123", "TEAM", 123), ("team-1", "team", 1), ("A1_B-9", "A1_B", 9)])
    func aKeyIsReadFromItsText(text: String, project: String, number: Int) throws {
        let key = try #require(Tracker.WorkItemKey(text))
        #expect(key.project == project && key.number == number && key.description == text)
    }

    @Test(arguments: [
        "TEAM", "TEAM-", "-1", "-TEAM-1", "TEAM-0", "TEAM-01", "TEAM--1", "TEAM-+1", "1TEAM-1", "_TEAM-1", "TE AM-1",
        " TEAM-1", "TEAM-1 ", "TEAM-1\n", "TEAM-1,TEAM-2", "TÉAM-1", "TEAM-99999999999999999999",
    ])
    func textInAnotherFormIsNotAKey(text: String) {
        #expect(Tracker.WorkItemKey(text) == nil)
    }

    @Test func keysIgnoreLetterCaseAndKeepTheirLetters() {
        let lower: Tracker.WorkItemKey = "team-1"
        #expect(lower == "TEAM-1")
        #expect(Set<Tracker.WorkItemKey>(["team-1", "TEAM-1"]).count == 1)
        #expect(lower.description == "team-1")
    }

    @Test func keysAreOrderedByProjectThenNumber() {
        let keys: [Tracker.WorkItemKey] = ["TEAM-10", "OPS-2", "TEAM-9", "ops-1"]
        #expect(keys.sorted().map(\.description) == ["ops-1", "OPS-2", "TEAM-9", "TEAM-10"])
    }
}

@Suite struct LoginTests {
    @Test func aLoginWithoutAnIDGetsOneFromItsSiteAndEmail() {
        #expect(Tracker.Login(site: "mysite.atlassian.net", email: "ann@example.com").id == "mysite.atlassian.net/ann@example.com")
    }

    @Test func aLoginKeepsTheIDItIsGiven() {
        #expect(Tracker.Login(id: "work", site: "mysite.atlassian.net", email: "ann@example.com").id == "work")
    }
}

@Suite struct TrackerErrorTests {
    @Test func eachErrorHasWordsForPeople() {
        let errors: [Tracker.Error] = [
            .notInstalled, .loggedOut, .timedOut, .notFound, .needsTerminal, .notSupported("links.types"), .cancelled,
            .failed("Jira said no"),
        ]
        #expect(errors.map(\.message) == [
            "A tool this app needs is not installed", "Not logged in", "The server took too long to answer",
            "Not found, or this account can't see it", "A tool needed a terminal to ask a question",
            "links.types is not supported", "Cancelled", "Jira said no",
        ])
        #expect(errors.map(\.isSetupProblem) == [true, true, false, false, false, false, false, false])
    }

    @Test func errorsCompareWithoutWhatIsUnderneath() {
        #expect(Tracker.Error.failed("x", underlying: JiraError.failed("x")) == .failed("x"))
        #expect(Tracker.Error.failed("x") != .failed("y"))
    }

    @Test(arguments: [
        (JiraError.notInstalled, Tracker.Error.notInstalled), (.loggedOut, .loggedOut), (.timedOut, .timedOut),
        (.notFound, .notFound), (.needsTerminal, .needsTerminal), (.failed("Jira said no"), .failed("Jira said no")),
    ])
    func eachJiraErrorBecomesATrackerError(error: JiraError, expected: Tracker.Error) {
        #expect(Tracker.Error(converting: error) == expected)
    }

    @Test func aCancelledTaskIsCancelled() {
        #expect(Tracker.Error(converting: CancellationError()) == .cancelled)
    }

    @Test func anAnswerThatCannotBeReadKeepsTheDecodingError() {
        let error = Tracker.Error(converting: DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "x")))
        guard case .failed(let message, let underlying) = error else {
            Issue.record("not failed: \(error)")
            return
        }
        #expect(message == "Jira sent an answer this app cannot read" && underlying is DecodingError)
    }

    @Test func withTrackerErrorsThrowsTrackerErrors() async {
        await #expect(throws: Tracker.Error.loggedOut) { try await withTrackerErrors { throw JiraError.loggedOut } }
    }
}

@Suite struct ModelTests {
    @Test func aLinkReadsAsItsDirectionSays() {
        let blocks = Tracker.LinkType(id: "10000", name: "Blocks", outward: "blocks", inward: "is blocked by")
        #expect(Tracker.Link(id: "90002", type: blocks, direction: .outward, other: "TEAM-9").phrase == "blocks")
        #expect(Tracker.Link(id: "90002", type: blocks, direction: .inward, other: "TEAM-9").phrase == "is blocked by")
    }

    @Test func aProjectIsIdentifiedByItsKey() {
        let project = Tracker.Project(key: "TEAM", name: "Team Project", type: "software", url: URL(string: "https://mysite.atlassian.net/browse/TEAM")!)
        #expect(project.id == "TEAM")
    }
}
