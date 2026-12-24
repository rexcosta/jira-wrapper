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
        try Self.check(project: project)
        try Self.check(labels: labels)
        var arguments = ["jira", "workitem", "create", "--project", project, "--type", type, "--summary", summary]
        if let description, !description.isEmpty { arguments += ["--description", ADF.document(for: description)] }
        if let assignee, let name = try Self.name(of: assignee) { arguments += ["--assignee", name] }
        if !labels.isEmpty { arguments += ["--label", labels.joined(separator: ",")] }
        if let parent { arguments += ["--parent", try Self.checked(parent)] }

        let output = try await withTrackerErrors {
            try await cli.explainingVagueFailures(retry: false) { try await cli.run(arguments + ["--json"]) }
        }
        // acli said that the create worked: an answer that can't be read may hide a new work item.
        guard let made = try? JiraCLI.decoder.decode(CreatedAnswer.self, from: JiraCLI.jsonPart(of: output)),
            let key = Tracker.WorkItemKey(made.key)
        else {
            throw .failed(
                "A work item was probably created in \(project), but Jira's answer could not be read: look for it before you create it again"
            )
        }

        // From here on the work item exists: every error names it, a cancel too, so that an app doesn't make another.
        if assignee == .nobody {
            // A project can have a default assignee, which `create` gives the work item.
            do {
                try await assign(key, to: .nobody)
            } catch {
                throw .failed("\(key) was created, but its assignee could not be removed: \(error.message)", underlying: error)
            }
        }
        do {
            return try await get(key)
        } catch {
            throw .failed("\(key) was created, but could not be read: \(error.message)", underlying: error)
        }
    }

    func update(
        _ key: Tracker.WorkItemKey, summary: String?, description: String?, type: String?, labels: [String]?
    ) async throws(Tracker.Error) -> Tracker.WorkItem {
        let text = try Self.checked(key)
        if let labels { try Self.check(labels: labels) }

        var changes: [String] = []
        if let summary { changes += ["--summary", summary] }
        // An empty description is an empty document, which clears it.
        if let description { changes += ["--description", ADF.document(for: description)] }
        if let type { changes += ["--type", type] }
        if let labels {
            if labels.isEmpty {
                // `--labels` can't set no labels: the ones the work item has are removed by name.
                let current = try await self.labels(of: text)
                if !current.isEmpty { changes += ["--remove-labels", current.joined(separator: ",")] }
            } else {
                changes += ["--labels", labels.joined(separator: ",")]
            }
        }
        guard !changes.isEmpty else { return try await get(key) }

        try await change(["jira", "workitem", "edit", "--key", text] + changes + ["--yes", "--json"])
        do {
            return try await get(key)
        } catch {
            throw .failed("\(text) was changed, but could not be read: \(error.message)", underlying: error)
        }
    }

    func assign(_ key: Tracker.WorkItemKey, to assignee: Tracker.Assignee) async throws(Tracker.Error) {
        let text = try Self.checked(key)
        let who = try Self.name(of: assignee).map { ["--assignee", $0] } ?? ["--remove-assignee"]
        try await change(["jira", "workitem", "assign", "--key", text] + who + ["--yes", "--json"])
    }

    func transition(_ key: Tracker.WorkItemKey, to status: String) async throws(Tracker.Error) {
        let text = try Self.checked(key)
        try await change(["jira", "workitem", "transition", "--key", text, "--status", status, "--yes", "--json"])
    }

    /// Runs a change. It counts as done only when acli says that it worked: a refused change can exit with 0, and an
    /// answer that can't be read says nothing. A change is never tried again: when acli's words are vague,
    /// `auth status` only says why.
    private func change(_ arguments: [String]) async throws(Tracker.Error) {
        try await withTrackerErrors {
            let output = try await cli.explainingVagueFailures(retry: false) { try await cli.run(arguments) }
            guard JiraCLI.confirmsChange(output) else {
                throw JiraError.failed("Jira's answer could not be read, so the change may not have been made")
            }
        }
    }

    /// The labels a work item has now.
    private func labels(of key: String) async throws(Tracker.Error) -> [String] {
        try await withTrackerErrors {
            let answer: LabelsAnswer = try await cli.explainingVagueFailures(retry: true) {
                try await cli.json(["jira", "workitem", "view", key, "--fields", "labels"])
            }
            return answer.fields.labels ?? []
        }
    }

    /// How acli names an assignee; nil for `.nobody`, which acli removes with `--remove-assignee`. acli would read the
    /// names "default" and "@me" as the other choices, and splits names at commas: such a name is `notFound`.
    private static func name(of assignee: Tracker.Assignee) throws(Tracker.Error) -> String? {
        switch assignee {
        case .me: return "@me"
        case .projectDefault: return "default"
        case .nobody: return nil
        case .user(let user):
            guard !user.isEmpty, user != "default", user != "@me", !user.contains(",") else { throw .notFound }
            return user
        }
    }

    /// A project's key, checked before anything runs: acli would read "TEAM,OPS" as two projects, and make two work
    /// items.
    private static func check(project: String) throws(Tracker.Error) {
        guard project.wholeMatch(of: /[A-Za-z][A-Za-z0-9_]*/) != nil else { throw .notFound }
    }

    /// Labels, checked before anything runs: acli splits them at commas and reads double quotes, and Jira refuses
    /// spaces.
    private static func check(labels: [String]) throws(Tracker.Error) {
        let refused = labels.contains { label in
            label.isEmpty || label.contains { $0.isWhitespace || $0 == "," || $0 == "\"" }
        }
        if refused { throw .failed("A label can't be empty or have a space, a comma or a double quote") }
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

/// What `workitem create --json` prints: the new work item's key, ID and REST address.
private struct CreatedAnswer: Decodable {
    var key: String
}

/// A work item with only its labels.
private struct LabelsAnswer: Decodable {
    struct Fields: Decodable {
        var labels: [String]?
    }

    var fields: Fields
}
