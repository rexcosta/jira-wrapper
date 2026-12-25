import Foundation

/// Comments, through `acli jira workitem comment`. They are read with `view`, because `comment list` gives no dates and
/// gives the author as a name only.
struct JiraComments: Tracker.CommentsClient {
    let cli: JiraCLI

    func list(on workItem: Tracker.WorkItemKey, limit: Int) async throws(Tracker.Error) -> [Tracker.Comment] {
        let key = try Checked.key(workItem)
        guard limit > 0 else { return [] }
        return try await withTrackerErrors {
            let output = try await cli.read(["jira", "workitem", "view", key, "--fields", "comment", "--json"])
            let page = try JiraCLI.decode(CommentsAnswer.self, from: output).fields.comment
            // Of a busy work item, `view` holds only the newest comments. Fewer than the limit asks for is an error, not a
            // short list.
            if let total = page.total, total > page.comments.count, limit > page.comments.count {
                throw JiraError.failed("Jira gave only \(page.comments.count) of the \(total) comments on \(key)")
            }
            return page.comments.suffix(limit).map { answer in
                Tracker.Comment(
                    id: answer.id, workItem: workItem, author: answer.author?.user, body: answer.body?.text ?? "",
                    mentions: answer.body?.mentions ?? [], createdAt: answer.created, updatedAt: answer.updated
                )
            }
        }
    }

    func add(to workItem: Tracker.WorkItemKey, body: String) async throws(Tracker.Error) {
        let key = try Checked.key(workItem)
        try await withTrackerErrors {
            let output = try await cli.change(
                ["jira", "workitem", "comment", "create", "--key", key, "--body", ADF.document(for: body), "--json"]
            )
            // acli prints its results, or the new comment, which has an ID. Anything else says nothing.
            let newComment = try? JiraCLI.decode(NewCommentAnswer.self, from: output)
            guard JiraCLI.confirmsChange(output) || newComment?.id.text.isEmpty == false else {
                throw JiraError.failed("Jira's answer could not be read, so the change may not have been made")
            }
        }
    }

    func update(_ id: Tracker.Comment.ID, on workItem: Tracker.WorkItemKey, body: String) async throws(Tracker.Error) {
        let key = try Checked.key(workItem)
        let id = try Checked.id(id)
        try await withTrackerErrors {
            // Here `--body` takes plain text only, so the document goes in a file, which is removed whatever happens.
            let file = try PrivateFile(holding: ADF.document(for: body))
            defer { file.remove() }
            _ = try await cli.change(["jira", "workitem", "comment", "update", "--key", key, "--id", id, "--body-adf", file.path])
        }
    }

    func delete(_ id: Tracker.Comment.ID, on workItem: Tracker.WorkItemKey) async throws(Tracker.Error) {
        let key = try Checked.key(workItem)
        let id = try Checked.id(id)
        try await withTrackerErrors {
            _ = try await cli.change(["jira", "workitem", "comment", "delete", "--key", key, "--id", id])
        }
    }
}

/// A file in the person's temporary folder that only they can read, for text that acli takes from a file.
private struct PrivateFile {
    let path: String

    init(holding text: String) throws {
        path = FileManager.default.temporaryDirectory.appendingPathComponent("jira-wrapper-\(UUID().uuidString).json")
            .path(percentEncoded: false)
        guard FileManager.default.createFile(atPath: path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw JiraError.failed("The comment could not be written to a temporary file")
        }
    }

    func remove() {
        try? FileManager.default.removeItem(atPath: path)
    }
}

/// A work item with only its comments, as `view --fields comment` prints it. Without `comment`, nothing was read.
private struct CommentsAnswer: Decodable {
    struct Fields: Decodable {
        var comment: Page
    }

    /// The comments `view` holds, and how many the work item has in all.
    struct Page: Decodable {
        var comments: [CommentAnswer]
        var total: Int?
    }

    struct CommentAnswer: Decodable {
        var id: String
        var author: WorkItemAnswer.UserAnswer?
        var body: WorkItemAnswer.Description?
        var created: Date
        var updated: Date
    }

    var fields: Fields
}

/// The new comment, which some acli versions print for `comment create --json` instead of their results.
private struct NewCommentAnswer: Decodable {
    var id: FlexibleID
}
