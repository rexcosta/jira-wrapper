import Foundation

/// Attachments, through `acli jira workitem attachment`. They are read with `view`, because `attachment list` gives only
/// the ID, the name and the size.
struct JiraAttachments: Tracker.AttachmentsClient {
    let cli: JiraCLI

    func list(on workItem: Tracker.WorkItemKey) async throws(Tracker.Error) -> [Tracker.Attachment] {
        let key = try Checked.key(workItem)
        return try await withTrackerErrors {
            let (output, site) = try await cli.readWithSite(["jira", "workitem", "view", key, "--fields", "attachment", "--json"])
            return try JiraCLI.decode(AttachmentsAnswer.self, from: output).fields.attachment.map { try $0.attachment(site: site) }
        }
    }

    func delete(_ id: Tracker.Attachment.ID) async throws(Tracker.Error) {
        let id = try Checked.id(id)
        try await withTrackerErrors {
            _ = try await cli.change(["jira", "workitem", "attachment", "delete", "--id", id])
        }
    }
}

/// A work item with only its attachments, as `view --fields attachment` prints it. Without `attachment`, nothing was
/// read.
private struct AttachmentsAnswer: Decodable {
    struct Fields: Decodable {
        var attachment: [AttachmentAnswer]
    }

    struct AttachmentAnswer: Decodable {
        var id: String
        var filename: String
        var size: Int
        var mimeType: String?
        var author: WorkItemAnswer.UserAnswer?
        var created: Date

        /// The model, with its address on `site`: acli's `content` link can point at an internal Atlassian host.
        func attachment(site: String) throws -> Tracker.Attachment {
            guard let url = URL(string: "https://\(site)/rest/api/3/attachment/content/\(id)") else {
                throw DecodingError.unreadable("\"\(site)\" is not a site")
            }
            return Tracker.Attachment(
                id: id, fileName: filename, size: size, mediaType: mimeType.flatMap { $0.isEmpty ? nil : $0 },
                author: author?.user, createdAt: created, url: url
            )
        }
    }

    var fields: Fields
}
