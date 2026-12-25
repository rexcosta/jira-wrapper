import Foundation

/// Atlassian Document Format (ADF), the JSON tree Jira keeps descriptions and comments in. The package reads it as plain
/// text, and writes plain text as ADF it made itself.
enum ADF {
    /// A node of an ADF tree, with only what reading needs.
    struct Node: Decodable, Sendable {
        var type: String
        var text: String?
        var attrs: Attributes?
        var content: [Node]?

        private enum CodingKeys: String, CodingKey { case type, text, attrs, content }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = try container.decode(String.self, forKey: .type)
            text = try? container.decodeIfPresent(String.self, forKey: .text)
            attrs = try? container.decodeIfPresent(Attributes.self, forKey: .attrs)
            content = try container.decodeIfPresent([Node].self, forKey: .content)
        }
    }

    /// The attributes that reading uses. An attribute of another type is ignored, and is never a decoding error.
    struct Attributes: Decodable, Sendable {
        /// For a mention, the account ID of the person.
        var id: String?
        var text: String?
        var url: String?
        var shortName: String?
        var order: Int?

        private enum CodingKeys: String, CodingKey { case id, text, url, shortName, order }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try? container.decodeIfPresent(String.self, forKey: .id)
            text = try? container.decodeIfPresent(String.self, forKey: .text)
            url = try? container.decodeIfPresent(String.self, forKey: .url)
            shortName = try? container.decodeIfPresent(String.self, forKey: .shortName)
            order = try? container.decodeIfPresent(Int.self, forKey: .order)
        }
    }

    // MARK: Reading

    /// The text of a document, without its formatting. Blocks are separated by a blank line.
    static func text(from document: Node) -> String {
        blocks(of: document.content ?? []).joined(separator: "\n\n")
    }

    /// The account ID of each mention in a document, in order, however deep it is. The same person can come more than
    /// once. ADF requires the ID: a mention without one is left out.
    static func mentions(in document: Node) -> [String] {
        var ids: [String] = []
        if document.type == "mention", let id = document.attrs?.id, !id.isEmpty { ids.append(id) }
        return ids + (document.content ?? []).flatMap(mentions)
    }

    /// The nodes that are read inline, in a paragraph's line of text.
    private static let inlineTypes: Set = ["text", "hardBreak", "mention", "emoji", "status", "inlineCard", "date", "mediaInline"]

    /// The nodes that are left out: pictures, files and lines across the page.
    private static let leftOut: Set = ["media", "mediaSingle", "mediaGroup", "mediaInline", "rule"]

    /// The text of each block that isn't left out.
    private static func blocks(of nodes: [Node]) -> [String] {
        nodes.compactMap(block)
    }

    /// The text of one block; nil for a block that is left out.
    private static func block(_ node: Node) -> String? {
        guard !leftOut.contains(node.type) else { return nil }
        switch node.type {
        case "paragraph", "heading", "codeBlock":
            return inline(node.content ?? [])
        case "bulletList":
            return list(node, startingAt: nil)
        case "orderedList":
            return list(node, startingAt: node.attrs?.order ?? 1)
        case "table":
            return table(node)
        case "blockCard", "embedCard":
            // A link on a line of its own: its address, like a link inside a line.
            return node.attrs?.url
        default:
            // A node this reader doesn't know: the text inside it is kept, read as a line or as blocks.
            let content = node.content ?? []
            if inlineTypes.contains(node.type) || content.contains(where: { inlineTypes.contains($0.type) }) {
                return inline(inlineTypes.contains(node.type) ? [node] : content)
            }
            let inner = blocks(of: content)
            return inner.isEmpty ? nil : inner.joined(separator: "\n\n")
        }
    }

    /// The text of inline nodes: what each one shows.
    private static func inline(_ nodes: [Node]) -> String {
        nodes.map { node in
            if leftOut.contains(node.type) { return "" }
            switch node.type {
            case "text": return node.text ?? ""
            case "hardBreak": return "\n"
            case "mention", "status": return node.attrs?.text ?? ""
            case "emoji": return node.attrs?.text ?? node.attrs?.shortName ?? ""
            case "inlineCard": return node.attrs?.url ?? ""
            default: return inline(node.content ?? [])
            }
        }.joined()
    }

    /// A list: an item per line, after "- ", or after its number from `first`. An item's blocks are joined with a line
    /// break, and a list inside an item is indented by two spaces.
    private static func list(_ node: Node, startingAt first: Int?) -> String? {
        let items = (node.content ?? []).enumerated().map { index, item in
            let mark = first.map { "\($0 + index). " } ?? "- "
            let lines = (item.content ?? []).compactMap { block -> String? in
                guard let text = self.block(block) else { return nil }
                guard block.type == "bulletList" || block.type == "orderedList" else { return text }
                return text.split(separator: "\n", omittingEmptySubsequences: false).map { "  " + $0 }.joined(separator: "\n")
            }
            return mark + lines.joined(separator: "\n")
        }
        return items.isEmpty ? nil : items.joined(separator: "\n")
    }

    /// A table: a line per row, with its cells' texts joined by " | ".
    private static func table(_ node: Node) -> String? {
        let rows = (node.content ?? []).map { row in
            (row.content ?? []).map { cell in blocks(of: cell.content ?? []).joined(separator: " ") }.joined(separator: " | ")
        }
        return rows.isEmpty ? nil : rows.joined(separator: "\n")
    }

    // MARK: Writing

    /// Plain text as an ADF document: a paragraph for each part between blank lines, and a hard break for each line
    /// break. So text that happens to look like JSON stays text, and line breaks survive. Compact JSON with sorted keys:
    /// the same text always gives the same document.
    static func document(for text: String) -> String {
        let paragraphs = text.isEmpty ? [] : text.components(separatedBy: "\n\n").map(paragraph)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Strings and an integer always encode.
        let data = try! encoder.encode(Written(type: "doc", version: 1, content: paragraphs))
        return String(decoding: data, as: UTF8.self)
    }

    /// A paragraph: a text node for each line, and a hard break between lines. An empty line makes no text node.
    private static func paragraph(_ text: String) -> Written {
        var content: [Written] = []
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            if index > 0 { content.append(Written(type: "hardBreak")) }
            if !line.isEmpty { content.append(Written(type: "text", text: line)) }
        }
        return Written(type: "paragraph", content: content)
    }

    /// A node that the package writes. The fields that are nil are left out.
    private struct Written: Encodable {
        var type: String
        var text: String?
        var version: Int?
        var content: [Written]?
    }
}
