import Foundation

extension Tracker.Error {
    /// What a Jira client throws for an error of `JiraCLI`, of decoding, or of a cancelled task.
    init(converting error: any Swift.Error) {
        switch error {
        case let error as Tracker.Error:
            self = error
        case let error as JiraError:
            switch error {
            case .notInstalled: self = .notInstalled
            case .loggedOut: self = .loggedOut
            case .timedOut: self = .timedOut
            case .notFound: self = .notFound
            case .needsTerminal: self = .needsTerminal
            case .failed(let message): self = .failed(message, underlying: error)
            }
        case is CancellationError:
            self = .cancelled
        case is DecodingError:
            self = .failed("Jira sent an answer this app cannot read", underlying: error)
        default:
            self = .failed(error.localizedDescription, underlying: error)
        }
    }
}

/// Runs `body`, and throws what it throws as a `Tracker.Error`.
@discardableResult
func withTrackerErrors<T>(_ body: () async throws -> T) async throws(Tracker.Error) -> T {
    do {
        return try await body()
    } catch {
        throw Tracker.Error(converting: error)
    }
}
