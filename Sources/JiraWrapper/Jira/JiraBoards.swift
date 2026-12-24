import Foundation

/// Boards and sprints, through `acli jira board` and `acli jira sprint`.
struct JiraBoards: Tracker.BoardsClient {
    let cli: JiraCLI

    /// The most keys one search asks for: Jira gives at most 100 work items a page.
    static let keysPerSearch = 100
    /// The page of `sprint list-workitems`: a limit over it also needs `--paginate`.
    static let sprintPageSize = 50

    func search(name: String?, project: String?, kind: Tracker.Board.Kind?, limit: Int) async throws(Tracker.Error) -> [Tracker.Board] {
        var arguments = ["jira", "board", "search"]
        if let name { arguments += ["--name", name] }
        if let project { arguments += ["--project", try Checked.project(project)] }
        if let kind { arguments += ["--type", Self.text(of: kind)] }
        guard limit > 0 else { return [] }
        let (flags, timeout) = cli.listing(limit: limit)

        return try await withTrackerErrors {
            let output = try await cli.read(arguments + flags + ["--json"], timeout: timeout)
            return try JiraCLI.items(BoardAnswer.self, under: "values", in: output).prefix(limit).map(\.board)
        }
    }

    func sprints(
        on board: Tracker.Board.ID, states: Set<Tracker.Sprint.State>, limit: Int
    ) async throws(Tracker.Error) -> [Tracker.Sprint] {
        let id = try Checked.id(board)
        guard limit > 0, !states.isEmpty else { return [] }
        let names = [Tracker.Sprint.State.active, .future, .closed].filter(states.contains).map(Self.text(of:))
        let (flags, timeout) = cli.listing(limit: limit)

        return try await withTrackerErrors {
            let arguments = ["jira", "board", "list-sprints", "--id", id, "--state", names.joined(separator: ",")] + flags + ["--json"]
            let output = try await cli.read(arguments, timeout: timeout)
            return try JiraCLI.items(SprintAnswer.self, under: "sprints", in: output).prefix(limit).map { try $0.sprint(on: board) }
        }
    }

    func workItems(
        in sprint: Tracker.Sprint.ID, on board: Tracker.Board.ID, matching query: String?, limit: Int
    ) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        var arguments = ["jira", "sprint", "list-workitems", "--sprint", try Checked.id(sprint), "--board", try Checked.id(board)]
        if let query { arguments += ["--jql", query] }
        guard limit > 0 else { return [] }
        let (flags, timeout) = cli.listing(limit: limit)
        // Here `--limit` is the size of a page, and `--paginate` reads pages up to the limit: a limit over a page needs both.
        let pages = limit != .max && limit > Self.sprintPageSize ? flags + ["--paginate"] : flags

        // `list-workitems` drops the fields it doesn't know, so a missing description would look like an empty one. It
        // gives the keys, in the board's order, and a search gives the same fields as every other list.
        let keys = try await withTrackerErrors {
            let output = try await cli.read(arguments + ["--fields", "key,summary"] + pages + ["--json"], timeout: timeout)
            let (answers, total) = try JiraCLI.itemsAndTotal(WorkItemAnswer.KeyAnswer.self, under: "issues", in: output)
            // A sprint that has more work items than came back, and fewer than the limit asks for, is an error, not a
            // short list.
            if let total, answers.count < min(limit, total) {
                throw JiraError.failed("Jira gave only \(answers.count) of the \(total) work items in sprint \(sprint)")
            }
            return try answers.prefix(limit).map { answer in
                guard let key = Tracker.WorkItemKey(answer.key) else { throw DecodingError.unreadable("\"\(answer.key)\" is not a work item key") }
                return key
            }
        }

        let workItems = JiraWorkItems(cli: cli)
        var found: [Tracker.WorkItemKey: Tracker.WorkItem] = [:]
        for start in stride(from: 0, to: keys.count, by: Self.keysPerSearch) {
            let some = keys[start..<min(start + Self.keysPerSearch, keys.count)]
            let query = "key in (\(some.map(\.description).joined(separator: ", ")))"
            for item in try await workItems.search(matching: query, limit: some.count) { found[item.key] = item }
        }
        // A key that the search no longer finds was deleted or moved away in between: it is left out.
        return keys.compactMap { found[$0] }
    }

    /// How acli names a kind of board.
    private static func text(of kind: Tracker.Board.Kind) -> String {
        switch kind {
        case .scrum: "scrum"
        case .kanban: "kanban"
        case .simple: "simple"
        case .other(let text): text
        }
    }

    /// How acli names a sprint's state.
    private static func text(of state: Tracker.Sprint.State) -> String {
        switch state {
        case .future: "future"
        case .active: "active"
        case .closed: "closed"
        }
    }
}

/// A board as `board search` prints it.
private struct BoardAnswer: Decodable {
    var id: Int
    var name: String
    var type: String
    /// The project's name and key, "Team Project (TEAM)", or a person's name for a board of theirs.
    var location: String?

    var board: Tracker.Board {
        let kind: Tracker.Board.Kind =
            switch type {
            case "scrum": .scrum
            case "kanban": .kanban
            case "simple": .simple
            default: .other(type)
            }
        return Tracker.Board(id: id, name: name, kind: kind, project: location.flatMap(Self.project(in:)))
    }

    /// The key in the parentheses that end `location`. Jira's project keys are capitals, so a person's name such as
    /// "Ann (Contractor)" gives nil.
    static func project(in location: String) -> String? {
        guard let match = location.firstMatch(of: /\(([A-Z][A-Z0-9_]*)\)\s*$/) else { return nil }
        return String(match.1)
    }
}

/// A sprint as `board list-sprints` prints it. The dates are missing until someone sets them.
private struct SprintAnswer: Decodable {
    var id: Int
    var name: String
    var state: String
    var goal: String?
    var startDate: Date?
    var endDate: Date?
    var completeDate: Date?

    /// The model. acli doesn't say which board made the sprint, so it gets the board it was listed on.
    func sprint(on board: Tracker.Board.ID) throws -> Tracker.Sprint {
        let state: Tracker.Sprint.State
        switch self.state {
        case "future": state = .future
        case "active": state = .active
        case "closed": state = .closed
        default: throw DecodingError.unreadable("\"\(self.state)\" is not a sprint's state")
        }
        let goal = self.goal.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        return Tracker.Sprint(
            id: id, name: name, state: state, goal: goal, startsAt: startDate, endsAt: endDate, completedAt: completeDate, boardID: board
        )
    }
}
