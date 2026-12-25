/// The account `acli` is logged in as, from `jira auth status`.
struct JiraAccount: Tracker.AccountClient {
    let cli: JiraCLI

    var isInstalled: Bool { cli.isInstalled }

    func isAuthenticated() async throws(Tracker.Error) -> Bool {
        try await currentLogin() != nil
    }

    func currentLogin() async throws(Tracker.Error) -> Tracker.Login? {
        do {
            return try await withTrackerErrors { try await cli.login() }
        } catch .loggedOut {
            return nil
        }
    }

    func currentUser() async throws(Tracker.Error) -> Tracker.User? {
        try await withTrackerErrors {
            // acli has no command that says who is logged in, but Jira can find their work items. One they created comes
            // first, because its creator never changes. An assignee can, and Jira's search can be a little behind: the
            // work item could name the person who was just given it.
            let created = try await firstWorkItem(whose: "creator")
            if let creator = created?.creator?.user { return creator }
            let assigned = try await firstWorkItem(whose: "assignee")
            if let assignee = assigned?.assignee?.user { return assignee }
            // nil says that there is no work item of theirs. One that Jira found, but that names no one, is an error.
            guard created == nil, assigned == nil else { throw DecodingError.unreadable("The work item doesn't say whose it is") }
            return nil
        }
    }

    func logIn(site: String?) async throws(Tracker.Error) {
        try await withTrackerErrors { try await cli.logIn(site: site) }
    }

    func logOut() async throws(Tracker.Error) {
        do {
            _ = try await withTrackerErrors { try await cli.login() }
        } catch .loggedOut {
            return
        } catch .cancelled {
            throw .cancelled
        } catch {
            // `auth status` couldn't say who is logged in, such as offline. Logging out doesn't need Jira's answer.
        }
        try await withTrackerErrors { try await cli.run(["jira", "auth", "logout"]) }
    }

    func switchTo(_ login: Tracker.Login) async throws(Tracker.Error) {
        try await withTrackerErrors { try await cli.run(["jira", "auth", "switch", "--site", login.site, "--email", login.email]) }
    }

    /// The people of the first work item whose `field` is the person who is logged in; nil when there is none.
    private func firstWorkItem(whose field: String) async throws -> PeopleAnswer.Fields? {
        // `summary` is asked for too: see `JiraWorkItems.listFields`.
        let output = try await cli.read([
            "jira", "workitem", "search", "--jql", "\(field) = currentUser()", "--fields", "key,summary,\(field)", "--limit", "1", "--json",
        ])
        return try JiraCLI.items(PeopleAnswer.self, under: nil, in: output).first?.fields
    }
}

/// A work item with only its people.
private struct PeopleAnswer: Decodable {
    struct Fields: Decodable {
        var creator: WorkItemAnswer.UserAnswer?
        var assignee: WorkItemAnswer.UserAnswer?
    }

    var fields: Fields
}
