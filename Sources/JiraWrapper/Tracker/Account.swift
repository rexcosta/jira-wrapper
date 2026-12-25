extension Tracker {
    /// A login the tool keeps: a site, and the account on it.
    public struct Login: Sendable, Hashable, Identifiable {
        /// What the tool calls this login. For Jira it is made from the site and the email.
        public let id: String
        /// The site's host: "mysite.atlassian.net".
        public let site: String
        public let email: String

        /// Without an `id`, it is made from the site and the email: "mysite.atlassian.net/ann@example.com".
        public init(id: String? = nil, site: String, email: String) {
            self.id = id ?? "\(site)/\(email)"
            self.site = site
            self.email = email
        }
    }
}

extension Tracker {
    /// The account the clients work as. acli keeps a login per site and account, and works with one at a time, for the
    /// whole Mac: a switch here switches the terminal's `acli` too.
    public protocol AccountClient: Sendable {
        /// Whether the tool behind this client is on this Mac (`acli` for Jira). Looks at the disk only.
        var isInstalled: Bool { get }

        /// Whether an account is logged in. Throws for anything but a missing login.
        func isAuthenticated() async throws(Error) -> Bool

        /// The login in use; nil when no one is logged in.
        func currentLogin() async throws(Error) -> Login?

        /// The person who is logged in, with their account ID and name. For Jira it is read from a work item that they
        /// created, or are assigned to: nil when there is none, because then nothing says who they are.
        func currentUser() async throws(Error) -> User?

        /// Logs in through the browser, where the person accepts; the call returns once they did. `site`: the one to
        /// finish with, "mysite.atlassian.net". nil lets acli ask which in a terminal: without `usesTerminal`, that
        /// throws `needsTerminal`. acli keeps the token.
        func logIn(site: String?) async throws(Error)

        /// Logs out the login in use. Does nothing when no one is logged in.
        func logOut() async throws(Error)

        /// Makes another login that acli keeps the one in use.
        func switchTo(_ login: Login) async throws(Error)
    }
}

// The calls that came after 1.0.0. These defaults keep an app's own client compiling, and say which call it lacks.
extension Tracker.AccountClient {
    public func currentUser() async throws(Tracker.Error) -> Tracker.User? {
        throw .notSupported("currentUser()")
    }
}
