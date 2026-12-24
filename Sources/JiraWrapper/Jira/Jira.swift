/// The clients for Jira Cloud, which run the Atlassian CLI, `acli`. Each area is given as its protocol: pass the one
/// your code needs, and its tests can pass a fake.
public struct Jira: Sendable {
    public let account: any Tracker.AccountClient
    public let workItems: any Tracker.WorkItemsClient
    public let comments: any Tracker.CommentsClient
    public let links: any Tracker.LinksClient
    public let attachments: any Tracker.AttachmentsClient
    public let projects: any Tracker.ProjectsClient
    public let boards: any Tracker.BoardsClient
    public let filters: any Tracker.FiltersClient
    /// The generic layer, for anything the typed calls don't cover.
    public let cli: JiraCLI

    /// Builds the clients for the `acli` installed on this Mac, with these settings (see `Settings`).
    public init(settings: Settings = .defaults) {
        self.init(cli: JiraCLI(settings: settings))
    }

    /// Builds the acli-backed clients, which share `cli`.
    public init(cli: JiraCLI) {
        self.cli = cli
        account = JiraAccount(cli: cli)
        workItems = JiraWorkItems(cli: cli)
        comments = JiraComments(cli: cli)
        links = JiraLinks(cli: cli)
        attachments = JiraAttachments(cli: cli)
        projects = JiraProjects(cli: cli)
        boards = JiraBoards(cli: cli)
        filters = JiraFilters(cli: cli)
    }
}
