/// Checks of the values that go to acli, made before anything runs. acli splits some values at commas, and reads a bare
/// value that starts with "-" as an option: either way it would act on something other than what the caller named.
enum Checked {
    /// The key's text, or `notFound` when it isn't in the form "TEAM-123": `view` takes the key as a bare argument, so a
    /// key that starts with "-" would be read as an option.
    static func key(_ key: Tracker.WorkItemKey) throws(Tracker.Error) -> String {
        guard let text = Tracker.WorkItemKey(key.description)?.description else { throw .notFound }
        return text
    }

    /// A project's key, or `notFound`: acli would read "TEAM,OPS" as two projects, and `create` would make two work
    /// items.
    static func project(_ project: String) throws(Tracker.Error) -> String {
        guard project.wholeMatch(of: /[A-Za-z][A-Za-z0-9_]*/) != nil else { throw .notFound }
        return project
    }

    /// An ID that Jira gave, such as a comment's or a filter's: ASCII digits only, or `notFound`. acli splits IDs at
    /// commas, so "1,2" would act on two.
    static func id(_ id: String) throws(Tracker.Error) -> String {
        guard !id.isEmpty, id.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) else {
            throw .notFound
        }
        return id
    }

    /// A board's or a sprint's ID: 1 or more, or `notFound`. acli would read "-5" as an option.
    static func id(_ id: Int) throws(Tracker.Error) -> String {
        guard id > 0 else { throw .notFound }
        return String(id)
    }

    /// A person's account ID: ASCII letters, digits, ":", "-" and "_", or `notFound`. It goes into a query between double
    /// quotes, where a double quote or a backslash of its own would change the query.
    static func account(_ id: String) throws(Tracker.Error) -> String {
        guard id.wholeMatch(of: /[A-Za-z0-9:_-]+/) != nil else { throw .notFound }
        return id
    }

    /// Labels: acli splits them at commas and reads double quotes, and Jira refuses spaces.
    static func labels(_ labels: [String]) throws(Tracker.Error) {
        let refused = labels.contains { label in
            label.isEmpty || label.contains { $0.isWhitespace || $0 == "," || $0 == "\"" }
        }
        if refused { throw .failed("A label can't be empty or have a space, a comma or a double quote") }
    }

    /// How acli names an assignee; nil for `.nobody`, which acli removes with `--remove-assignee`. acli would read the
    /// names "default" and "@me" as the other choices, and splits names at commas: such a name is `notFound`.
    static func name(of assignee: Tracker.Assignee) throws(Tracker.Error) -> String? {
        switch assignee {
        case .me: return "@me"
        case .projectDefault: return "default"
        case .nobody: return nil
        case .user(let user):
            guard !user.isEmpty, user != "default", user != "@me", !user.contains(",") else { throw .notFound }
            return user
        }
    }
}
