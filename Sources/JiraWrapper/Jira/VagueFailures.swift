import Foundation

extension JiraError {
    /// Whether acli's words only say that something went wrong. acli says "failed to fetch work item details" when it
    /// is logged out, when it gets no answer, and now and then for no reason. Offline, a search says "failed to parse
    /// JQL".
    var isVague: Bool {
        guard case .failed(let words) = self else { return false }
        return ["failed to fetch work item details", "failed to parse JQL", "command execution failed"].contains(words)
    }
}

extension JiraCLI {
    /// Runs `body`. When it fails with vague words, `jira auth status` says why: its error, such as `loggedOut` or
    /// "Jira can't be reached", is thrown. When the login is fine, a read (`retry`) runs once more, and its result or
    /// error is final; a change throws the vague words, because it may have been done.
    func explainingVagueFailures<T>(retry: Bool, _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as JiraError where error.isVague {
            _ = try await login()
            guard retry else { throw error }
            return try await body()
        }
    }

    /// Runs `command`, and `jira auth status` at the same time, for the site that URLs are built from. It adds no
    /// time, and it isn't kept between calls: a switch in Terminal changes the login for the whole Mac. When both fail,
    /// the command's error is thrown. When only `auth status` failed, it is asked once more, because Jira just answered
    /// the command; a missing login stays an error.
    func withSite<T: Sendable>(_ command: @Sendable () async throws -> T) async throws -> (value: T, site: String) {
        async let login = self.login()
        let value = try await command()
        do {
            return (value, try await login.site)
        } catch let error as JiraError where error != .loggedOut {
            return (value, try await self.login().site)
        }
    }
}
