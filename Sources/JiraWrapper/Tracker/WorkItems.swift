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
