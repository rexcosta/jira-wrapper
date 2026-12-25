import Foundation
import JiraWrapper
import Testing

/// An app's own stand-in for work items, as its tests would write it.
private struct FakeWorkItems: Tracker.WorkItemsClient {
    var item: Tracker.WorkItem

    func search(matching query: String, limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] { [item] }

    func search(filter: Tracker.Filter.ID, limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] { [item] }

    func count(matching query: String) async throws(Tracker.Error) -> Int { 1 }

    func assignedToMe(limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] { [item] }

    func get(_ key: Tracker.WorkItemKey) async throws(Tracker.Error) -> Tracker.WorkItem {
        guard key == item.key else { throw .notFound }
        return item
    }

    func create(
        in project: String, type: String, summary: String, description: String?, assignee: Tracker.Assignee?,
        labels: [String], parent: Tracker.WorkItemKey?
    ) async throws(Tracker.Error) -> Tracker.WorkItem {
        item
    }

    func update(
        _ key: Tracker.WorkItemKey, summary: String?, description: String?, type: String?, labels: [String]?
    ) async throws(Tracker.Error) -> Tracker.WorkItem {
        item
    }

    func assign(_ key: Tracker.WorkItemKey, to assignee: Tracker.Assignee) async throws(Tracker.Error) {}

    func transition(_ key: Tracker.WorkItemKey, to status: String) async throws(Tracker.Error) {}
}

/// An app's own stand-in for the account, where no one is logged in.
private struct FakeAccount: Tracker.AccountClient {
    var isInstalled: Bool { true }

    func isAuthenticated() async throws(Tracker.Error) -> Bool { false }

    func currentLogin() async throws(Tracker.Error) -> Tracker.Login? { nil }

    func logIn(site: String?) async throws(Tracker.Error) {}

    func logOut() async throws(Tracker.Error) {}

    func switchTo(_ login: Tracker.Login) async throws(Tracker.Error) {}
}

/// An app's own stand-ins for the other areas, as its tests would write them: each gives what it was made with.
private struct FakeComments: Tracker.CommentsClient {
    var comment: Tracker.Comment

    func list(on workItem: Tracker.WorkItemKey, limit: Int) async throws(Tracker.Error) -> [Tracker.Comment] { [comment] }

    func add(to workItem: Tracker.WorkItemKey, body: String) async throws(Tracker.Error) {}

    func update(_ id: Tracker.Comment.ID, on workItem: Tracker.WorkItemKey, body: String) async throws(Tracker.Error) {}

    func delete(_ id: Tracker.Comment.ID, on workItem: Tracker.WorkItemKey) async throws(Tracker.Error) {}
}

private struct FakeLinks: Tracker.LinksClient {
    var link: Tracker.Link

    func list(on workItem: Tracker.WorkItemKey) async throws(Tracker.Error) -> [Tracker.Link] { [link] }

    func create(from: Tracker.WorkItemKey, to: Tracker.WorkItemKey, type: String) async throws(Tracker.Error) {}

    func delete(_ id: Tracker.Link.ID) async throws(Tracker.Error) {}

    func types() async throws(Tracker.Error) -> [String] { [link.type.name] }
}

private struct FakeAttachments: Tracker.AttachmentsClient {
    var attachment: Tracker.Attachment

    func list(on workItem: Tracker.WorkItemKey) async throws(Tracker.Error) -> [Tracker.Attachment] { [attachment] }

    func delete(_ id: Tracker.Attachment.ID) async throws(Tracker.Error) {}
}

private struct FakeProjects: Tracker.ProjectsClient {
    var project: Tracker.Project

    func list(limit: Int) async throws(Tracker.Error) -> [Tracker.Project] { [project] }

    func recent() async throws(Tracker.Error) -> [Tracker.Project] { [project] }

    func get(_ key: String) async throws(Tracker.Error) -> Tracker.Project {
        guard key == project.key else { throw .notFound }
        return project
    }

    func workItemTypes(in project: String) async throws(Tracker.Error) -> [String] { ["Task"] }
}

private struct FakeBoards: Tracker.BoardsClient {
    var board: Tracker.Board
    var sprint: Tracker.Sprint
    var item: Tracker.WorkItem

    func search(name: String?, project: String?, kind: Tracker.Board.Kind?, limit: Int) async throws(Tracker.Error) -> [Tracker.Board] {
        [board]
    }

    func sprints(on board: Tracker.Board.ID, states: Set<Tracker.Sprint.State>, limit: Int) async throws(Tracker.Error) -> [Tracker.Sprint] {
        states.contains(sprint.state) ? [sprint] : []
    }

    func workItems(
        in sprint: Tracker.Sprint.ID, on board: Tracker.Board.ID, matching query: String?, limit: Int
    ) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        [item]
    }
}

private struct FakeFilters: Tracker.FiltersClient {
    var filter: Tracker.Filter

    func mine() async throws(Tracker.Error) -> [Tracker.Filter] { [filter] }

    func favourites() async throws(Tracker.Error) -> [Tracker.Filter] { [] }

    func search(name: String?, owner: String?, limit: Int) async throws(Tracker.Error) -> [Tracker.Filter] { [filter] }

    func addToFavourites(_ id: Tracker.Filter.ID) async throws(Tracker.Error) {}
}

/// Uses the package as another project would: through its public API, from the main actor.
@MainActor @Suite struct MainActorUseTests {
    private let item = Tracker.WorkItem(
        key: "TEAM-7", summary: "Crash when saving a draft", description: nil, type: "Bug",
        status: Tracker.Status(name: "To Do", category: .toDo), priority: nil, assignee: nil, reporter: nil, labels: [],
        url: URL(string: "https://mysite.atlassian.net/browse/TEAM-7")!, details: nil
    )

    /// An app's fakes make the models with their public initializers.
    @Test func anAppCanMakeEveryModel() {
        let user = Tracker.User(id: "5b10ac8d82e05b22cc7d4ef5", name: "Ben Ortiz", email: nil)
        #expect(Tracker.WorkItemKey(project: "TEAM", number: 7).description == "TEAM-7")
        #expect(user.name == "Ben Ortiz")
        #expect(Tracker.Login(site: "mysite.atlassian.net", email: "ann@example.com").site == "mysite.atlassian.net")
        #expect(Tracker.Login(id: "work", site: "mysite.atlassian.net", email: "ann@example.com").id == "work")
        let assignees: [Tracker.Assignee] = [.me, .projectDefault, .user("ben@example.com"), .nobody]
        #expect(Set(assignees).count == 4)
        #expect(Tracker.Status(name: "Done", category: .done).category == .done)
        let details = Tracker.WorkItem.Details(parent: "TEAM-1", createdAt: .now, updatedAt: .now)
        let full = Tracker.WorkItem(
            key: "TEAM-8", summary: "Write it", description: "Soon", type: "Task", status: Tracker.Status(name: "To Do", category: .toDo),
            priority: "High", assignee: user, reporter: nil, labels: ["docs"], url: URL(string: "https://mysite.atlassian.net/browse/TEAM-8")!,
            details: details
        )
        #expect(full.details?.parent == "TEAM-1")
        #expect(item.details == nil)
        let filter = Tracker.Filter(
            id: "10042", name: "Mine", query: nil, owner: user, isFavourite: nil, url: URL(string: "https://mysite.atlassian.net/issues/?filter=10042")!
        )
        #expect(filter.query == nil && filter.isFavourite == nil)
        let comment = Tracker.Comment(id: "20001", workItem: "TEAM-7", author: user, body: "Looks good", createdAt: .now, updatedAt: .now)
        #expect(comment.workItem == "TEAM-7" && comment.mentions.isEmpty)
        let mention = Tracker.Comment(
            id: "20002", workItem: "TEAM-7", author: nil, body: "@Ben Ortiz", mentions: [user.id], createdAt: .now, updatedAt: .now
        )
        #expect(mention.mentions == ["5b10ac8d82e05b22cc7d4ef5"])
        let blocks = Tracker.LinkType(id: "10000", name: "Blocks", outward: "blocks", inward: "is blocked by")
        #expect(Tracker.Link(id: "90002", type: blocks, direction: .inward, other: "TEAM-6").phrase == "is blocked by")
        let attachment = Tracker.Attachment(
            id: "10010", fileName: "screenshot.png", size: 48213, mediaType: "image/png", author: nil, createdAt: .now,
            url: URL(string: "https://mysite.atlassian.net/rest/api/3/attachment/content/10010")!
        )
        #expect(attachment.size == 48213)
        let project = Tracker.Project(key: "TEAM", name: "Team Project", type: "software", url: URL(string: "https://mysite.atlassian.net/browse/TEAM")!)
        #expect(project.id == "TEAM")
        let kinds: [Tracker.Board.Kind] = [.scrum, .kanban, .simple, .other("next-gen")]
        #expect(Set(kinds).count == 4)
        #expect(Tracker.Board(id: 1013, name: "Team Scrum", kind: .scrum, project: "TEAM").project == "TEAM")
        let states: Set<Tracker.Sprint.State> = [.future, .active, .closed]
        #expect(states.count == 3)
        let sprint = Tracker.Sprint(
            id: 5205, name: "Sprint 12", state: .active, goal: nil, startsAt: nil, endsAt: nil, completedAt: nil, boardID: 1013
        )
        #expect(sprint.boardID == 1013)
    }

    @Test func anAppCanStandInForWorkItems() async throws {
        let client: any Tracker.WorkItemsClient = FakeWorkItems(item: item)
        #expect(try await client.search(matching: "project = TEAM") == [item])
        #expect(try await client.create(in: "TEAM", type: "Task", summary: "Write it") == item)
        await #expect(throws: Tracker.Error.notFound) { try await client.get("TEAM-8") }
    }

    @Test func anAppCanStandInForTheAccount() async throws {
        let account: any Tracker.AccountClient = FakeAccount()
        #expect(try await account.currentLogin() == nil)
    }

    /// The fakes above don't have the calls that came after 1.0.0. They still compile, and a call says what is missing.
    @Test func aCallAddedLaterIsNotSupportedByAnAppsFake() async {
        let workItems: any Tracker.WorkItemsClient = FakeWorkItems(item: item)
        await #expect(throws: Tracker.Error.notSupported("search(mentioning:limit:)")) {
            try await workItems.search(mentioning: "5b10ac8d82e05b22cc7d4ef5")
        }
        let account: any Tracker.AccountClient = FakeAccount()
        await #expect(throws: Tracker.Error.notSupported("currentUser()")) { try await account.currentUser() }
    }

    /// Each area's short calls, the overloads with defaults, work through an app's fakes.
    @Test func anAppCanStandInForEveryArea() async throws {
        let comment = Tracker.Comment(id: "20001", workItem: "TEAM-7", author: nil, body: "Looks good", createdAt: .now, updatedAt: .now)
        let comments: any Tracker.CommentsClient = FakeComments(comment: comment)
        #expect(try await comments.list(on: "TEAM-7") == [comment])

        let blocks = Tracker.LinkType(id: "10000", name: "Blocks", outward: "blocks", inward: "is blocked by")
        let links: any Tracker.LinksClient = FakeLinks(link: Tracker.Link(id: "90002", type: blocks, direction: .outward, other: "TEAM-9"))
        #expect(try await links.types() == ["Blocks"])

        let attachment = Tracker.Attachment(
            id: "10010", fileName: "notes.txt", size: 12, mediaType: nil, author: nil, createdAt: .now,
            url: URL(string: "https://mysite.atlassian.net/rest/api/3/attachment/content/10010")!
        )
        let attachments: any Tracker.AttachmentsClient = FakeAttachments(attachment: attachment)
        #expect(try await attachments.list(on: "TEAM-7") == [attachment])

        let project = Tracker.Project(key: "TEAM", name: "Team Project", type: "software", url: URL(string: "https://mysite.atlassian.net/browse/TEAM")!)
        let projects: any Tracker.ProjectsClient = FakeProjects(project: project)
        #expect(try await projects.list() == [project])
        await #expect(throws: Tracker.Error.notFound) { try await projects.get("OPS") }

        let board = Tracker.Board(id: 1013, name: "Team Scrum", kind: .scrum, project: "TEAM")
        let sprint = Tracker.Sprint(id: 5205, name: "Sprint 12", state: .active, goal: nil, startsAt: nil, endsAt: nil, completedAt: nil, boardID: 1013)
        let boards: any Tracker.BoardsClient = FakeBoards(board: board, sprint: sprint, item: item)
        #expect(try await boards.search(project: "TEAM") == [board])
        #expect(try await boards.sprints(on: 1013) == [sprint])
        #expect(try await boards.workItems(in: 5205, on: 1013) == [item])

        let filter = Tracker.Filter(
            id: "10042", name: "Mine", query: nil, owner: nil, isFavourite: nil, url: URL(string: "https://mysite.atlassian.net/issues/?filter=10042")!
        )
        let filters: any Tracker.FiltersClient = FakeFilters(filter: filter)
        #expect(try await filters.mine() == [filter])
    }

    /// The README's example: the calls that find the comments that mention a person fit together.
    @Test func anAppFindsTheCommentsThatMentionThePerson() async throws {
        let ann = #"{"accountId":"712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60","displayName":"Ann Lee"}"#
        let acli = StubACLI()
        acli.answers = [
            .output(#"[{"key":"TEAM-1","fields":{"summary":"s","creator":\#(ann)}}]"#), .fixture("search"), .fixture("view-comments"),
            .output(#"{"key":"TEAM-9","fields":{"comment":{"comments":[],"maxResults":0,"total":0,"startAt":0}}}"#),
        ]
        let jira = Jira(cli: acli.cli)
        let me = try #require(try await jira.account.currentUser())
        var found: [Tracker.Comment.ID] = []
        for item in try await jira.workItems.search(mentioning: me.id) {
            for comment in try await jira.comments.list(on: item.key, limit: 100) where comment.mentions.contains(me.id) {
                found.append(comment.id)
            }
        }
        #expect(found == ["20002"])
    }

    @Test func aMainActorCallerUsesTheFactoryAndTheCLI() async throws {
        let acli = StubACLI()
        acli.answer = { CommandResult(exitCode: 0, stdout: Data("[]".utf8)) }
        #expect(try await Jira(cli: acli.cli).workItems.search(matching: "project = TEAM").isEmpty)
        #expect(try await Jira(cli: acli.cli).projects.list().isEmpty)
        let items: [String] = try await acli.cli.json(["jira", "workitem", "search", "--jql", "project = TEAM"])
        #expect(items.isEmpty)
    }
}
