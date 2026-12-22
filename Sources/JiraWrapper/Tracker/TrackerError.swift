extension Tracker {
    /// What every method of the `Tracker` protocols throws. Inside `extension Tracker`, `Error` is this type. It has
    /// `Forge.Error`'s cases, so an app that also uses gh-wrapper can handle both alike.
    public enum Error: Swift.Error, Equatable {
        /// The tool behind the client is missing (`acli` for Jira).
        case notInstalled
        case loggedOut
        /// No answer in time: the tracker may still have done what it was asked.
        case timedOut
        /// No such item, or the account can't see it.
        case notFound
        /// The tool needed a terminal to ask the person something, and had none.
        case needsTerminal
        /// A method added later that this client doesn't implement. Names the method.
        case notSupported(String)
        /// The task was cancelled.
        case cancelled
        /// Anything else: the tracker's words, and the error underneath when there is one
        /// (the `JiraError`, or the `DecodingError` that says which field could not be read).
        case failed(String, underlying: (any Swift.Error)? = nil)

        /// Words an app can show to people.
        public var message: String {
            switch self {
            case .notInstalled: "A tool this app needs is not installed"
            case .loggedOut: "Not logged in"
            case .timedOut: "The server took too long to answer"
            case .notFound: "Not found, or this account can't see it"
            case .needsTerminal: "A tool needed a terminal to ask a question"
            case .notSupported(let method): "\(method) is not supported"
            case .cancelled: "Cancelled"
            case .failed(let message, _): message
            }
        }

        /// Whether nothing can be read until the person installs the tool and logs in.
        public var isSetupProblem: Bool { self == .notInstalled || self == .loggedOut }

        /// Compares the case and the message. `underlying` is left out: errors can't be compared.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case (.notInstalled, .notInstalled), (.loggedOut, .loggedOut), (.timedOut, .timedOut), (.notFound, .notFound),
                 (.needsTerminal, .needsTerminal), (.cancelled, .cancelled):
                true
            case (.notSupported(let a), .notSupported(let b)), (.failed(let a, _), .failed(let b, _)):
                a == b
            default:
                false
            }
        }
    }
}
