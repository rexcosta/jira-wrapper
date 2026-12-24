import Foundation

/// Links, through `acli jira workitem link`. They are read with `view`, because `link list` can leave out the other work
/// item's key.
struct JiraLinks: Tracker.LinksClient {
    let cli: JiraCLI

    func list(on workItem: Tracker.WorkItemKey) async throws(Tracker.Error) -> [Tracker.Link] {
        let key = try Checked.key(workItem)
        return try await withTrackerErrors {
            let output = try await cli.read(["jira", "workitem", "view", key, "--fields", "issuelinks", "--json"])
            return try JiraCLI.decode(LinksAnswer.self, from: output).fields.issuelinks.map { try $0.link() }
        }
    }

    func create(from: Tracker.WorkItemKey, to: Tracker.WorkItemKey, type: String) async throws(Tracker.Error) {
        let from = try Checked.key(from)
        let to = try Checked.key(to)
        try await withTrackerErrors {
            // The type's name reads from the work item after `--in`: with "Blocks", it blocks the one after `--out`.
            _ = try await cli.change(["jira", "workitem", "link", "create", "--in", from, "--out", to, "--type", type, "--yes"])
        }
    }

    func delete(_ id: Tracker.Link.ID) async throws(Tracker.Error) {
        let id = try Checked.id(id)
        try await withTrackerErrors {
            _ = try await cli.change(["jira", "workitem", "link", "delete", "--id", id, "--yes"])
        }
    }

    func types() async throws(Tracker.Error) -> [String] {
        try await withTrackerErrors {
            let output = try await cli.read(["jira", "workitem", "link", "type", "--json"])
            return try JiraCLI.items(NameAnswer.self, under: "issueLinkTypes", in: output).map(\.name)
        }
    }
}

/// A work item with only its links, as `view --fields issuelinks` prints it. Without `issuelinks`, nothing was read.
private struct LinksAnswer: Decodable {
    struct Fields: Decodable {
        var issuelinks: [LinkAnswer]
    }

    /// A link in Jira's REST shape: it names the other work item as `outwardIssue` when the link starts at this one,
    /// and as `inwardIssue` when it ends here.
    struct LinkAnswer: Decodable {
        struct TypeAnswer: Decodable {
            var id: String
            var name: String
            var inward: String
            var outward: String
        }

        var id: String
        var type: TypeAnswer
        var inwardIssue: WorkItemAnswer.KeyAnswer?
        var outwardIssue: WorkItemAnswer.KeyAnswer?

        func link() throws -> Tracker.Link {
            let direction: Tracker.Link.Direction
            let text: String
            switch (outwardIssue?.key, inwardIssue?.key) {
            case (let key?, nil): (direction, text) = (.outward, key)
            case (nil, let key?): (direction, text) = (.inward, key)
            default: throw DecodingError.unreadable("Link \(id) doesn't name one other work item")
            }
            guard let other = Tracker.WorkItemKey(text) else { throw DecodingError.unreadable("\"\(text)\" is not a work item key") }
            let type = Tracker.LinkType(id: type.id, name: type.name, outward: type.outward, inward: type.inward)
            return Tracker.Link(id: id, type: type, direction: direction, other: other)
        }
    }

    var fields: Fields
}

/// Something with a name, such as a link type in `link type --json`.
private struct NameAnswer: Decodable {
    var name: String
}
