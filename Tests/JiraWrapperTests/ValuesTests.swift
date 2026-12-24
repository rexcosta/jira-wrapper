import Foundation
import Testing
@testable import JiraWrapper

/// Values from the caller are checked before anything runs: acli splits some at commas, and reads some as options.
@Suite struct ValuesTests {
    @Test func anIDIsDigits() throws {
        #expect(try Checked.id("10042") == "10042")
        #expect(try Checked.id(1013) == "1013")
    }

    @Test(arguments: ["", "1,2", "-5", "12a", "１２", " 12", "1\u{301}2"])
    func anIDInAnotherFormIsNotFound(id: String) {
        #expect(throws: Tracker.Error.notFound) { try Checked.id(id) }
    }

    @Test(arguments: [0, -1])
    func aNumberIDBelowOneIsNotFound(id: Int) {
        #expect(throws: Tracker.Error.notFound) { try Checked.id(id) }
    }
}
