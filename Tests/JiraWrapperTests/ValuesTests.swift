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

    @Test(arguments: [
        "5b10ac8d82e05b22cc7d4ef5", "712020:4a3e6f1c-8d2b-4c5e-9f7a-1b2c3d4e5f60", "qm:7ba3c1f5-0d1e-4f2a-9b3c-5d6e7f8a9b0c:12", "a_b",
    ])
    func anAccountIDIsLettersDigitsAndMarks(id: String) throws {
        #expect(try Checked.account(id) == id)
    }

    /// An account ID goes into a query between double quotes: one of its own would end it early.
    @Test(arguments: ["", "a b", "a\"b", "a\\b", "a*", "ann@example.com", "é", "１２"])
    func anAccountIDInAnotherFormIsNotFound(id: String) {
        #expect(throws: Tracker.Error.notFound) { try Checked.account(id) }
    }
}
