import Foundation
@testable import JiraWrapper

/// An answer kept in Fixtures/<name>.json: in the shape acli prints, with made-up values.
func fixture(_ name: String) -> Data {
    let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
    return try! Data(contentsOf: url)
}

extension CommandResult {
    /// What acli prints for a command that worked: the JSON in Fixtures/<name>.json.
    static func fixture(_ name: String) -> CommandResult { CommandResult(exitCode: 0, stdout: JiraWrapperTests.fixture(name)) }
}

extension Tracker.WorkItem {
    /// TEAM-7, as Fixtures/view.json has it.
    static let team7 = Tracker.WorkItem(
        key: "TEAM-7", summary: "Crash when saving a draft",
        description: "Steps:\n\n1. Open a draft\n2. Press Save\n\n@Ben Ortiz can you look?",
        type: "Bug", status: Tracker.Status(name: "In Progress", category: .inProgress), priority: "High",
        assignee: Tracker.User(id: "5b10ac8d82e05b22cc7d4ef5", name: "Ben Ortiz", email: "ben@example.com"),
        reporter: Tracker.User(id: "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60", name: "Ann Lee", email: nil),
        labels: ["crash", "drafts"], url: URL(string: "https://mysite.atlassian.net/browse/TEAM-7")!,
        details: Tracker.WorkItem.Details(
            parent: "TEAM-1", createdAt: Date(timeIntervalSince1970: 1_796_113_800),
            updatedAt: Date(timeIntervalSince1970: 1_796_337_912.25)
        )
    )

    /// TEAM-7 in a list, which has no details.
    static let team7InList = Tracker.WorkItem(
        key: "TEAM-7", summary: "Crash when saving a draft",
        description: "Steps:\n\n1. Open a draft\n2. Press Save\n\n@Ben Ortiz can you look?",
        type: "Bug", status: Tracker.Status(name: "In Progress", category: .inProgress), priority: "High",
        assignee: Tracker.User(id: "5b10ac8d82e05b22cc7d4ef5", name: "Ben Ortiz", email: "ben@example.com"),
        reporter: Tracker.User(id: "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60", name: "Ann Lee", email: nil),
        labels: ["crash", "drafts"], url: URL(string: "https://mysite.atlassian.net/browse/TEAM-7")!, details: nil
    )

    /// TEAM-9, as Fixtures/search.json has it: every field that can be empty is.
    static let team9 = Tracker.WorkItem(
        key: "TEAM-9", summary: "Update the onboarding copy", description: nil, type: "Task",
        status: Tracker.Status(name: "To Do", category: .toDo), priority: nil, assignee: nil, reporter: nil, labels: [],
        url: URL(string: "https://mysite.atlassian.net/browse/TEAM-9")!, details: nil
    )
}
