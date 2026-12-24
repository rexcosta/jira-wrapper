extension Tracker {
    /// A kind of link, and how it reads each way.
    public struct LinkType: Sendable, Hashable, Identifiable {
        public let id: String
        /// What `LinksClient.create` takes: "Blocks", "Relates", "Duplicate", …
        public let name: String
        /// How it reads from the work item it starts at: "blocks".
        public let outward: String
        /// How it reads from the other end: "is blocked by".
        public let inward: String

        public init(id: String, name: String, outward: String, inward: String) {
            self.id = id
            self.name = name
            self.outward = outward
            self.inward = inward
        }
    }

    /// A link between two work items, seen from one of them.
    public struct Link: Sendable, Hashable, Identifiable {
        /// Which end of the link the work item is at.
        public enum Direction: Sendable, Hashable {
            /// The link starts here: with "Blocks", this work item blocks the other.
            case outward
            /// The link ends here: with "Blocks", this work item is blocked by the other.
            case inward
        }

        public let id: String
        public let type: LinkType
        public let direction: Direction
        /// The work item at the other end.
        public let other: WorkItemKey

        /// How the link reads from this work item: "blocks" when outward, "is blocked by" when inward.
        public var phrase: String { direction == .outward ? type.outward : type.inward }

        public init(id: String, type: LinkType, direction: Direction, other: WorkItemKey) {
            self.id = id
            self.type = type
            self.direction = direction
            self.other = other
        }
    }
}

extension Tracker {
    /// The links between work items.
    public protocol LinksClient: Sendable {
        func list(on workItem: WorkItemKey) async throws(Error) -> [Link]

        /// `type` is a link type's name, read from `from`: with "Blocks", `from` blocks `to`.
        func create(from: WorkItemKey, to: WorkItemKey, type: String) async throws(Error)

        func delete(_ id: Link.ID) async throws(Error)

        /// The names of the kinds of link the site has: what `create` takes. acli gives the names only.
        func types() async throws(Error) -> [String]
    }
}
