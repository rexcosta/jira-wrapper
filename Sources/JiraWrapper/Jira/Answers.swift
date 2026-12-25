import Foundation

/// An ID that Jira sends as a string, or now and then as a number.
struct FlexibleID: Decodable {
    var text: String

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            text = String(number)
        } else {
            text = try container.decode(String.self)
        }
    }
}

/// A work item as acli prints it, in Jira's REST shape: only what the model needs.
struct WorkItemAnswer: Decodable {
    struct Fields: Decodable {
        var summary: String
        var description: Description?
        var issuetype: Named
        var status: StatusAnswer
        var priority: Named?
        var assignee: UserAnswer?
        var reporter: UserAnswer?
        var labels: [String]?
        var parent: KeyAnswer?
        var created: Date?
        var updated: Date?
    }

    /// A description: an ADF document, or plain text, as older answers have it.
    enum Description: Decodable {
        case document(ADF.Node)
        case text(String)

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                self = .text(text)
            } else {
                self = .document(try container.decode(ADF.Node.self))
            }
        }

        /// The text, without its formatting.
        var text: String {
            switch self {
            case .document(let document): ADF.text(from: document)
            case .text(let text): text
            }
        }

        /// The account IDs it mentions, each once, in order. Plain text has a mention as "[~accountid:ID]".
        var mentions: [String] {
            let ids = switch self {
            case .document(let document): ADF.mentions(in: document)
            case .text(let text): text.matches(of: /\[~accountid:([^\]\s]+)\]/).map { String($0.1) }
            }
            var seen: Set<String> = []
            return ids.filter { seen.insert($0).inserted }
        }
    }

    struct Named: Decodable {
        var name: String
    }

    struct StatusAnswer: Decodable {
        struct Category: Decodable {
            var key: String?
        }

        var name: String
        var statusCategory: Category?

        /// Jira's category keys. "undefined", Jira's "No category", counts as to do, like any key this reader doesn't
        /// know.
        var category: Tracker.Status.Category {
            switch statusCategory?.key {
            case "indeterminate": .inProgress
            case "done": .done
            default: .toDo
            }
        }
    }

    struct UserAnswer: Decodable {
        var accountId: String?
        var displayName: String?
        var emailAddress: String?

        /// nil without an account ID. An email the account hides is nil.
        var user: Tracker.User? {
            guard let accountId, !accountId.isEmpty else { return nil }
            return Tracker.User(id: accountId, name: displayName ?? "", email: emailAddress.flatMap { $0.isEmpty ? nil : $0 })
        }
    }

    struct KeyAnswer: Decodable {
        var key: String
    }

    var key: String
    var fields: Fields

    /// The model, with its URL on `site`: acli's `self` links can point at an internal Atlassian host. `withDetails`:
    /// the answer of `view`, which has the parent and the dates. A list has no details.
    func workItem(site: String, withDetails: Bool) throws -> Tracker.WorkItem {
        guard let key = Tracker.WorkItemKey(self.key) else { throw DecodingError.unreadable("\"\(self.key)\" is not a work item key") }
        guard let url = URL(string: "https://\(site)/browse/\(key)") else { throw DecodingError.unreadable("\"\(site)\" is not a site") }

        var details: Tracker.WorkItem.Details?
        if withDetails {
            guard let created = fields.created, let updated = fields.updated else {
                throw DecodingError.unreadable("\(key) has no dates")
            }
            var parent: Tracker.WorkItemKey?
            if let text = fields.parent?.key {
                guard let parentKey = Tracker.WorkItemKey(text) else { throw DecodingError.unreadable("\"\(text)\" is not a work item key") }
                parent = parentKey
            }
            details = Tracker.WorkItem.Details(parent: parent, createdAt: created, updatedAt: updated)
        }

        let description = fields.description?.text
        return Tracker.WorkItem(
            key: key,
            summary: fields.summary,
            description: description.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 },
            type: fields.issuetype.name,
            status: Tracker.Status(name: fields.status.name, category: fields.status.category),
            priority: fields.priority?.name,
            assignee: fields.assignee?.user,
            reporter: fields.reporter?.user,
            labels: fields.labels ?? [],
            url: url,
            details: details
        )
    }
}

extension DecodingError {
    /// An answer that can't be read, for a reason the decoder can't see: the typed clients say "Jira sent an answer
    /// this app cannot read", and keep this error underneath.
    static func unreadable(_ reason: String) -> DecodingError {
        .dataCorrupted(Context(codingPath: [], debugDescription: reason))
    }
}
