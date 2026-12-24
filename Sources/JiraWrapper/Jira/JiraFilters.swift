import Foundation

/// Saved searches, through `acli jira filter`.
struct JiraFilters: Tracker.FiltersClient {
    let cli: JiraCLI

    func mine() async throws(Tracker.Error) -> [Tracker.Filter] {
        try await filters(["jira", "filter", "list", "--my", "--json"], timeout: nil, starred: nil)
    }

    func favourites() async throws(Tracker.Error) -> [Tracker.Filter] {
        // Each of these is starred, whether or not the answer says so.
        try await filters(["jira", "filter", "list", "--favourite", "--json"], timeout: nil, starred: true)
    }

    func search(name: String?, owner: String?, limit: Int) async throws(Tracker.Error) -> [Tracker.Filter] {
        guard limit > 0 else { return [] }
        var arguments = ["jira", "filter", "search"]
        if let name { arguments += ["--name", name] }
        if let owner { arguments += ["--owner", owner] }
        let (flags, timeout) = cli.listing(limit: limit)
        let filters = try await filters(arguments + flags + ["--json"], timeout: timeout, starred: nil)
        return Array(filters.prefix(limit))
    }

    func addToFavourites(_ id: Tracker.Filter.ID) async throws(Tracker.Error) {
        let id = try Checked.id(id)
        try await withTrackerErrors {
            _ = try await cli.change(["jira", "filter", "add-favourite", "--filter-id", id])
        }
    }

    /// The filters of one list, from every page: under `values`, or a bare array. `starred` is what `isFavourite` is
    /// when the answer doesn't say.
    private func filters(_ arguments: [String], timeout: TimeInterval?, starred: Bool?) async throws(Tracker.Error) -> [Tracker.Filter] {
        try await withTrackerErrors {
            let (output, site) = try await cli.readWithSite(arguments, timeout: timeout)
            return try JiraCLI.items(FilterAnswer.self, under: "values", in: output).map { try $0.filter(site: site, starred: starred) }
        }
    }
}

/// A filter as `filter list` and `filter search` print it. A search gives no `jql` and no `favourite`, and a list may
/// give the owner's name without the account's ID.
private struct FilterAnswer: Decodable {
    var id: FlexibleID
    var name: String
    var jql: String?
    var favourite: Bool?
    var owner: WorkItemAnswer.UserAnswer?

    /// The model, with its URL on `site`.
    func filter(site: String, starred: Bool?) throws -> Tracker.Filter {
        guard let url = URL(string: "https://\(site)/issues/?filter=\(id.text)") else {
            throw DecodingError.unreadable("\"\(site)\" is not a site")
        }
        return Tracker.Filter(id: id.text, name: name, query: jql, owner: owner?.user, isFavourite: favourite ?? starred, url: url)
    }
}
