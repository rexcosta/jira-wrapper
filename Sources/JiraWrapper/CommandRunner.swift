import Foundation
import Subprocess
import System

public struct CommandResult: Sendable {
    public var exitCode: Int32
    public var stdout: Data
    public var stderr: String

    public init(exitCode: Int32, stdout: Data = Data(), stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum CommandError: Error, Equatable {
    case timedOut
}

/// Starts a command and waits for it: a process in the app, a stub in tests.
public protocol CommandRunner: Sendable {
    /// `onErrorLine` gets each line of standard error as soon as the command prints it.
    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult
}

extension CommandRunner {
    public func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await run(executable, arguments, timeout: timeout, onErrorLine: { _ in })
    }
}

extension TimeInterval {
    /// A time limit of at least 1 second. A shorter one, 0, a negative one or NaN becomes 1 second: it would end a
    /// command at once, never end it, or crash. `.infinity` stays: no limit.
    var asTimeLimit: TimeInterval { self >= 1 ? self : 1 }
}

/// Runs a command with swift-subprocess. A time limit under 1 second, or NaN, is 1 second, and `.infinity` means no
/// limit.
public struct ProcessRunner: CommandRunner {
    /// About 30 years: longer timeouts never end.
    private static let longestTimeout: TimeInterval = 1e9

    private let environment: Environment
    /// Whether commands share the app's terminal.
    public let usesTerminal: Bool

    /// `environment` is added to the app's own.
    ///
    /// With `usesTerminal` off, each command starts in a session of its own, without the app's terminal: a program
    /// that would ask the person something there fails at once instead of waiting, and a command that is cancelled or
    /// times out is stopped with the programs it started. With it on, commands share the app's terminal, if it has
    /// one: a program can ask there, and Ctrl-C in it stops the commands too; a cancelled command is stopped alone.
    public init(environment: [String: String] = [:], usesTerminal: Bool = false) {
        var added: [Environment.Key: String?] = [:]
        for (name, value) in environment {
            // Only the signature of `init?(rawValue:)` can fail: any name makes a key.
            added[Environment.Key(rawValue: name)!] = value
        }
        self.environment = .inherit.updating(added)
        self.usesTerminal = usesTerminal
    }

    public func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        let timeout = timeout.asTimeLimit
        return try await withThrowingTaskGroup(of: CommandResult?.self) { group in
            group.addTask { try await launch(executable, arguments, onErrorLine: onErrorLine) }
            // `Task.sleep` crashes on a timeout too long to count, such as `.infinity`: that one never ends.
            if timeout < Self.longestTimeout {
                group.addTask {
                    try await Task.sleep(for: .seconds(timeout))
                    return nil  // The time is up.
                }
            }
            // The first to finish wins, and the other is cancelled: a cancelled command is stopped.
            defer { group.cancelAll() }

            guard let result = try await group.next() ?? nil else { throw CommandError.timedOut }
            return result
        }
    }

    private func launch(
        _ executable: String, _ arguments: [String], onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        // A task cancelled before the command starts runs nothing.
        try Task.checkCancellation()

        var options = PlatformOptions()
        // A session of its own has no terminal: opening /dev/tty fails ("Device not configured").
        options.createSession = !usesTerminal
        // A cancelled command gets SIGTERM, and SIGKILL if it still runs 2 seconds later. In a session of its own, it
        // leads its own process group, so the programs it started (ssh, a hook) get them too. With the terminal, the
        // group is the app's own: only the command gets them, and Ctrl-C in the terminal reaches the rest.
        options.teardownSequence = [.gracefulShutDown(toProcessGroup: !usesTerminal, allowedDurationToNextStep: .seconds(2))]

        do {
            let result = try await Subprocess.run(
                .path(FilePath(executable)), arguments: Arguments(arguments), environment: environment,
                platformOptions: options, input: .none, output: .sequence, error: .sequence
            ) { execution in
                // Both pipes are read at once: a full pipe nobody reads would block the process.
                async let errors = execution.standardError.collect(onLine: onErrorLine)
                let output = try await execution.standardOutput.collect()
                return try await (output, errors)
            }
            // A cancelled command is stopped, but what it printed until then still comes back.
            try Task.checkCancellation()

            let (output, errors) = result.closureResult
            return CommandResult(
                exitCode: result.terminationStatus.code, stdout: output, stderr: String(decoding: errors, as: UTF8.self)
            )
        } catch let error as SubprocessError {
            throw SubprocessFailure(error: error)
        }
    }
}

/// Says in words what went wrong: for a `SubprocessError`, Foundation shows only its type and a number.
private struct SubprocessFailure: LocalizedError {
    var error: SubprocessError
    var errorDescription: String? { error.description }
}

extension TerminationStatus {
    /// The exit code or, for a command stopped by a signal, the signal: what Foundation's `Process` gave.
    fileprivate var code: Int32 {
        switch self {
        case .exited(let code), .signaled(let code): code
        }
    }
}

extension SubprocessOutputSequence {
    /// Reads until the other side closes.
    fileprivate func collect() async throws -> Data {
        var data = Data()
        for try await buffer in self {
            buffer.withUnsafeBytes { data.append(contentsOf: $0) }
        }
        return data
    }

    /// Reads until the other side closes, handing over each line once it is complete.
    fileprivate func collect(onLine: (String) -> Void) async throws -> Data {
        var data = Data()
        var lineStart = data.startIndex

        for try await buffer in self {
            var searchStart = data.endIndex
            buffer.withUnsafeBytes { data.append(contentsOf: $0) }
            while let lineEnd = data[searchStart...].firstIndex(of: UInt8(ascii: "\n")) {
                onLine(String(decoding: data[lineStart..<lineEnd], as: UTF8.self))
                lineStart = lineEnd + 1
                searchStart = lineStart
            }
        }
        if lineStart < data.endIndex {
            onLine(String(decoding: data[lineStart...], as: UTF8.self))
        }

        return data
    }
}
