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
