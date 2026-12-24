import Foundation

/// Projects, through `acli jira project`.
struct JiraProjects: Tracker.ProjectsClient {
    let cli: JiraCLI

    func list(limit: Int) async throws(Tracker.Error) -> [Tracker.Project] {
        guard limit > 0 else { return [] }
        let (flags, timeout) = cli.listing(limit: limit)
        let projects = try await projects(["jira", "project", "list"] + flags + ["--json"], timeout: timeout)
        return Array(projects.prefix(limit))
    }

    func recent() async throws(Tracker.Error) -> [Tracker.Project] {
        try await projects(["jira", "project", "list", "--recent", "--json"], timeout: nil)
    }

    func get(_ key: String) async throws(Tracker.Error) -> Tracker.Project {
        let key = try Checked.project(key)
        return try await withTrackerErrors {
            let (output, site) = try await cli.readWithSite(["jira", "project", "view", "--key", key, "--json"])
            return try JiraCLI.decode(ProjectAnswer.self, from: output).project(site: site)
        }
    }

    func workItemTypes(in project: String) async throws(Tracker.Error) -> [String] {
        let key = try Checked.project(project)
        return try await withTrackerErrors {
            let output = try await cli.read(["jira", "project", "view", "--key", key, "--json"])
            return try JiraCLI.decode(TypesAnswer.self, from: output).issueTypes.map(\.name)
        }
    }

    /// The projects of one list, from every page.
    private func projects(_ arguments: [String], timeout: TimeInterval?) async throws(Tracker.Error) -> [Tracker.Project] {
        try await withTrackerErrors {
            let (output, site) = try await cli.readWithSite(arguments, timeout: timeout)
            return try JiraCLI.items(ProjectAnswer.self, under: nil, in: output).map { try $0.project(site: site) }
        }
    }
}

/// A project in Jira's REST shape: only what the model needs.
private struct ProjectAnswer: Decodable {
    var key: String
    var name: String
    var projectTypeKey: String

    /// The model, with its URL on `site`: acli's `self` links can point at an internal Atlassian host.
    func project(site: String) throws -> Tracker.Project {
        guard let url = URL(string: "https://\(site)/browse/\(key)") else { throw DecodingError.unreadable("\"\(site)\" is not a site") }
        return Tracker.Project(key: key, name: name, type: projectTypeKey, url: url)
    }
}

/// A project with its work item types, as `project view` prints it. Without `issueTypes`, nothing was read.
private struct TypesAnswer: Decodable {
    struct TypeAnswer: Decodable {
        var name: String
    }

    var issueTypes: [TypeAnswer]
}
