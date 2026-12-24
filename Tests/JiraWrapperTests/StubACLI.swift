import Foundation
@testable import JiraWrapper

/// Stands in for `acli`. `jira auth status` gets `status`, and every other command gets the next of `answers`, then
/// `answer`. Records each call.
final class StubACLI: CommandRunner, @unchecked Sendable {
    struct Call: Equatable {
        var executable: String
        var arguments: [String]
        var timeout: TimeInterval
    }

    /// The arguments of `acli jira auth status`, which `status` answers.
    static let statusArguments = ["jira", "auth", "status"]

    private let lock = NSLock()
    private var recorded: [Call] = []
    /// What `jira auth status` prints: logged in, until a test changes it.
    var status: @Sendable () throws -> CommandResult = { .loggedIn }
    /// Answers for the other commands, one each, in turn, before `answer` answers the rest.
    var answers: [CommandResult] = []
    var answer: @Sendable () throws -> CommandResult = { CommandResult(exitCode: 0) }

    /// Every call, in the order they came.
    var calls: [Call] { lock.withLock { recorded } }
    /// The calls other than `jira auth status`, in the order they came.
    var commands: [Call] { calls.filter { $0.arguments != Self.statusArguments } }
    /// A CLI over this stub, as if `acli` were installed at /bin/acli.
    var cli: JiraCLI { JiraCLI(runner: self, locate: { "/bin/acli" }) }
    /// The typed clients, over this stub.
    var jira: Jira { Jira(cli: cli) }

    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        let call = Call(executable: executable, arguments: arguments, timeout: timeout)
        if arguments == Self.statusArguments {
            lock.withLock { recorded.append(call) }
            return try status()
        }
        let queued = lock.withLock {
            recorded.append(call)
            return answers.isEmpty ? nil : answers.removeFirst()
        }
        return try queued ?? answer()
    }
}

extension StubACLI.Call {
    /// `/bin/acli jira <arguments>`, with `JiraCLI`'s default time limit unless one is given.
    static func jira(_ arguments: String..., timeout: TimeInterval = 30) -> Self {
        Self(executable: "/bin/acli", arguments: ["jira"] + arguments, timeout: timeout)
    }
}

extension CommandResult {
    /// What `acli jira auth status` prints when it is logged in, in the shape acli 1.3.19 printed.
    static let loggedIn = CommandResult(
        exitCode: 0,
        stdout: Data("✓ Authenticated\n  Site: mysite.atlassian.net\n  Email: ann@example.com\n  Authentication Type: oauth_global\n".utf8)
    )
    /// What it prints without a login.
    static let loggedOut = CommandResult(exitCode: 1, stderr: "✗ Error: unauthorized: use 'acli jira auth login' to authenticate\n")
    /// What it prints when Jira doesn't answer.
    static let offline = CommandResult(exitCode: 1, stderr: "✗ Error: failed to retrieve authenticated status\n")

    /// What acli prints for a command that worked: this text.
    static func output(_ text: String) -> CommandResult { CommandResult(exitCode: 0, stdout: Data(text.utf8)) }

    /// What acli prints for a command that failed with these words.
    static func error(_ words: String) -> CommandResult { CommandResult(exitCode: 1, stderr: "✗ Error: \(words)\n") }
}
