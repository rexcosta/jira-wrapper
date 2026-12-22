import Foundation

/// Work items, through `acli jira workitem`.
struct JiraWorkItems: Tracker.WorkItemsClient {
    let cli: JiraCLI

    /// What a list asks for. `workitem search` refuses `parent`, `created` and `updated`, so lists have no details.
    /// With `key` alone acli would print `null` for each item: `summary` is always asked for too.
    static let listFields = "key,summary,description,issuetype,status,priority,assignee,reporter,labels"
    /// What `get` asks for: the list's fields, and the details.
    static let fullFields = listFields + ",parent,created,updated"
    /// The work that is assigned to the account that is logged in and isn't done, the most recently updated first.
    static let assignedToMeQuery = "assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC"

    func search(matching query: String, limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await list(["--jql", query], limit: limit)
    }

    func search(filter: Tracker.Filter.ID, limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await list(["--filter", filter], limit: limit)
    }

    func count(matching query: String) async throws(Tracker.Error) -> Int {
        try await withTrackerErrors {
            let output = try await cli.explainingVagueFailures(retry: true) {
                try await cli.run(["jira", "workitem", "search", "--jql", query, "--count"])
            }
            // "✓ Number of work items in the search: 2710", even with --json.
            let line = String(decoding: output, as: UTF8.self).split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first(where: { $0.hasPrefix("✓") })
            guard let number = line?.split(separator: " ").last.flatMap({ Int($0) }) else {
                throw JiraError.failed("Jira sent an answer this app cannot read")
            }
            return number
        }
    }

    func assignedToMe(limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await search(matching: Self.assignedToMeQuery, limit: limit)
    }

    func get(_ key: Tracker.WorkItemKey) async throws(Tracker.Error) -> Tracker.WorkItem {
        let key = try Self.checked(key)
        return try await withTrackerErrors {
            let (answer, site) = try await cli.explainingVagueFailures(retry: true) {
                try await cli.withSite { () async throws -> WorkItemAnswer in
                    try await cli.json(["jira", "workitem", "view", key, "--fields", Self.fullFields])
                }
            }
            return try answer.workItem(site: site, withDetails: true)
        }
    }

    func create(
        in project: String, type: String, summary: String, description: String?, assignee: Tracker.Assignee?,
        labels: [String], parent: Tracker.WorkItemKey?
    ) async throws(Tracker.Error) -> Tracker.WorkItem {
        throw .notSupported("create")
    }

    func update(
        _ key: Tracker.WorkItemKey, summary: String?, description: String?, type: String?, labels: [String]?
    ) async throws(Tracker.Error) -> Tracker.WorkItem {
        throw .notSupported("update")
    }

    func assign(_ key: Tracker.WorkItemKey, to assignee: Tracker.Assignee) async throws(Tracker.Error) {
        throw .notSupported("assign")
    }

    func transition(_ key: Tracker.WorkItemKey, to status: String) async throws(Tracker.Error) {
        throw .notSupported("transition")
    }

    /// The key's text, or `notFound` when it isn't in the form "TEAM-123": `view` takes the key as a bare argument, so
    /// a key that starts with "-" would be read as an option.
    static func checked(_ key: Tracker.WorkItemKey) throws(Tracker.Error) -> String {
        guard let text = Tracker.WorkItemKey(key.description)?.description else { throw .notFound }
        return text
    }

    /// The work items of one search, with the list's fields. A limit of 0 or less runs nothing, and a limit over 100
    /// gets the paging time limit.
    private func list(_ selection: [String], limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        guard limit > 0 else { return [] }
        let arguments = ["jira", "workitem", "search"] + selection + ["--fields", Self.listFields]
            + (limit == .max ? ["--paginate"] : ["--limit", String(limit)]) + ["--json"]
        let timeout = limit > 100 ? cli.settings.pagingTimeout : cli.settings.timeout

        return try await withTrackerErrors {
            let (output, site) = try await cli.explainingVagueFailures(retry: true) {
                try await cli.withSite { try await cli.run(arguments, timeout: timeout) }
            }
            // An empty result is "[]", or nothing at all.
            let json = JiraCLI.jsonPart(of: output)
            let blanks: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
            guard json.contains(where: { !blanks.contains($0) }) else { return [] }
            return try JiraCLI.decoder.decode([WorkItemAnswer].self, from: json).map { answer in
                try answer.workItem(site: site, withDetails: false)
            }
        }
    }
}
