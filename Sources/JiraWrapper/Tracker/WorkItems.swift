import Foundation

extension Tracker {
    /// A piece of work: a task, a bug, a story, an epic, …
    public struct WorkItem: Sendable, Hashable, Identifiable {
        /// What only reading one work item gives: lists can't read it.
        public struct Details: Sendable, Hashable {
            /// The epic, or the work item this one is a subtask of; nil when there is none.
            public let parent: WorkItemKey?
            public let createdAt: Date
            public let updatedAt: Date

            public init(parent: WorkItemKey?, createdAt: Date, updatedAt: Date) {
                self.parent = parent
                self.createdAt = createdAt
                self.updatedAt = updatedAt
            }
        }

        public let key: WorkItemKey
        public let summary: String
        /// The text of the description, without its formatting; nil when empty.
        public let description: String?
        /// As the project names it: "Task", "Bug", "Story", "Epic", …
        public let type: String
        public let status: Status
        /// "High", "Medium", …; nil when the project has no priorities.
        public let priority: String?
        /// nil when no one is assigned.
        public let assignee: User?
        /// nil when there is none, or the account was deleted.
        public let reporter: User?
        public let labels: [String]
        /// Its page on the site: "https://mysite.atlassian.net/browse/TEAM-123".
        public let url: URL
        /// nil in lists, which can't read it. `get`, `create` and `update` always have it.
        public let details: Details?

        /// The key.
        public var id: WorkItemKey { key }

        public init(
            key: WorkItemKey, summary: String, description: String?, type: String, status: Status, priority: String?,
            assignee: User?, reporter: User?, labels: [String], url: URL, details: Details?
        ) {
            self.key = key
            self.summary = summary
            self.description = description
            self.type = type
            self.status = status
            self.priority = priority
            self.assignee = assignee
            self.reporter = reporter
            self.labels = labels
            self.url = url
            self.details = details
        }
    }
}

extension Tracker {
    /// The work items of the tracker's projects. Descriptions are plain text, both ways.
    public protocol WorkItemsClient: Sendable {
        /// The work items `query` finds, in the order it asks for. On Jira the query is JQL, such as
        /// "project = TEAM AND statusCategory != Done ORDER BY updated DESC". Jira refuses a query without any
        /// restriction, such as "order by created" alone. A `limit` of `Int.max` reads every one. The work items have
        /// no `details`: `get` reads them.
        func search(matching query: String, limit: Int) async throws(Error) -> [WorkItem]

        /// The work items a saved filter finds, in its order.
        func search(filter: Filter.ID, limit: Int) async throws(Error) -> [WorkItem]

        /// The work items with a comment that mentions the person with this account ID, the most recently updated first.
        /// `Comment.mentions` says which of their comments it is. An ID in another form, such as an email address, throws
        /// `notFound`.
        func search(mentioning user: User.ID, limit: Int) async throws(Error) -> [WorkItem]

        /// How many work items `query` finds, without reading them.
        func count(matching query: String) async throws(Error) -> Int

        /// The work items assigned to the account that is logged in and not done, the most recently updated first.
        func assignedToMe(limit: Int) async throws(Error) -> [WorkItem]

        /// The work item, with its `details`.
        func get(_ key: WorkItemKey) async throws(Error) -> WorkItem

        /// `type`: one the project has (see `ProjectsClient.workItemTypes`). `parent`: an epic, or the work item that
        /// a subtask goes under.
        func create(
            in project: String, type: String, summary: String, description: String?, assignee: Assignee?,
            labels: [String], parent: WorkItemKey?
        ) async throws(Error) -> WorkItem

        /// nil leaves a value as it is; an empty `description` clears it. A description is plain text: it replaces the
        /// old one, whose pictures, tables and formatting are lost. `labels` replaces every label.
        func update(
            _ key: WorkItemKey, summary: String?, description: String?, type: String?, labels: [String]?
        ) async throws(Error) -> WorkItem

        func assign(_ key: WorkItemKey, to assignee: Assignee) async throws(Error)

        /// Moves the work item to the status named `status`. Throws `failed`, with the tracker's reason, when the
        /// workflow has no way there from where the work item is.
        func transition(_ key: WorkItemKey, to status: String) async throws(Error)
    }
}

// The defaults: 30 work items, and a work item with a summary only. A requirement can't have default arguments.
extension Tracker.WorkItemsClient {
    /// The first 30 work items `query` finds.
    public func search(matching query: String) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await search(matching: query, limit: 30)
    }

    /// The first 30 work items a saved filter finds.
    public func search(filter: Tracker.Filter.ID) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await search(filter: filter, limit: 30)
    }

    /// The first 30 work items with a comment that mentions the person.
    public func search(mentioning user: Tracker.User.ID) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await search(mentioning: user, limit: 30)
    }

    /// The 30 most recently updated work items assigned to the account and not done.
    public func assignedToMe() async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await assignedToMe(limit: 30)
    }

    /// No description, no assignee, no labels and no parent.
    public func create(in project: String, type: String, summary: String) async throws(Tracker.Error) -> Tracker.WorkItem {
        try await create(in: project, type: type, summary: summary, description: nil, assignee: nil, labels: [], parent: nil)
    }
}

// The calls that came after 1.0.0. These defaults keep an app's own client compiling, and say which call it lacks.
extension Tracker.WorkItemsClient {
    public func search(mentioning user: Tracker.User.ID, limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        throw .notSupported("search(mentioning:limit:)")
    }
}
