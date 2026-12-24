import Foundation

/// The generic part of the API: the models, the inputs and the protocols, with names that are not tied to Jira.
/// "Tracker" is the usual word for tools like Jira, Linear and YouTrack.
public enum Tracker {}

extension Tracker {
    /// A work item's key: its project's key and its number, "TEAM-123".
    public struct WorkItemKey: Hashable, Sendable, Comparable, CustomStringConvertible, ExpressibleByStringLiteral {
        /// "TEAM": letters, digits and "_", starting with a letter.
        public var project: String
        public var number: Int

        public init(project: String, number: Int) {
            self.project = project
            self.number = number
        }

        /// "TEAM-123"; nil when the text is not in that form. The project is an ASCII letter, then ASCII letters,
        /// digits or "_". The number is 1 or more, without a sign or a leading zero.
        public init?(_ text: String) {
            guard let match = text.wholeMatch(of: /([A-Za-z][A-Za-z0-9_]*)-([1-9][0-9]*)/), let number = Int(match.2) else {
                return nil
            }
            self.init(project: String(match.1), number: number)
        }

        /// A literal that is not "TEAM-123" is a programming error: it stops the app.
        public init(stringLiteral text: String) {
            guard let key = Self(text) else { preconditionFailure("\"\(text)\" is not a work item key, such as TEAM-123") }
            self = key
        }

        /// "TEAM-123", with the letters as given.
        public var description: String { "\(project)-\(number)" }

        /// Keys are compared as Jira compares them: letter case doesn't count.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.number == rhs.number && lhs.project.uppercased() == rhs.project.uppercased()
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(project.uppercased())
            hasher.combine(number)
        }

        /// By project, then by number: TEAM-9 comes before TEAM-10.
        public static func < (lhs: Self, rhs: Self) -> Bool {
            let (left, right) = (lhs.project.uppercased(), rhs.project.uppercased())
            return left == right ? lhs.number < rhs.number : left < right
        }
    }

    /// An account on the tracker.
    public struct User: Sendable, Hashable, Identifiable {
        /// Jira's account ID, which never changes.
        public let id: String
        /// The name the tracker shows.
        public let name: String
        /// nil when the account hides it: often.
        public let email: String?

        public init(id: String, name: String, email: String?) {
            self.id = id
            self.name = name
            self.email = email
        }
    }

    /// Who gets a work item.
    public enum Assignee: Sendable, Hashable {
        /// The account that is logged in.
        case me
        /// The project's default assignee, which may be no one.
        case projectDefault
        /// An account, by its ID or its email.
        case user(String)
        /// No one.
        case nobody
    }

    /// Where a work item is in its workflow.
    public struct Status: Sendable, Hashable {
        /// The groups every workflow sorts its statuses into. Jira's "No category" counts as `toDo`.
        public enum Category: Sendable, Hashable { case toDo, inProgress, done }

        /// As the workflow names it: "To Do", "In Review", "Done", …
        public let name: String
        public let category: Category

        public init(name: String, category: Category) {
            self.name = name
            self.category = category
        }
    }
}
