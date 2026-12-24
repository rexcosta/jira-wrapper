import Foundation

extension Tracker {
    /// A file on a work item.
    public struct Attachment: Sendable, Hashable, Identifiable {
        public let id: String
        public let fileName: String
        /// In bytes.
        public let size: Int
        /// "image/png", …; nil when the tracker doesn't say.
        public let mediaType: String?
        /// nil for a deleted account.
        public let author: User?
        public let createdAt: Date
        /// Where the site serves the file. Opening it takes the person's login in the browser: the package never has
        /// the token to download it.
        public let url: URL

        public init(
            id: String, fileName: String, size: Int, mediaType: String?, author: User?, createdAt: Date, url: URL
        ) {
            self.id = id
            self.fileName = fileName
            self.size = size
            self.mediaType = mediaType
            self.author = author
            self.createdAt = createdAt
            self.url = url
        }
    }
}

extension Tracker {
    /// The files on work items. acli lists and deletes them, but can't upload or download them.
    public protocol AttachmentsClient: Sendable {
        func list(on workItem: WorkItemKey) async throws(Error) -> [Attachment]

        func delete(_ id: Attachment.ID) async throws(Error)
    }
}
