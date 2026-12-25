import Foundation

extension Tracker {
    /// What someone wrote on a work item.
    public struct Comment: Sendable, Hashable, Identifiable {
        public let id: String
        /// The work item it is on.
        public let workItem: WorkItemKey
        /// nil for a deleted account.
        public let author: User?
        /// The text, without its formatting.
        public let body: String
        /// The account IDs of the people the comment mentions, each once, in the order it names them. Two people can
        /// share a name, and a name can change, so compare these and not the names in `body`.
        public let mentions: [User.ID]
        public let createdAt: Date
        public let updatedAt: Date

        public init(
            id: String, workItem: WorkItemKey, author: User?, body: String, mentions: [User.ID] = [], createdAt: Date, updatedAt: Date
        ) {
            self.id = id
            self.workItem = workItem
            self.author = author
            self.body = body
            self.mentions = mentions
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }
}

extension Tracker {
    /// The comments on work items. Bodies are plain text: formatting, and who may see a comment, are left to `JiraCLI`.
    public protocol CommentsClient: Sendable {
        /// The newest `limit` comments, oldest first. A `limit` of `Int.max` asks for every one. Jira sends at most the
        /// newest 100 of a work item: when it has more, a higher limit throws `failed` rather than give a part.
        func list(on workItem: WorkItemKey, limit: Int) async throws(Error) -> [Comment]

        /// `body` is plain text: its line breaks are kept.
        func add(to workItem: WorkItemKey, body: String) async throws(Error)

        /// `body` replaces the old one, whose pictures, tables and formatting are lost.
        func update(_ id: Comment.ID, on workItem: WorkItemKey, body: String) async throws(Error)

        func delete(_ id: Comment.ID, on workItem: WorkItemKey) async throws(Error)
    }
}

// The default: every comment.
extension Tracker.CommentsClient {
    /// Every comment, oldest first. Throws `failed` when the work item has more than the 100 that Jira sends: a `limit` of
    /// 100 gives those.
    public func list(on workItem: Tracker.WorkItemKey) async throws(Tracker.Error) -> [Tracker.Comment] {
        try await list(on: workItem, limit: .max)
    }
}
