import Foundation

extension JiraCLI {
    /// The login `acli` uses, from `jira auth status`, which asks Jira. Throws `loggedOut` without a login, and
    /// `failed("Jira can't be reached")` when acli got no answer from Jira.
    func login() async throws -> Tracker.Login {
        let output: Data
        do {
            output = try await run(["jira", "auth", "status"])
        } catch JiraError.failed("failed to retrieve authenticated status") {
            throw JiraError.failed("Jira can't be reached")
        }
        guard let login = Self.login(inStatus: String(decoding: output, as: UTF8.self)) else {
            throw JiraError.failed("Jira sent an answer this app cannot read")
        }
        return login
    }

    /// The site and the email in what `jira auth status` prints: "  Site: mysite.atlassian.net" and
    /// "  Email: ann@example.com". acli prints no JSON for it. nil when either is missing or empty.
    static func login(inStatus text: String) -> Tracker.Login? {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        func value(_ name: String) -> String? {
            guard let line = lines.first(where: { $0.hasPrefix("\(name):") }) else { return nil }
            let value = line.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
        guard let site = value("Site"), let email = value("Email") else { return nil }
        return Tracker.Login(site: site, email: email)
    }
}
