# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

Use Xcode's toolchain for every build and test. `xcode-select` points at the Command Line Tools, where SwiftPM can't find Swift Testing's `TestingMacros` plugin, so the test targets don't compile there. That failure is not a code bug.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build --build-tests                                                 # everything, tests included
swift test                                                                # all tests
swift test --filter WorkItemReadTests                                     # one suite
swift test --filter 'WorkItemReadTests/getReadsEveryFieldAndTheDetails'   # one test
```

The live tests, `LiveTests`, run only when `JIRA_WRAPPER_LIVE_PROJECT=KEY` is set. They need `acli`, logged in, and they create, change and delete work items in that project. Keep the variable unset, and run them only when the user asks. `JIRA_WRAPPER_LIVE_STATUS` names a status a new work item can move to ("In Progress" by default), `JIRA_WRAPPER_LIVE_SLOW=1` adds the test with 101 comments, and `JIRA_WRAPPER_LIVE_ATTACHMENTS` names a work item with a file, whose attachments are read.

## Architecture

A Swift package for macOS 14+, in Swift 6 language mode: every public type is `Sendable`, and the typed APIs use typed throws. It has one target and product, `JiraWrapper`, and the test target `JiraWrapperTests`.

The command runner is part of `JiraWrapper` (`CommandRunner.swift`): the `CommandRunner` protocol and `ProcessRunner` (swift-subprocess). Every command goes through a `CommandRunner`, which gives timeouts, cancellation and the test stub. The runner isn't a target of its own: SwiftPM refuses an app that uses two packages with a target of the same name, and gh-wrapper has a `CommandRunning` target.

### JiraWrapper has two layers

- **Generic: `JiraCLI`** (`JiraCLI.swift`, `Settings.swift`). `run`, `json` and `logIn`. It throws an untyped `JiraError`, which `output(of:)` reads from acli's exit code and words.
- **Typed:** `Sources/JiraWrapper/Tracker/` is the public API, in the `Tracker` namespace, with names not tied to Jira: models, `WorkItemKey`, `Tracker.Error`, and one small protocol per area (`Tracker.WorkItemsClient`, …). `Sources/JiraWrapper/Jira/` has the acli-backed types (`JiraWorkItems`, …). They are internal: the factory `Jira` gives each area as `any Tracker.<Area>Client`.

An acli-backed method:

- wraps its body in `withTrackerErrors { }`, which turns `JiraError`, `DecodingError` and `CancellationError` into `Tracker.Error`. A method that catches errors itself (`isAuthenticated`, `currentLogin`, `logOut`) must let `.cancelled` through. The one exception: once the command of `create` or `update` worked, any later failure, a cancel too, is `failed("KEY was created, but …")` or `failed("KEY was changed, but …")`, so that an app doesn't make a second work item;
- checks values before anything runs, with `Checked` (`Jira/Values.swift`): keys again with `WorkItemKey(key.description)`, project keys, labels, users, and IDs. An ID that Jira gave is ASCII digits, and a board's or a sprint's is 1 or more. An account ID in a query is ASCII letters, digits, ":", "-" and "_", because a double quote would change the query. A key or an ID in another form throws `notFound`, because a key that starts with "-" would be an option, and acli splits "1,2" into two IDs;
- passes `--json` wherever the command has it, because a refused change can exit with 0. `output(of:)` reads the results, and a change counts as done only with acli's word of success (`JiraCLI.confirmsChange`, or `confirmedChange` in `Jira/Reading.swift`): anything else is `failed("Jira's answer could not be read, so the change may not have been made")`. When the answer to `create` can't be read, the error says that a work item was probably created. `comment create` may answer with the new comment instead, which has an ID. The changes without `--json` (comment update and delete, link create and delete, attachment delete, add-favourite) count as done when acli exits with 0 and prints no "✗" line;
- reads and changes through `Jira/Reading.swift`: `read` and `readWithSite` run a read once more after vague words, and `change` never runs again. A list passes `listing(limit:)`'s flags, and is cut to `limit`. `comments.list` keeps the newest, because Jira sends only the newest 100;
- reads a list with `JiraCLI.items(_:under:in:)` (`Jira/Pages.swift`): acli prints one JSON document per page, back to back, as a bare array or as an object that holds the items (`values`, `sprints`, `issues`). One document, such as `view`'s, is read with `JiraCLI.decode`. A missing list field, such as `comment` in `view --fields comment`, throws: nothing was read. A list that says how many items it has in all (`total`, read with `itemsAndTotal`) and comes back with fewer than the limit asks for throws too, rather than return a short list: a sprint's work items, and the comments that `view` holds;
- sends descriptions and comments as ADF that the package made (`ADF.document(for:)`), never as text: acli reads text that looks like JSON as ADF. `comment update` takes it in a file (`--body-adf`), in the person's temporary folder, readable only by them, and removed after the command whatever happens;
- builds URLs from the site that `auth status` gives, run at the same time as the command (`withSite`), and never from `self`. When only `auth status` failed, it is asked once more. Reads whose models have no URL, such as comments, links, boards and sprints, don't ask for the site;
- asks `auth status` why when acli's words are vague (`explainingVagueFailures`). A read runs once more; a change never does.

To grow the API:

- A method added to an existing protocol gets a default in a protocol extension that throws `.notSupported("<method>")`, so apps' fakes keep compiling.
- Overloads with defaults (a `search` of 30) are extension methods with fewer parameters. One with the requirement's full signature would become its default implementation, and call itself.
- A new error case needs its `message`, an arm in the hand-written `==` (it ignores `underlying`), and its mapping in `Tracker.Error(converting:)`.
- A new limit, such as a timeout, is a field of `Jira.Settings` with today's value as its default, not a `static let`. For a time limit, its `didSet` and the `init` apply `asTimeLimit`, so it is at least 1 second.

### The terminal

`usesTerminal` is off by default in `Jira.Settings` and `ProcessRunner`. Off: each command starts in a session of its own, without a terminal; a program that needed to ask ("/dev/tty", "device not configured") throws `needsTerminal`; `logIn(site: nil)` throws it before anything runs, because acli would ask for the site; and a cancel or a timeout signals the whole process group. On: acli may ask in the app's terminal.

## Rules

- The package never reads, stores or passes on a Jira token: `acli` keeps the login. There is no login with a token.
- Never build a command from a string or run it through a shell: arguments go to `acli` one by one.
- No singletons: no `static let shared`, `live` or `default` instance of a client or runner. Callers build `Jira()` or `JiraCLI()` and pass them in. Plain constants, such as `Jira.Settings.defaults`, are fine.
- Public names don't name the tool: `JiraError.notInstalled` and `JiraCLI.locate`, not `acliMissing` and `locateACLI`.
- Keep `README.md` and the design in step with changes to public behavior.
- Doc comments, the README and the design use short, plain sentences that say what a thing does and why. Write new ones the same way.

## Tests

Swift Testing (`@Suite`, `@Test`, `#expect`), not XCTest. Except the live tests, no test needs `acli` or the network.

- **Clients:** `StubACLI` stands in for `acli`. `jira auth status` gets its `status`, and every other command gets the next of `answers`, then `answer`. Tests check `commands`, the calls other than `auth status`, exactly, with `StubACLI.Call.jira(…)`.
- **Fixtures:** `Tests/JiraWrapperTests/Fixtures/` holds answers in the shapes acli prints, with made-up values. `.fixture("name")` reads one.
- **Cancelling:** each client has its cases in `CancellingTests`: a cancelled task throws `.cancelled`.
- **Use from outside:** `MainActorUseTests` uses the public API only, from the main actor.
- **Live tests:** each one makes its work items with `create`, which records the key at once, also when the create fails after the work item exists. `deletingAfterwards` deletes them at the end, only in the scratch project, and records any it couldn't delete. A call that Jira should refuse goes through `expectRefusal`, which accepts only `notFound` or `failed`. A live test that answers one of the design's checks says which in its doc comment. `LiveHelperTests` checks these helpers over the stub; its five known issues are the issues it expects them to record.

## Docs

These docs are local: `.gitignore` keeps `docs/superpowers/` and `.superpowers/` out of the repository.

- `docs/superpowers/specs/2026-12-20-jira-wrapper-design.md`: the design, with what was decided and why. Read it before changing the public API.
- `docs/superpowers/specs/2026-12-20-jira-wrapper-api-sketch.md`: a copy of the API sketch, with the public declarations and their doc comments. Where it and the design differ, the design counts.
- `docs/superpowers/specs/2026-12-25-mentions-design.md`: the design of 1.1.0: the mentions in comments, and who is logged in.
- `docs/superpowers/plans/`: the plans each step was built from. History: the code and the design are current.
- `.superpowers/sdd/`: ignored working folders of plan runs (ledgers, briefs, logs).

## PRs

- Do not use `git push` for the `main` branch. Make each change in a branch, and send the branch as a PR.
- Before you make a PR, use the `pr-description` agent. Tell the agent which checks you did.
- Show the title and the body from the agent to the user before you make the PR.
- Do not merge a PR. The user merges the PRs.
