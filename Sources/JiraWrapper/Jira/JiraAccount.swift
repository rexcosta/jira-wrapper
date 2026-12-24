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
}
