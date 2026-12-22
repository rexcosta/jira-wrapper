import Foundation

/// What running `acli` can throw. The typed clients turn it into `Tracker.Error`.
public enum JiraError: Error, Equatable {
    /// `acli` is not on this Mac.
    case notInstalled
    case loggedOut
    /// No answer in time. Jira may have done what it was asked.
    case timedOut
    /// Jira has no such item, or this account can't see it.
    case notFound
    /// acli needed a terminal to ask the person something, and had none.
    case needsTerminal
    /// acli's reason, or the first line it printed about the failure.
    case failed(String)

    /// Words an app can show to people.
    public var message: String {
        switch self {
        case .notInstalled: "The Atlassian CLI (acli) is not installed"
        case .loggedOut: "acli is not logged in"
        case .timedOut: "Jira took too long to answer"
        case .notFound: "Jira has no such item, or this account can't see it"
        case .needsTerminal: "acli needed a terminal to ask a question"
        case .failed(let message): message
        }
    }

    /// Whether nothing can be read until the person sets up `acli`.
    public var isSetupProblem: Bool { self == .notInstalled || self == .loggedOut }
}

/// Runs the Atlassian CLI, `acli`. The login stays with `acli`, which keeps the token: this never sees it.
public struct JiraCLI: Sendable {
    /// acli prints "✓" and "✗" in its answers: they must come without color codes.
    static let environment = ["NO_COLOR": "1"]

    let runner: any CommandRunner
    private let locateExecutable: @Sendable () -> String?
    /// What this CLI was built with. With a runner of your own, the runner decides about the terminal.
    public let settings: Jira.Settings

    /// An `acli` that `runner` runs and `locate` finds, such as a stub in tests. The runner decides about the terminal,
    /// so `settings.usesTerminal` only tells `logIn` whether acli may ask for the site.
    public init(runner: any CommandRunner, locate: @escaping @Sendable () -> String?, settings: Jira.Settings = .defaults) {
        self.runner = runner
        self.locateExecutable = locate
        self.settings = settings
    }

    /// The `acli` installed on this Mac, with these settings (see `Jira.Settings`).
    public init(settings: Jira.Settings = .defaults) {
        self.init(
            runner: ProcessRunner(environment: Self.environment, usesTerminal: settings.usesTerminal),
            locate: {
                Self.locate(
                    path: ProcessInfo.processInfo.environment["PATH"] ?? "", home: NSHomeDirectory(),
                    isExecutable: FileManager.default.isExecutableFile(atPath:)
                )
            },
            settings: settings
        )
    }

    /// An app started from the Finder doesn't get the shell's PATH, so the folders that package managers use are
    /// searched too.
    public static func locate(path: String, home: String, isExecutable: (String) -> Bool) -> String? {
        let usual = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "\(home)/.local/bin", "\(home)/bin"]
        return (path.split(separator: ":").map(String.init) + usual).map { "\($0)/acli" }.first(where: isExecutable)
    }

    /// Whether this Mac has `acli`. Looks at the disk only, so it can be asked at any time.
    public var isInstalled: Bool { locateExecutable() != nil }

    // MARK: Running acli

    /// Runs `acli` with these arguments, such as `["jira", "workitem", "view", "TEAM-1"]`, and returns what it printed.
    /// The arguments are acli's own, so code that uses this changes if the package moves to another tool. Without a
    /// `timeout`, it uses the settings' `timeout`. A time under 1 second, or NaN, is 1 second.
    public func run(_ arguments: [String], timeout: TimeInterval? = nil) async throws -> Data {
        try output(of: await execute(arguments, timeout: timeout ?? settings.timeout))
    }

    func execute(_ arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        guard let executable = locateExecutable() else { throw JiraError.notInstalled }

        do {
            // At least 1 second (`asTimeLimit`) here too: a runner of your own gets what `ProcessRunner` would use.
            return try await runner.run(executable, arguments, timeout: timeout.asTimeLimit)
        } catch CommandError.timedOut {
            throw JiraError.timedOut
        } catch let error as CancellationError {
            throw error
        } catch {
            throw JiraError.failed(error.localizedDescription)
        }
    }

    /// What `acli` printed, or the error that its exit code and its words mean. A change that Jira refused can exit
    /// with 0: then a line that starts with "✗", or a `--json` result without success, says so.
    func output(of result: CommandResult) throws -> Data {
        let printed = String(decoding: result.stdout, as: UTF8.self)

        guard result.exitCode == 0 else {
            if Self.askedForATerminal(result.stderr) { throw JiraError.needsTerminal }
            throw Self.error(for: Self.reason(in: result, printed: printed))
        }
        if let line = (Self.lines(of: result.stderr) + Self.lines(of: printed)).first(where: { $0.hasPrefix("✗") }) {
            throw Self.error(for: Self.withoutMark(line))
        }
        if let refusal = Self.refusal(in: result.stdout) {
            throw Self.error(for: refusal)
        }
        return result.stdout
    }

    /// The JSON in what acli printed: the output from the first line that starts with "{" or "[", so that a notice
    /// before the JSON is skipped. The whole output when no line does.
    static func jsonPart(of output: Data) -> Data {
        var lineStart = output.startIndex
        while lineStart < output.endIndex {
            if output[lineStart] == UInt8(ascii: "{") || output[lineStart] == UInt8(ascii: "[") {
                return Data(output[lineStart...])
            }
            guard let lineEnd = output[lineStart...].firstIndex(of: UInt8(ascii: "\n")) else { break }
            lineStart = lineEnd + 1
        }
        return output
    }

    // MARK: Reading failures

    /// The words of a failure: the first line of standard error that starts with "✗", or else its first line that
    /// isn't blank. When those words only say "command execution failed", acli printed the reason on standard output.
    private static func reason(in result: CommandResult, printed: String) -> String {
        let lines = lines(of: result.stderr)
        guard let line = lines.first(where: { $0.hasPrefix("✗") }) ?? lines.first else {
            return "acli exited with code \(result.exitCode)"
        }
        let reason = withoutMark(line)
        if reason == "command execution failed", let detail = Self.lines(of: printed).first {
            return withoutMark(detail)
        }
        return reason
    }

    /// The error that acli's words mean. Letter case doesn't count, and the first match wins.
    private static func error(for reason: String) -> JiraError {
        let words = reason.lowercased()
        if askedForATerminal(words) { return .needsTerminal }
        if words.contains("unauthorized") || words.contains("auth login") { return .loggedOut }
        // "failed to parse JQL query: issue does not exist …" is about the query, not about a missing item.
        if words.hasPrefix("failed to parse jql") { return .failed(reason) }
        let missing = ["does not exist", "could not be found", "could not find", "not available to you", "not found"]
        if missing.contains(where: words.contains) { return .notFound }
        return .failed(reason)
    }

    /// Whether acli, or a program it started, wanted to ask the person something and found no terminal. acli is
    /// written in Go, which says "device not configured" in lowercase; macOS says it with a capital D.
    private static func askedForATerminal(_ text: String) -> Bool {
        let text = text.lowercased()
        return text.contains("/dev/tty") || text.contains("device not configured")
    }

    /// The words of a change that Jira refused, from the results that `--json` prints. nil when the output isn't such
    /// a result, or when the change worked. Only an object is read, so a long list is never decoded twice.
    private static func refusal(in output: Data) -> String? {
        let json = jsonPart(of: output)
        guard json.first == UInt8(ascii: "{"),
            let answer = try? JSONDecoder().decode(ChangeResults.self, from: json),
            answer.results != nil || answer.successCount != nil
        else { return nil }

        let failures = (answer.results ?? []).filter { $0.status?.uppercased() == "FAILURE" }
        guard answer.successCount == 0 || !failures.isEmpty else { return nil }
        let messages = failures.compactMap { $0.message?.trimmingCharacters(in: .whitespacesAndNewlines) }
        return messages.first(where: { !$0.isEmpty }) ?? "Jira refused the change"
    }

    /// Whether what a change printed with `--json` says that it worked: `successCount` is 1 or more, or a result's
    /// status is "SUCCESS". No answer, an answer with text after it, or a status this reader doesn't know doesn't count
    /// as done.
    static func confirmsChange(_ output: Data) -> Bool {
        let json = jsonPart(of: output)
        guard json.first == UInt8(ascii: "{"), let answer = try? JSONDecoder().decode(ChangeResults.self, from: json) else {
            return false
        }
        return (answer.successCount ?? 0) >= 1 || (answer.results ?? []).contains { $0.status?.uppercased() == "SUCCESS" }
    }

    /// The lines of `text` that aren't blank, without the spaces around them. Only "\n" ends a line: Go's JSON encoder
    /// leaves other line breaks, such as U+0085, inside strings, so a work item's text could otherwise start a line
    /// that looks like a failure.
    private static func lines(of text: String) -> [String] {
        text.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// A line without acli's mark of a failure: "✗ Error: ", "✗ Failure: " or "✗ ".
    private static func withoutMark(_ line: String) -> String {
        let mark = ["✗ Error: ", "✗ Failure: ", "✗ "].first(where: line.hasPrefix) ?? ""
        return String(line.dropFirst(mark.count)).trimmingCharacters(in: .whitespaces)
    }
}

/// What `--json` prints for a change: a result per work item, and how many worked.
private struct ChangeResults: Decodable {
    struct Result: Decodable {
        var status: String?
        var message: String?
    }

    var results: [Result]?
    var successCount: Int?
}

// MARK: JSON and the login

extension JiraCLI {
    /// Runs `acli` with `--json` added, and decodes what it printed, with Jira's dates. The arguments are acli's own, as
    /// for `run`. A notice before the JSON is skipped. Throws the `DecodingError` that says what couldn't be read.
    public func json<T: Decodable>(_ arguments: [String], timeout: TimeInterval? = nil) async throws -> T {
        let output = try await run(arguments + ["--json"], timeout: timeout)
        return try Self.decoder.decode(T.self, from: Self.jsonPart(of: output))
    }

    /// Logs `acli` in through the browser, and returns once the person is done. `site`: the one to finish with,
    /// "mysite.atlassian.net". Without a site, acli asks which in the terminal: with `usesTerminal` off, that throws
    /// `needsTerminal`, and nothing runs. acli keeps the token.
    public func logIn(site: String?) async throws {
        guard site != nil || settings.usesTerminal else { throw JiraError.needsTerminal }
        let arguments = ["jira", "auth", "login", "--web"] + (site.map { ["--site", $0] } ?? [])
        _ = try await run(arguments, timeout: settings.loginTimeout)
    }

    /// Decodes acli's JSON, with Jira's dates: "2024-11-15T12:18:27.546-0400", with "+0200" or "Z", and with or without
    /// the milliseconds.
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        let jiraDate = Date.ISO8601FormatStyle(timeZoneSeparator: .omitted, includingFractionalSeconds: true)
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = try? jiraDate.parse(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "\"\(text)\" is not a date in Jira's form")
            }
            return date
        }
        return decoder
    }
}
