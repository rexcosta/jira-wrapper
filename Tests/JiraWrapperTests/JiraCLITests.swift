import Foundation
import Testing
@testable import JiraWrapper

@Suite struct LocateTests {
    @Test func thePathWinsOverTheUsualFolders() {
        let installed: Set = ["/custom/bin/acli", "/opt/homebrew/bin/acli"]
        #expect(JiraCLI.locate(path: "/usr/bin:/custom/bin", home: "/Users/x", isExecutable: installed.contains) == "/custom/bin/acli")
    }

    @Test(arguments: ["/opt/homebrew/bin/acli", "/usr/local/bin/acli", "/opt/local/bin/acli", "/Users/x/.local/bin/acli", "/Users/x/bin/acli"])
    func anAppWithoutTheShellPathStillFindsACLI(installed: String) {
        #expect(JiraCLI.locate(path: "/usr/bin:/bin", home: "/Users/x", isExecutable: { $0 == installed }) == installed)
    }

    @Test func noACLIIsNil() {
        #expect(JiraCLI.locate(path: "/usr/bin", home: "/Users/x", isExecutable: { _ in false }) == nil)
    }
}

@Suite struct RunTests {
    /// A change that acli answers with `result`.
    private func transition(answering result: CommandResult) async throws -> Data {
        let acli = StubACLI()
        acli.answer = { result }
        return try await acli.cli.run(["jira", "workitem", "transition", "--key", "TEAM-1", "--status", "Done", "--yes", "--json"])
    }

    private let refusal = #"{"results":[{"id":"TEAM-1","status":"FAILURE","message":"No allowed transitions found for given status"}],"totalCount":1,"successCount":0}"#

    @Test func theCommandGoesToACLIAsGiven() async throws {
        let acli = StubACLI()
        acli.answer = { .output("done") }
        let arguments = ["jira", "workitem", "comment", "create", "--key", "TEAM-1", "--body", "-it's \"done\"\nThanks"]
        #expect(String(decoding: try await acli.cli.run(arguments), as: UTF8.self) == "done")
        #expect(acli.calls == [StubACLI.Call(executable: "/bin/acli", arguments: arguments, timeout: 30)])
    }

    @Test(arguments: [
        (CommandResult.loggedOut, JiraError.loggedOut),
        (.error("unauthorized: use 'acli [product] auth login' to authenticate"), .loggedOut),
        (.error("Issue does not exist or you do not have permission to see it."), .notFound),
        (.error("failed to parse JQL query: issue does not exist or you do not have permission to see it."),
         .failed("failed to parse JQL query: issue does not exist or you do not have permission to see it.")),
        (.error("failed to fetch work item details"), .failed("failed to fetch work item details")),
        (.error("argument [key] is required"), .failed("argument [key] is required")),
        (.error("open /dev/tty: device not configured"), .needsTerminal),
        (CommandResult(exitCode: 1, stderr: "Tip: Teamwork Graph CLI (twg) is now the recommended Atlassian CLI.\n✗ Error: failed to parse JQL\n"),
         .failed("failed to parse JQL")),
        (CommandResult(exitCode: 1, stderr: "\nsomething broke\n"), .failed("something broke")),
        (CommandResult(exitCode: 2), .failed("acli exited with code 2")),
    ])
    func eachFailureSaysWhatWentWrong(result: CommandResult, expected: JiraError) async {
        let acli = StubACLI()
        acli.answer = { result }
        await #expect(throws: expected) { try await acli.cli.run(["jira", "workitem", "view", "TEAM-1"]) }
    }

    @Test func whenACLIOnlySaysTheCommandFailedTheReasonIsOnStandardOutput() async {
        let result = CommandResult(
            exitCode: 1, stdout: Data("Field 'labels' cannot be set. It is not on the appropriate screen, or unknown.\n".utf8),
            stderr: "✗ Error: command execution failed\n"
        )
        await #expect(throws: JiraError.failed("Field 'labels' cannot be set. It is not on the appropriate screen, or unknown.")) {
            try await transition(answering: result)
        }
    }

    @Test func aFailureLineIsAFailureEvenWithAnExitCodeOfZero() async {
        let result = CommandResult.output(
            "✗ Failure: NOPE-99999 can't be transitioned: Issue does not exist or you do not have permission to see it.\n"
        )
        await #expect(throws: JiraError.notFound) { try await transition(answering: result) }
    }

    @Test func aRefusedChangeThatExitsWithZeroFails() async {
        await #expect(throws: JiraError.failed("No allowed transitions found for given status")) {
            try await transition(answering: .output(refusal))
        }
    }

    @Test func aRefusedChangeAfterANoticeStillFails() async {
        let result = CommandResult.output("Tip: Teamwork Graph CLI (twg) is now the recommended Atlassian CLI.\n" + refusal)
        await #expect(throws: JiraError.failed("No allowed transitions found for given status")) {
            try await transition(answering: result)
        }
    }

    @Test func noSuccessWithoutAReasonIsARefusal() async {
        await #expect(throws: JiraError.failed("Jira refused the change")) {
            try await transition(answering: .output(#"{"results":[],"totalCount":1,"successCount":0}"#))
        }
    }

    @Test func aChangeThatWorkedGivesWhatACLIPrinted() async throws {
        let text = #"{"results":[{"id":"TEAM-1","status":"SUCCESS","message":"Work item TEAM-1 transitioned"}],"totalCount":1,"successCount":1}"#
        #expect(try await transition(answering: .output(text)) == Data(text.utf8))
    }

    @Test func aCommandThatTakesTooLongTimesOut() async {
        let acli = StubACLI()
        acli.answer = { throw CommandError.timedOut }
        await #expect(throws: JiraError.timedOut) { try await acli.cli.run(["jira", "workitem", "view", "TEAM-1"]) }
    }

    @Test func aCancelledCommandStaysCancelled() async {
        let acli = StubACLI()
        acli.answer = { throw CancellationError() }
        await #expect(throws: CancellationError.self) { try await acli.cli.run(["jira", "workitem", "view", "TEAM-1"]) }
    }

    @Test func aMacWithoutACLIRunsNothing() async {
        let acli = StubACLI()
        let cli = JiraCLI(runner: acli, locate: { nil })
        #expect(!cli.isInstalled)
        await #expect(throws: JiraError.notInstalled) { try await cli.run(["jira", "auth", "status"]) }
        #expect(acli.calls.isEmpty)
    }

    @Test func eachErrorKeepsItsText() {
        #expect(JiraError.notInstalled.message == "The Atlassian CLI (acli) is not installed")
        #expect(JiraError.loggedOut.message == "acli is not logged in")
        #expect(JiraError.timedOut.message == "Jira took too long to answer")
        #expect(JiraError.notFound.message == "Jira has no such item, or this account can't see it")
        #expect(JiraError.needsTerminal.message == "acli needed a terminal to ask a question")
        #expect(JiraError.failed("Something went wrong").message == "Something went wrong")
        let errors: [JiraError] = [.notInstalled, .loggedOut, .timedOut, .notFound, .needsTerminal, .failed("x")]
        #expect(errors.map(\.isSetupProblem) == [true, true, false, false, false, false])
    }

    @Test(arguments: [false, true])
    func theLiveCLITurnsOffColorsAndUsesTheTerminalOnlyWhenAsked(usesTerminal: Bool) throws {
        #expect(JiraCLI.environment == ["NO_COLOR": "1"])
        let settings = Jira.Settings(usesTerminal: usesTerminal)
        #expect(try #require(JiraCLI(settings: settings).runner as? ProcessRunner).usesTerminal == usesTerminal)
        #expect(try #require(Jira(settings: settings).cli.runner as? ProcessRunner).usesTerminal == usesTerminal)
    }
}
