import Foundation

extension Tracker {
    /// A project: the work items whose keys start with its key. Jira is renaming projects "spaces"; acli still says
    /// project.
    public struct Project: Sendable, Hashable, Identifiable {
        /// "TEAM".
        public let key: String
        public let name: String
        /// As Jira says it: "software", "business", "service_desk", …
        public let type: String
        /// Its page on the site: "https://mysite.atlassian.net/browse/TEAM".
        public let url: URL

        /// The key.
        public var id: String { key }

        public init(key: String, name: String, type: String, url: URL) {
            self.key = key
            self.name = name
            self.type = type
            self.url = url
        }
    }
}

extension Tracker {
    /// The projects the account can see.
    public protocol ProjectsClient: Sendable {
        /// A `limit` of `Int.max` reads every one.
        func list(limit: Int) async throws(Error) -> [Project]

        /// Up to 20, the most recently viewed first.
        func recent() async throws(Error) -> [Project]

        func get(_ key: String) async throws(Error) -> Project

        /// The types `WorkItemsClient.create` takes in this project: "Task", "Bug", "Story", …
        func workItemTypes(in project: String) async throws(Error) -> [String]
    }
}

// The default: 30 projects.
extension Tracker.ProjectsClient {
    /// The first 30 projects.
    public func list() async throws(Tracker.Error) -> [Tracker.Project] {
        try await list(limit: 30)
    }
}
