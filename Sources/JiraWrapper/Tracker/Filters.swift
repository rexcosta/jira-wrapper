import Foundation

extension Tracker {
    /// A saved search.
    public struct Filter: Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        /// What it searches for, in the tracker's language: JQL on Jira. nil when it wasn't read: a filter search
        /// doesn't give it.
        public let query: String?
        /// nil for a deleted account, and when the tracker doesn't give the account's ID.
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

extension Tracker {
    /// The saved searches. What one finds: `WorkItemsClient.search(filter:)`.
    public protocol FiltersClient: Sendable {
        /// The filters the account owns.
        func mine() async throws(Error) -> [Filter]

        /// The filters the account starred.
        func favourites() async throws(Error) -> [Filter]

        /// Each argument that isn't nil narrows the search. `name` matches part of a name, ignoring case; `owner` is an
        /// email. The filters have no `query` and no `isFavourite`: the search doesn't give them.
        func search(name: String?, owner: String?, limit: Int) async throws(Error) -> [Filter]

        /// Stars the filter for the account.
        func addToFavourites(_ id: Filter.ID) async throws(Error)
    }
}
