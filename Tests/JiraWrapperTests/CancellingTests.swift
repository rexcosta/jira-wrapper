import Foundation
import Testing
@testable import JiraWrapper

/// The design: each client has a test that a cancelled task makes a call throw `cancelled`. The calls that catch an
/// error themselves (isAuthenticated, currentLogin, logOut) are where a cancellation could get lost.
@Suite struct CancellingTests {
    @Test(arguments: [
        "account.isAuthenticated", "account.currentLogin", "account.currentUser", "account.logOut",
        "workItems.search", "workItems.search(mentioning:)", "workItems.get", "workItems.count",
        "workItems.create", "workItems.update", "workItems.assign", "workItems.transition",
        "comments.list", "comments.add", "comments.update", "comments.delete",
        "links.list", "links.create", "links.delete", "links.types",
        "attachments.list", "attachments.delete",
        "projects.list", "projects.recent", "projects.get", "projects.workItemTypes",
        "boards.search", "boards.sprints", "boards.workItems",
        "filters.mine", "filters.favourites", "filters.search", "filters.addToFavourites",
    ])
    func aCancelledTaskThrowsCancelled(call: String) async {
        let acli = StubACLI()
        acli.status = { throw CancellationError() }
        acli.answer = { throw CancellationError() }
        let jira = acli.jira
        await #expect(throws: Tracker.Error.cancelled) {
            switch call {
            case "account.isAuthenticated": _ = try await jira.account.isAuthenticated()
            case "account.currentLogin": _ = try await jira.account.currentLogin()
            case "account.currentUser": _ = try await jira.account.currentUser()
            case "account.logOut": try await jira.account.logOut()
            case "workItems.search": _ = try await jira.workItems.search(matching: "project = TEAM")
            case "workItems.search(mentioning:)": _ = try await jira.workItems.search(mentioning: "5b10ac8d82e05b22cc7d4ef5")
            case "workItems.get": _ = try await jira.workItems.get("TEAM-7")
            case "workItems.count": _ = try await jira.workItems.count(matching: "project = TEAM")
            case "workItems.create": _ = try await jira.workItems.create(in: "TEAM", type: "Task", summary: "Write it")
            case "workItems.update": _ = try await jira.workItems.update("TEAM-7", summary: "S", description: nil, type: nil, labels: nil)
            case "workItems.assign": try await jira.workItems.assign("TEAM-7", to: .me)
            case "workItems.transition": try await jira.workItems.transition("TEAM-7", to: "Done")
            case "comments.list": _ = try await jira.comments.list(on: "TEAM-7")
            case "comments.add": try await jira.comments.add(to: "TEAM-7", body: "Hi")
            case "comments.update": try await jira.comments.update("20001", on: "TEAM-7", body: "Hi")
            case "comments.delete": try await jira.comments.delete("20001", on: "TEAM-7")
            case "links.list": _ = try await jira.links.list(on: "TEAM-7")
            case "links.create": try await jira.links.create(from: "TEAM-7", to: "TEAM-9", type: "Blocks")
            case "links.delete": try await jira.links.delete("90002")
            case "links.types": _ = try await jira.links.types()
            case "attachments.list": _ = try await jira.attachments.list(on: "TEAM-7")
            case "attachments.delete": try await jira.attachments.delete("10010")
            case "projects.list": _ = try await jira.projects.list()
            case "projects.recent": _ = try await jira.projects.recent()
            case "projects.get": _ = try await jira.projects.get("TEAM")
            case "projects.workItemTypes": _ = try await jira.projects.workItemTypes(in: "TEAM")
            case "boards.search": _ = try await jira.boards.search(project: "TEAM")
            case "boards.sprints": _ = try await jira.boards.sprints(on: 1013)
            case "boards.workItems": _ = try await jira.boards.workItems(in: 5205, on: 1013)
            case "filters.mine": _ = try await jira.filters.mine()
            case "filters.favourites": _ = try await jira.filters.favourites()
            case "filters.search": _ = try await jira.filters.search(name: nil, owner: nil, limit: 30)
            case "filters.addToFavourites": try await jira.filters.addToFavourites("10042")
            default: Issue.record("no such call: \(call)")
            }
        }
    }
}
