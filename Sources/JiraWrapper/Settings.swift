import Foundation

extension Jira {
    /// What a package user can change in the Jira clients, for `Jira(settings:)` and `JiraCLI(settings:)`. Start from
    /// `defaults` and change only what you need. Times are in seconds: a time under 1 second, or NaN, becomes 1 second,
    /// and `.infinity` means no limit.
    public struct Settings: Sendable, Equatable {
        /// Whether `acli` shares the app's terminal, and so may ask there (which site, at login). Off by default: nothing
        /// waits for a person, and a question throws `needsTerminal`. A runner of your own decides about the terminal for
        /// itself: `JiraCLI(runner:locate:settings:)` reads this only to know whether `logIn` may leave the site to acli.
        public var usesTerminal: Bool
        /// For each `acli` command without a limit of its own: 30 seconds by default.
        public var timeout: TimeInterval { didSet { timeout = timeout.asTimeLimit } }
        /// For lists of more than 100 items, and for lists that read every page (a `limit` of `Int.max`): 2 minutes by
        /// default. A search of 200 items takes about 10 seconds.
        public var pagingTimeout: TimeInterval { didSet { pagingTimeout = pagingTimeout.asTimeLimit } }
        /// For `logIn`, which waits for the person in the browser: 10 minutes by default.
        public var loginTimeout: TimeInterval { didSet { loginTimeout = loginTimeout.asTimeLimit } }

        public init(
            usesTerminal: Bool = false, timeout: TimeInterval = 30, pagingTimeout: TimeInterval = 120,
            loginTimeout: TimeInterval = 600
        ) {
            self.usesTerminal = usesTerminal
            self.timeout = timeout.asTimeLimit
            self.pagingTimeout = pagingTimeout.asTimeLimit
            self.loginTimeout = loginTimeout.asTimeLimit
        }

        /// No terminal, and the limits each field names.
        public static let defaults = Settings()
    }
}
