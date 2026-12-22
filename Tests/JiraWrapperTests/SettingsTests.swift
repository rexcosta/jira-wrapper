import Foundation
import Testing
@testable import JiraWrapper

@Suite struct SettingsTests {
    @Test func theDefaultsAreTheDesignsLimits() {
        let defaults = Jira.Settings.defaults
        #expect(defaults == Jira.Settings())
        #expect(!defaults.usesTerminal)
        #expect([defaults.timeout, defaults.pagingTimeout, defaults.loginTimeout] == [30, 120, 600])
    }

    @Test func aTimeUnderOneSecondIsOneSecond() {
        var settings = Jira.Settings(timeout: 0, pagingTimeout: .nan, loginTimeout: -5)
        #expect([settings.timeout, settings.pagingTimeout, settings.loginTimeout] == [1, 1, 1])
        settings.timeout = 0.5
        settings.pagingTimeout = -.infinity
        settings.loginTimeout = .nan
        #expect([settings.timeout, settings.pagingTimeout, settings.loginTimeout] == [1, 1, 1])
        settings.pagingTimeout = .infinity
        settings.loginTimeout = 1.5
        #expect([settings.pagingTimeout, settings.loginTimeout] == [.infinity, 1.5])
    }

    @Test func aCallUsesTheSettingsUnlessItGivesALimit() async throws {
        let acli = StubACLI()
        let cli = JiraCLI(runner: acli, locate: { "/bin/acli" }, settings: Jira.Settings(timeout: 5))
        _ = try await cli.run(["jira", "auth", "status"])
        _ = try await cli.run(["jira", "auth", "status"], timeout: 7)
        _ = try await cli.run(["jira", "auth", "status"], timeout: 0)
        #expect(acli.calls.map(\.timeout) == [5, 7, 1])
    }

    @Test func theCLIKeepsItsSettings() {
        let settings = Jira.Settings(usesTerminal: true, loginTimeout: 1800)
        #expect(Jira(settings: settings).cli.settings == settings)
        #expect(JiraCLI(settings: settings).settings == settings)
        #expect(StubACLI().cli.settings == .defaults)
    }
}
