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
        public let createdAt: Date
        public let updatedAt: Date

        public init(id: String, workItem: WorkItemKey, author: User?, body: String, createdAt: Date, updatedAt: Date) {
            self.id = id
            self.workItem = workItem
            self.author = author
            self.body = body
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }
}

extension Tracker {
    /// The comments on work items. Bodies are plain text: formatting, and who may see a comment, are left to `JiraCLI`.
    public protocol CommentsClient: Sendable {
        /// Oldest first. A `limit` of `Int.max` reads every one.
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
    /// Every comment, oldest first.
    public func list(on workItem: Tracker.WorkItemKey) async throws(Tracker.Error) -> [Tracker.Comment] {
        try await list(on: workItem, limit: .max)
    }
}
