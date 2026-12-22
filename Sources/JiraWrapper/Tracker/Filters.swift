import Foundation

extension Tracker {
    /// A saved search.
    public struct Filter: Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        /// What it searches for, in the tracker's language: JQL on Jira. nil when it wasn't read: a filter search
        /// doesn't give it.
        public let query: String?
        /// nil for a deleted account.
        public let owner: User?
        /// Whether the account starred it. nil when it wasn't read: a filter search doesn't give it.
        public let isFavourite: Bool?
        public let url: URL

        public init(id: String, name: String, query: String?, owner: User?, isFavourite: Bool?, url: URL) {
            self.id = id
            self.name = name
            self.query = query
            self.owner = owner
            self.isFavourite = isFavourite
            self.url = url
        }
    }
}
