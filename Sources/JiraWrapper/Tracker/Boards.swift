import Foundation

extension Tracker {
    /// A board: a view of work items, planned in sprints (scrum) or as a flow (kanban).
    public struct Board: Sendable, Hashable, Identifiable {
        public enum Kind: Sendable, Hashable { case scrum, kanban, simple, other(String) }

        public let id: Int
        public let name: String
        public let kind: Kind
        /// The project the board belongs to; nil when it belongs to none.
        public let project: String?

        public init(id: Int, name: String, kind: Kind, project: String?) {
            self.id = id
            self.name = name
            self.kind = kind
            self.project = project
        }
    }

    /// A time box on a scrum board.
    public struct Sprint: Sendable, Hashable, Identifiable {
        public enum State: Sendable, Hashable { case future, active, closed }

        public let id: Int
        public let name: String
        public let state: State
        /// nil when empty.
        public let goal: String?
        /// nil until someone sets the dates.
        public let startsAt: Date?
        public let endsAt: Date?
        /// nil until the sprint is closed.
        public let completedAt: Date?
        /// The board the sprint was listed on: what `BoardsClient.workItems(in:on:)` takes with the sprint.
        public let boardID: Int

        public init(
            id: Int, name: String, state: State, goal: String?, startsAt: Date?, endsAt: Date?, completedAt: Date?,
            boardID: Int
        ) {
            self.id = id
            self.name = name
            self.state = state
            self.goal = goal
            self.startsAt = startsAt
            self.endsAt = endsAt
            self.completedAt = completedAt
            self.boardID = boardID
        }
    }
}

extension Tracker {
    /// The boards, their sprints, and what the sprints hold.
    public protocol BoardsClient: Sendable {
        /// Each argument that isn't nil narrows the search. `name` matches part of a name, ignoring case.
        func search(name: String?, project: String?, kind: Board.Kind?, limit: Int) async throws(Error) -> [Board]

        /// The board's sprints in `states`, oldest first. No states gives no sprints.
        func sprints(on board: Board.ID, states: Set<Sprint.State>, limit: Int) async throws(Error) -> [Sprint]

        /// The work items in a sprint, as the board shows them. `query`, in the tracker's language, narrows them. The
        /// work items have no `details`, as in every list.
        func workItems(
            in sprint: Sprint.ID, on board: Board.ID, matching query: String?, limit: Int
        ) async throws(Error) -> [WorkItem]
    }
}

// The defaults: 30 boards, the sprints that aren't closed, and every work item of a sprint.
extension Tracker.BoardsClient {
    /// The first 30 boards of a project.
    public func search(project: String) async throws(Tracker.Error) -> [Tracker.Board] {
        try await search(name: nil, project: project, kind: nil, limit: 30)
    }

    /// The sprints that aren't closed: the active ones, then the future ones.
    public func sprints(on board: Tracker.Board.ID) async throws(Tracker.Error) -> [Tracker.Sprint] {
        try await sprints(on: board, states: [.active, .future], limit: .max)
    }

    /// Every work item in the sprint.
    public func workItems(
        in sprint: Tracker.Sprint.ID, on board: Tracker.Board.ID
    ) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await workItems(in: sprint, on: board, matching: nil, limit: .max)
    }
}
