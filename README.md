# jira-wrapper

A Swift package that runs the [Atlassian CLI](https://developer.atlassian.com/cloud/acli/) (`acli`) for Jira Cloud. It has typed calls for the account, work items, comments, links, attachments, projects, boards and filters, through `Jira()`, and a generic layer that runs any `acli` command, decodes its JSON, logs `acli` in and says what went wrong. The login stays with `acli`, which keeps the token: the package never sees it.

The typed calls have generic names, in the `Tracker` namespace: `Tracker.WorkItem`, `Tracker.WorkItemsClient`, `Tracker.Error`, and so on. Each area is a small protocol, so an app can fake the one it uses.

**Status:** nothing here has run against a real `acli` yet. The commands, and the shapes of `acli`'s answers, come from its help text and from output that other projects captured. So version 1.0.0 may need fixes when it meets a real Jira site. The [live tests](#live-tests) check it against one.

## Requirements

- macOS 14 or later
- Swift 6.2 or later
- `acli` 1.3.43 or later, whose flags the package uses: `brew tap atlassian/homebrew-acli`, then `brew install acli`
- A login on a Jira Cloud site: run `acli jira auth login --web` once in Terminal, or call `account.logIn(site:)`

## What it does

### Typed calls

`Jira()` gives one client per area: `account`, `workItems`, `comments`, `links`, `attachments`, `projects`, `boards` and `filters`.

- **Account:** `isInstalled` looks for `acli` on the disk. `isAuthenticated` and `currentLogin` read `acli jira auth status`, which asks Jira. `currentLogin` is nil when no one is logged in. `currentUser` gives the person, with their name and account ID. `acli` has no command for that, so it comes from a work item they created, or are assigned to. It is nil when there is none. `logIn(site:)` logs in through the browser, and returns once the person accepts. `logOut` logs out the login in use, and does nothing when no one is logged in. It doesn't need an answer from Jira. `switchTo` makes another of `acli`'s logins the one in use. `acli` uses one login for the whole Mac, so a switch here switches the terminal's `acli` too.
- **Work items:** `search(matching:)` takes a JQL query, and `search(filter:)` the ID of a saved filter. `search(mentioning:)` takes a person's account ID, and gives the work items with a comment that mentions them. `assignedToMe` gives the work items assigned to you that aren't done, the most recently updated first. Lists give 30 items by default: pass `limit:` for more, and `Int.max` reads every one. `count(matching:)` counts without reading. `get`, `create`, `update`, `assign` and `transition` work on one work item.
- **Details:** `acli`'s search can't read a work item's parent and dates, so `details` is nil in lists. `get`, `create` and `update` always fill it.
- **Descriptions** are plain text, both ways. Paragraphs, line breaks, lists, mentions and links are kept as text. Other formatting is dropped when the package reads a description. Writing a description replaces the old one with plain text: an app that reads a description, edits it and writes it back loses its pictures, tables and formatting.
- **Changes:** `update` changes only what you pass. An empty description clears it, and `labels` replace every label. `transition` takes the name of a status, as the workflow names it. A label can't be empty or have a space, a comma or a double quote: such a label is refused before anything runs.
- **Keys:** a `Tracker.WorkItemKey` can be a literal, `"TEAM-123"`. A literal in another form stops the app. For text that people type, use `Tracker.WorkItemKey(text)`, which gives nil for text in another form. Keys ignore letter case, as on Jira.
- **IDs:** an ID that Jira gave, such as a comment's or a filter's, is digits, and a board's or a sprint's is 1 or more. A person's account ID is letters, digits, ":", "-" and "_". An ID in another form throws `.notFound` before anything runs: `acli` would act on two items for "1,2", and a search for an email address would find no mentions.
- **Searches:** Jira refuses a query without any restriction, such as `order by created` alone.
- **Comments:** `list(on:)` gives every comment on a work item, oldest first, and `limit:` keeps the newest. Jira sends at most the newest 100. When a work item has more, `list(on:)` throws instead of returning a short list, and `limit: 100` gives the ones that Jira sent. A comment's `mentions` are the account IDs of the people it mentions. `add`, `update` and `delete` change them. A body is plain text, as a description is: `update` replaces the old body and its formatting. Who may see a comment is left to `jira.cli`.
- **Links:** `list(on:)` gives a work item's links, each seen from that work item: its `direction`, the work item at the other end, and a `phrase` such as "blocks" or "is blocked by". `create(from:to:type:)` takes the name of a link type, read from `from`: with "Blocks", `from` blocks `to`. `types()` gives those names; `acli` gives nothing else about them.
- **Attachments:** `list(on:)` gives a work item's files, and `delete` deletes one. A file's `url` opens on the site, with the person's login in the browser: `acli` can't upload or download files, and the package never has the token to do it.
- **Projects:** `list` gives the projects the account can see, 30 by default. `recent` gives up to 20, the most recently viewed first. `get` reads one, and `workItemTypes(in:)` gives the types that `create` takes there.
- **Boards:** `search` finds boards by name, project or kind; `search(project:)` gives the first 30 of a project. `sprints(on:)` gives a board's sprints that aren't closed; pass `states:` for others. `workItems(in:on:)` gives a sprint's work items in the board's order, with the same fields as a search: it takes one command for the keys, and a search for every 100 of them. When the sprint has more work items than came back, and fewer came back than the limit asks for, the call throws.
- **Filters:** `mine` and `favourites` give your filters and the ones you starred. `search` finds filters by name or owner, but gives neither their query nor whether you starred them: those are nil. `addToFavourites` stars a filter. A filter's owner is nil when `acli` doesn't give the account's ID.
- **Errors:** every typed call throws a `Tracker.Error`, as a typed throw, so `catch` gets a `Tracker.Error`. Its `message` has words an app can show, and `isSetupProblem` says whether `acli` is missing or not logged in.
  - When Jira refuses a change, such as a status the workflow can't reach, the call throws Jira's reason, even though `acli` exits with 0.
  - A change counts as done only when `acli` says that it worked. When its answer can't be read, the call throws "Jira's answer could not be read, so the change may not have been made".
  - Some changes print no JSON: updating and deleting a comment, creating and deleting a link, deleting an attachment, and starring a filter. They count as done when `acli` exits with 0 and prints no failure.
  - When `acli` only says "failed to fetch work item details", the package asks `acli jira auth status` why. You get `.loggedOut`, or "Jira can't be reached". A read that failed by chance is tried once more; a change never is.
  - "TEAM-7 was created, but could not be read" means that the work item exists: don't create it again. "A work item was probably created in TEAM, but Jira's answer could not be read" means: look for it before you create it again.
  - `acli`'s own words are English, but Jira's reasons come in the account's language. For an account in another language, a missing work item can be `.failed` with Jira's words instead of `.notFound`.
  - `failed` also carries the error underneath: the `JiraError`, or the `DecodingError` that names the field that couldn't be read.

`acli` can't put a work item in a sprint, list the statuses a work item can move to, set a priority, or upload and download files, so the package can't either.

### The generic layer: `JiraCLI`

- **Finding `acli`:** an app started from the Finder doesn't get the shell's `PATH`, so `JiraCLI()` also looks in the folders that Homebrew, MacPorts and others use. `isInstalled` says whether it found `acli`.
- **Running it:** `run` runs any `acli` command with [swift-subprocess](https://github.com/swiftlang/swift-subprocess) and returns what it printed. `json` adds `--json`, and decodes the answer with Jira's dates. The arguments are `acli`'s own, such as `["jira", "workitem", "view", "TEAM-1"]`, so code that uses them changes if the package moves to another tool.
- **Logging in:** `logIn(site:)` runs `acli jira auth login --web`.
- **Errors:** a failure comes as a `JiraError`: `acli` is missing, it isn't logged in, Jira took too long to answer, Jira has no such item, `acli` needed a terminal, or it failed with Jira's or `acli`'s words. A change that Jira refused fails here too, whatever `acli`'s exit code. A cancelled task stays a `CancellationError`.

### The terminal

By default, `Jira()` starts `acli` without your app's terminal, so nothing waits for a person. A question that `acli` has to ask anyway fails at once, and the call throws `.needsTerminal`. Without a site, `acli` would ask which site to log in to, so `logIn(site: nil)` throws `.needsTerminal` before it runs anything. A call that is cancelled or times out also stops `acli`.

A command-line tool can turn on `usesTerminal` in the settings to share its terminal instead. `acli` may then ask there, and the call waits for the answer, up to its time limit.

### Settings

`Jira(settings:)` and `JiraCLI(settings:)` take the choices and limits of the client. Start from `.defaults` and change only what you need:

```swift
var settings = Jira.Settings.defaults
settings.usesTerminal = true   // for a command-line tool (see "The terminal")
settings.pagingTimeout = 5 * 60
let jira = Jira(settings: settings)
```

| Setting | Default | What it is for |
|---|---|---|
| `usesTerminal` | off | Whether `acli` shares your app's terminal |
| `timeout` | 30 seconds | Each `acli` command without a limit of its own |
| `pagingTimeout` | 2 minutes | Lists of more than 100 items, and lists that read every page |
| `loginTimeout` | 10 minutes | `logIn`, which waits for the person in the browser |

- Times are in seconds. A time under 1 second, or NaN, becomes 1 second, and `.infinity` means no limit. `run` and `json` also take a `timeout:` for one call.
- With a `CommandRunner` of your own, the runner decides about the terminal: `JiraCLI(runner:locate:settings:)` reads `usesTerminal` only to know whether `logIn` may leave the site to `acli`.

## Example

```swift
import JiraWrapper

let jira = Jira()
do {
    if try await jira.account.isAuthenticated() == false {
        try await jira.account.logIn(site: "mysite.atlassian.net")
    }
    for item in try await jira.workItems.assignedToMe() {
        print("\(item.key) \(item.summary) (\(item.status.name))")
    }
    let item = try await jira.workItems.create(in: "TEAM", type: "Task", summary: "Write the release notes")
    try await jira.workItems.transition(item.key, to: "In Progress")
    try await jira.comments.add(to: item.key, body: "Started on this.")

    if let board = try await jira.boards.search(project: "TEAM").first,
        let sprint = try await jira.boards.sprints(on: board.id).first {
        let items = try await jira.boards.workItems(in: sprint.id, on: board.id)
        print("\(sprint.name): \(items.count) work items")
    }
} catch {
    // `error` is a Tracker.Error.
    print(error.isSetupProblem ? "Install acli and log in first" : error.message)
}
```

To find the comments that mention you, search for the work items, then look in their comments. Each work item takes one more `acli` command.

```swift
if let me = try await jira.account.currentUser() {
    for item in try await jira.workItems.search(mentioning: me.id) {
        // Jira sends at most the newest 100 comments of a work item.
        for comment in try await jira.comments.list(on: item.key, limit: 100) where comment.mentions.contains(me.id) {
            print("\(item.key) \(comment.author?.name ?? "Someone"): \(comment.body)")
        }
    }
}
```

For someone else, use their account ID, such as `item.assignee?.id`.

For anything the typed calls don't cover, use the generic layer, `jira.cli`:

```swift
struct Dashboard: Decodable {
    var id: String
    var name: String
}

let dashboards: [Dashboard] = try await jira.cli.json(["jira", "dashboard", "search"])
```

## Testing your own code

Pass your code the area it needs, such as `any Tracker.WorkItemsClient`, and in its tests pass a fake that conforms to that one protocol. The models have public initializers, so a fake can make them:

```swift
struct FakeWorkItems: Tracker.WorkItemsClient {
    var items: [Tracker.WorkItem]

    func search(matching query: String, limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        items
    }

    // …and the protocol's other methods.
}
```

A method added to a protocol later will come with a default that throws `Tracker.Error.notSupported`, so your fakes keep compiling.

To test against `acli`'s exact output instead, make a `JiraCLI` with a `CommandRunner` of your own that answers like `acli`, and pass it to `Jira(cli:)`.

## Use it in a project

Add the package to your `Package.swift`:

```swift
dependencies: [.package(url: "https://github.com/rexcosta/jira-wrapper", from: "1.0.0")],
targets: [
    .target(name: "YourTarget", dependencies: [.product(name: "JiraWrapper", package: "jira-wrapper")]),
]
```

The command runner, `CommandRunner` and `ProcessRunner`, is part of `JiraWrapper`. An app that also uses gh-wrapper, which has the same runner in its `CommandRunning` product, writes `JiraWrapper.CommandRunner` where it names the type.

## Tests

```sh
swift test
```

If `swift test` says it requires Xcode, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of it. The tests don't need `acli` or the network: a stub stands in for `acli`.

### Live tests

The live tests run the package against a real `acli` and Jira site. They run only when `JIRA_WRAPPER_LIVE_PROJECT` names a project, and they make work items there, change them and delete them. Use a scratch project that nobody else works in.

```sh
JIRA_WRAPPER_LIVE_PROJECT=SCRATCH swift test --filter LiveTests
```

- `acli` must be installed and logged in to the site: run `acli jira auth login --web` once in Terminal. The account needs permission to create and delete work items in the scratch project.
- `JIRA_WRAPPER_LIVE_STATUS` names a status that a new work item can move to. It is "In Progress" by default.
- `JIRA_WRAPPER_LIVE_SLOW=1` also runs a test that adds 101 comments to one work item. It takes a few minutes.
- `JIRA_WRAPPER_LIVE_ATTACHMENTS` names a work item that has a file. The tests read its attachments and change nothing: `acli` can't upload a file to make one.
- One test adds a comment that mentions the person who is logged in. It mentions no one else, so no one else is notified.
- The tests delete their work items at the end, also when a test fails, and only in the scratch project. A work item they couldn't delete, or may have left behind, is named in the test's failure: delete it by hand. After a run that was stopped, look for work items whose summary starts with "jira-wrapper live test".
- They also read the site's projects and link types, the project's boards and sprints, and the account's filters, and they run a filter search. To check that a change to something missing fails, they try a few changes on an ID that no site has, and print what `acli` said. They change nothing else.
