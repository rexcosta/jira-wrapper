import Foundation

extension JiraCLI {
    /// The flags that ask acli for `limit` items, and the time limit that goes with them. `Int.max` reads every page
    /// with `--paginate`. A list of more than 100 items gets the paging time limit.
    func listing(limit: Int) -> (flags: [String], timeout: TimeInterval) {
        let flags = limit == .max ? ["--paginate"] : ["--limit", String(limit)]
        return (flags, limit > 100 ? settings.pagingTimeout : settings.timeout)
    }

    /// Runs a read. When acli's words are vague, `auth status` says why, and the read runs once more.
    func read(_ arguments: [String], timeout: TimeInterval? = nil) async throws -> Data {
        try await explainingVagueFailures(retry: true) { try await run(arguments, timeout: timeout) }
    }

    /// Runs a read, and `auth status` beside it for the site that URLs are built from (see `withSite`). Vague words are
    /// explained as for `read`.
    func readWithSite(_ arguments: [String], timeout: TimeInterval? = nil) async throws -> (output: Data, site: String) {
        let (output, site) = try await explainingVagueFailures(retry: true) {
            try await withSite { try await run(arguments, timeout: timeout) }
        }
        return (output, site)
    }

    /// Runs a change, once. When acli's words are vague, `auth status` only says why: the change may have been made.
    func change(_ arguments: [String]) async throws -> Data {
        try await explainingVagueFailures(retry: false) { try await run(arguments) }
    }

    /// Runs a change that prints results with `--json`. It counts as done only when acli says that it worked: a refused
    /// change can exit with 0, and an answer that can't be read says nothing.
    func confirmedChange(_ arguments: [String]) async throws {
        guard Self.confirmsChange(try await change(arguments)) else {
            throw JiraError.failed("Jira's answer could not be read, so the change may not have been made")
        }
    }
}
