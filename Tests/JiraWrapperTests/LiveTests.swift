import Foundation
import Testing
@testable import JiraWrapper

// The settings of the live tests. They live outside the suite, because its traits can't refer to its own members. An
// empty variable counts as unset.

/// The scratch project's key.
private let liveProject = setting("JIRA_WRAPPER_LIVE_PROJECT")
/// A status that a new work item can move to.
private let liveStatus = setting("JIRA_WRAPPER_LIVE_STATUS") ?? "In Progress"
/// Whether to run the tests that take minutes.
private let liveSlow = setting("JIRA_WRAPPER_LIVE_SLOW") == "1"
/// A work item with at least one file. Its attachments are read, never changed.
private let liveAttachments = setting("JIRA_WRAPPER_LIVE_ATTACHMENTS")

private func setting(_ name: String) -> String? {
    ProcessInfo.processInfo.environment[name].flatMap { $0.isEmpty ? nil : $0 }
}

/// Tests against a real `acli` and Jira site. They run only when `JIRA_WRAPPER_LIVE_PROJECT` names a scratch project:
/// they make work items there, change them, and delete them at the end, also when a test fails. See the README's "Live
/// tests". `LiveHelperTests` checks the helpers, which decide what is deleted, over the stub.
@Suite(.enabled(if: liveProject != nil, "Set JIRA_WRAPPER_LIVE_PROJECT to the key of a scratch project"), .serialized)
struct LiveTests {
    /// What the summary of every work item the live tests make starts with: what to look for after a run that was
    /// stopped.
    static let summaryPrefix = "jira-wrapper live test"

    let jira: Jira
    /// The scratch project: the only one where work items are made and deleted.
    let projectKey: String

    init() {
        self.init(jira: Jira(), project: liveProject ?? "")
    }

    /// The live tests over another `Jira`, such as a stub's, for the tests of their helpers.
    init(jira: Jira, project: String) {
        self.jira = jira
        self.projectKey = project
    }

    // MARK: The account

    /// Check 11: the form of the `Site:` line, which every URL is built from.
    @Test func theAccountIsLoggedIn() async throws {
        #expect(jira.account.isInstalled, "acli is not installed")
        let login = try #require(try await jira.account.currentLogin(), "acli is not logged in: run acli jira auth login --web")
        #expect(!login.site.contains("://") && !login.site.hasSuffix("/"), "The Site: line is \"\(login.site)\"")
        #expect(try await jira.account.isAuthenticated())
    }

    // MARK: Work items

    /// Checks 9 and 10: the answers of create, edit and assign are read, and a description comes back as it went.
    @Test func aWorkItemGoesThroughItsLife() async throws {
        let description = "First paragraph.\n\nSecond paragraph,\nwith a line break and {\"text\": \"what looks like JSON\"}."
        try await deletingAfterwards { made in
            let item = try await create(made, description: description, assignee: .me, labels: ["jira-wrapper-live"])
            #expect(item.description == description)
            #expect(item.labels == ["jira-wrapper-live"])
            #expect(item.assignee != nil)
            #expect(item.details != nil)
            #expect(try await jira.workItems.get(item.key).summary == Self.summaryPrefix)

            let changed = try await jira.workItems.update(
                item.key, summary: "\(Self.summaryPrefix), changed", description: "", type: nil, labels: []
            )
            #expect(changed.summary == "\(Self.summaryPrefix), changed")
            #expect(changed.description == nil)
            #expect(changed.labels.isEmpty)

            try await jira.workItems.assign(item.key, to: .nobody)
            #expect(try await jira.workItems.get(item.key).assignee == nil)

            let query = "key = \(item.key)"
            #expect(try await searchSoon { try await jira.workItems.count(matching: query) == 1 })
            #expect(try await searchSoon { try await jira.workItems.search(matching: query).map(\.key) == [item.key] })

            // Last, because the status depends on the site's workflow (JIRA_WRAPPER_LIVE_STATUS).
            try await jira.workItems.transition(item.key, to: liveStatus)
            #expect(try await jira.workItems.get(item.key).status.name.lowercased() == liveStatus.lowercased())
        }
    }

    /// Check 11: Jira refuses an empty summary, the package says so, and the summary stays.
    @Test func anEmptySummaryIsRefused() async throws {
        try await deletingAfterwards { made in
            let item = try await create(made)
            report(await expectRefusal("An empty summary") {
                _ = try await jira.workItems.update(item.key, summary: "", description: nil, type: nil, labels: nil)
            })
            #expect(try await jira.workItems.get(item.key).summary == Self.summaryPrefix)
        }
    }

    // MARK: Comments, links and the rest

    /// Checks 14 and 15, partly: the answer of `comment create` is read, and comment update and delete, which print no
    /// JSON, work.
    @Test func commentsGoThroughTheirLife() async throws {
        try await deletingAfterwards { made in
            let item = try await create(made)
            try await jira.comments.add(to: item.key, body: "First line\nSecond line")
            let comment = try #require(try await jira.comments.list(on: item.key).first)
            #expect(comment.body == "First line\nSecond line")

            try await jira.comments.update(comment.id, on: item.key, body: "Changed")
            #expect(try await jira.comments.list(on: item.key).map(\.body) == ["Changed"])

            try await jira.comments.delete(comment.id, on: item.key)
            #expect(try await jira.comments.list(on: item.key).isEmpty)
        }
    }

    /// The 1.1.0 design's checks 1, 2 and 4: Jira's search finds the work item by the account ID in its comment, acli passes
    /// that ID on, and `currentUser` is the person who is logged in. No one else is mentioned, so no one else is notified.
    @Test func aMentionIsReadAndFound() async throws {
        try await deletingAfterwards { made in
            // They created this work item, so there is one to read, once Jira's search has it.
            let item = try await create(made, assignee: .me)
            var person: Tracker.User?
            _ = try await searchSoon {
                person = try await jira.account.currentUser()
                return person != nil
            }
            let me = try #require(person, "currentUser found no work item, not even the one this test made")
            #expect(me.id == item.assignee?.id)

            try await mention(me.id, on: item.key)
            #expect(try await jira.comments.list(on: item.key).map(\.mentions) == [[me.id]])
            #expect(try await searchSoon { try await jira.workItems.search(mentioning: me.id).contains { $0.key == item.key } })

            // Jira may split an ID at its ":". A comment with only a part of the ID doesn't mention the person.
            let part = me.id.prefix { $0 != ":" }
            if part != me.id {
                let other = try await create(made, "\(Self.summaryPrefix), a part of an account ID")
                try await jira.comments.add(to: other.key, body: "Only \(part)")
                let query = "key = \(other.key) AND comment ~ \"\(part)\""
                #expect(try await searchSoon { try await jira.workItems.count(matching: query) == 1 })
                #expect(try await !jira.workItems.search(mentioning: me.id).contains { $0.key == other.key })
            }
        }
    }

    /// Check 2: which end of a link is which. If this fails, `create(from:to:type:)` has `--in` and `--out` the wrong way
    /// round. Check 15, partly: link create and delete, which print no JSON, work.
    @Test func linksReadTheSameFromBothEnds() async throws {
        try await deletingAfterwards { made in
            let a = try await create(made, "\(Self.summaryPrefix) A")
            let b = try await create(made, "\(Self.summaryPrefix) B")
            #expect(try await jira.links.types().contains("Blocks"))

            try await jira.links.create(from: a.key, to: b.key, type: "Blocks")
            let fromA = try #require(try await jira.links.list(on: a.key).first)
            #expect(fromA.direction == .outward && fromA.other == b.key && fromA.phrase == "blocks")
            let fromB = try #require(try await jira.links.list(on: b.key).first)
            #expect(fromB.direction == .inward && fromB.other == a.key && fromB.phrase == "is blocked by")

            try await jira.links.delete(fromA.id)
            #expect(try await jira.links.list(on: a.key).isEmpty)
        }
    }

    /// Check 4: each change without `--json` fails, with Jira's or acli's reason, when what it names doesn't exist. The ID
    /// is far larger than any that a site gives, so nothing real is changed, and the link is from the test's own work
    /// item to itself. What acli said is printed: it is the answer.
    @Test func changesToThingsThatDontExistThrow() async throws {
        let missing = "999999999999"
        try await deletingAfterwards { made in
            let item = try await create(made)
            report(await expectRefusal("Updating a comment that doesn't exist") {
                try await jira.comments.update(missing, on: item.key, body: "Changed")
            })
            report(await expectRefusal("Deleting a comment that doesn't exist") { try await jira.comments.delete(missing, on: item.key) })
            report(await expectRefusal("Creating a link of a type that doesn't exist") {
                try await jira.links.create(from: item.key, to: item.key, type: "No such link type")
            })
        }
        report(await expectRefusal("Deleting a link that doesn't exist") { try await jira.links.delete(missing) })
        report(await expectRefusal("Deleting an attachment that doesn't exist") { try await jira.attachments.delete(missing) })
        report(await expectRefusal("Starring a filter that doesn't exist") { try await jira.filters.addToFavourites(missing) })
    }

    /// Check 19: `project view` gives the types. Checks 5 and 16, as far as the site allows: the filters' shape when the
    /// account has filters, and lists of more than one page when the site has that many.
    @Test func theOtherAreasCanBeRead() async throws {
        let project = try await jira.projects.get(projectKey)
        #expect(project.key.uppercased() == projectKey.uppercased())
        #expect(try await !jira.projects.workItemTypes(in: projectKey).isEmpty)
        _ = try await jira.projects.list(limit: .max)
        _ = try await jira.projects.recent()
        _ = try await jira.workItems.search(matching: "project = \(projectKey)", limit: .max)

        // Only scrum boards have sprints: Jira refuses to list a kanban board's.
        for board in try await jira.boards.search(project: projectKey) where board.kind == .scrum {
            if let sprint = try await jira.boards.sprints(on: board.id).first {
                _ = try await jira.boards.workItems(in: sprint.id, on: board.id)
            }
        }

        _ = try await jira.filters.mine()
        _ = try await jira.filters.favourites()
        _ = try await jira.filters.search(name: nil, owner: nil, limit: 30)

        try await deletingAfterwards { made in
            let item = try await create(made)
            #expect(try await jira.attachments.list(on: item.key).isEmpty)
            #expect(try await jira.links.list(on: item.key).isEmpty)
            #expect(try await jira.comments.list(on: item.key).isEmpty)
        }
    }

    /// Check 5: the shape of attachments in `view`. acli can't upload a file, so this reads the files of the work item
    /// that `JIRA_WRAPPER_LIVE_ATTACHMENTS` names. It changes nothing.
    @Test(.enabled(if: liveAttachments != nil, "Set JIRA_WRAPPER_LIVE_ATTACHMENTS to the key of a work item with a file"))
    func attachmentsCanBeRead() async throws {
        let key = try #require(liveAttachments.flatMap { Tracker.WorkItemKey($0) }, "JIRA_WRAPPER_LIVE_ATTACHMENTS is not a work item key")
        let site = try #require(try await jira.account.currentLogin()?.site)
        let attachments = try await jira.attachments.list(on: key)
        #expect(!attachments.isEmpty, "\(key) has no attachments")
        #expect(attachments.allSatisfy { $0.url.host() == site })
    }

    /// Check 3: `view --fields comment` gives only the newest 100 comments, oldest first. So `list` throws when it is asked
    /// for all 101, and a limit of 100 gives every one but the first.
    @Test(.enabled(if: liveSlow, "Set JIRA_WRAPPER_LIVE_SLOW=1: this test adds 101 comments"))
    func onlyTheNewest100CommentsComeBack() async throws {
        try await deletingAfterwards { made in
            let item = try await create(made)
            for number in 1...101 {
                try await jira.comments.add(to: item.key, body: "Comment \(number)")
            }
            await #expect(throws: Tracker.Error.failed("Jira gave only 100 of the 101 comments on \(item.key)")) {
                try await jira.comments.list(on: item.key)
            }
            let newest = try await jira.comments.list(on: item.key, limit: 100)
            #expect(newest.map(\.body) == (2...101).map { "Comment \($0)" })
        }
    }

    // MARK: Helpers

    /// The type new work items get: "Task" when the project has it, otherwise its first type. When the types can't be
    /// read (check 19), "Task", so that the other tests still run; `theOtherAreasCanBeRead` reports the failure.
    func workItemType() async -> String {
        guard let types = try? await jira.projects.workItemTypes(in: projectKey), !types.contains("Task"), let first = types.first else {
            return "Task"
        }
        return first
    }

    /// Makes a work item in the scratch project, and records its key in `made` at once, so that it is deleted at the
    /// end. A create that fails after the work item exists records the key its error names ("TEAM-7 was created, but
    /// …"). When the error can't name one, an issue says what to look for.
    func create(
        _ made: Made, _ summary: String = summaryPrefix, description: String? = nil, assignee: Tracker.Assignee? = nil,
        labels: [String] = []
    ) async throws -> Tracker.WorkItem {
        let type = await workItemType()
        do {
            let item = try await jira.workItems.create(
                in: projectKey, type: type, summary: summary, description: description, assignee: assignee, labels: labels, parent: nil
            )
            made.keys.append(item.key)
            return item
        } catch {
            if case .failed(let message, _) = error, let end = message.range(of: " was created, but "),
                let key = Tracker.WorkItemKey(String(message[..<end.lowerBound])) {
                made.keys.append(key)
            } else if error == .timedOut || error.message.hasPrefix("A work item was probably created") {
                Issue.record("A work item may be left in \(projectKey): look for the summary \"\(summary)\", and delete it by hand")
            }
            throw error
        }
    }

    /// Adds a comment that only mentions this person. The package can't write a mention, so this sends the document itself.
    func mention(_ id: Tracker.User.ID, on key: Tracker.WorkItemKey) async throws {
        let document = #"{"content":[{"content":[{"attrs":{"id":"\#(id)"},"type":"mention"}],"type":"paragraph"}],"type":"doc","version":1}"#
        _ = try await jira.cli.run(["jira", "workitem", "comment", "create", "--key", key.description, "--body", document, "--json"])
    }

    /// Runs `body`, then deletes every work item it added to `made`, whatever happened, and only then rethrows.
    func deletingAfterwards(_ body: (Made) async throws -> Void) async throws {
        let made = Made()
        var failure: (any Error)?
        do {
            try await body(made)
        } catch {
            failure = error
        }
        for key in made.keys {
            await delete(key)
        }
        if let failure { throw failure }
    }

    /// Deletes a work item the tests made, and only in the scratch project. One that can't be deleted, or may still be
    /// there, is recorded with its key, so that the person can delete it by hand.
    func delete(_ key: Tracker.WorkItemKey) async {
        guard key.project.uppercased() == projectKey.uppercased() else {
            Issue.record("\(key) is not in \(projectKey), so it was not deleted")
            return
        }
        do {
            let output = try await jira.cli.run(["jira", "workitem", "delete", "--key", key.description, "--yes", "--json"])
            if JiraCLI.confirmsChange(output) { return }
            // Nobody captured what `delete --json` prints: the delete worked when Jira no longer has the work item.
            if try await stillExists(key) {
                Issue.record("\(key) is still there after its delete, so delete it by hand. acli said: \(String(decoding: output, as: UTF8.self).prefix(300))")
            }
        } catch {
            Issue.record("\(key) may not have been deleted, so delete it by hand if it is still there: \(error)")
        }
    }

    private func stillExists(_ key: Tracker.WorkItemKey) async throws -> Bool {
        do {
            _ = try await jira.workItems.get(key)
            return true
        } catch .notFound {
            return false
        }
    }

    /// Runs a call that Jira should refuse. It must throw Jira's or acli's reason, `notFound` or `failed`: another error,
    /// such as `needsTerminal`, means that the call can't work at all. Returns what acli said, which answers a check.
    func expectRefusal(_ what: String, _ call: () async throws -> Void) async -> String? {
        do {
            try await call()
            Issue.record("\(what) worked, but Jira should have refused it")
            return nil
        } catch Tracker.Error.notFound {
            return "\(what): not found"
        } catch Tracker.Error.failed(let message, _) {
            return "\(what): \(message)"
        } catch {
            let words = (error as? Tracker.Error)?.message ?? "\(error)"
            Issue.record("\(what) threw \"\(words)\", not Jira's refusal: the call may not work at all")
            return nil
        }
    }

    /// Prints what acli said for the person who runs the live tests.
    func report(_ said: String?) {
        if let said { print("acli said: \(said)") }
    }

    /// Whether `check` comes true within about 10 seconds. Jira's search lags behind changes for a few seconds.
    func searchSoon(_ check: () async throws -> Bool) async throws -> Bool {
        for _ in 1...10 {
            if try await check() { return true }
            try await Task.sleep(for: .seconds(1))
        }
        return false
    }
}

/// The keys of the work items a live test made, which are deleted at its end.
final class Made {
    var keys: [Tracker.WorkItemKey] = []
}
