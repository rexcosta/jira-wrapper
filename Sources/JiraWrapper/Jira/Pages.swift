import Foundation

extension JiraCLI {
    /// The JSON documents in what acli printed, in order. A paged list prints one document per page, back to back, so
    /// decoding the output as one document would fail or read only the first page. A notice before the JSON is skipped.
    /// Text that isn't JSON becomes a document of its own, which can't be decoded: an answer is never cut short in
    /// silence.
    static func documents(in output: Data) -> [Data] {
        let bytes = [UInt8](jsonPart(of: output))
        var documents: [Data] = []
        var start = 0
        while start < bytes.count {
            if isBlank(bytes[start]) {
                start += 1
                continue
            }
            guard bytes[start] == UInt8(ascii: "{") || bytes[start] == UInt8(ascii: "[") else {
                var end = bytes.count
                while end > start, isBlank(bytes[end - 1]) { end -= 1 }
                documents.append(Data(bytes[start..<end]))
                break
            }
            let end = endOfDocument(in: bytes, from: start)
            documents.append(Data(bytes[start..<end]))
            start = end
        }
        return documents
    }

    /// The items of a list, from every page that acli printed. A page is a bare array, or an object that holds the array
    /// under `key`: "values" for boards, "sprints" for sprints. Nothing at all is an empty list. Decodes with Jira's
    /// dates.
    static func items<Item: Decodable>(_ type: Item.Type, under key: String?, in output: Data) throws -> [Item] {
        try itemsAndTotal(type, under: key, in: output).items
    }

    /// The items of a list, as `items` reads them, and how many the list has in all: the largest `total` its envelopes
    /// give. nil when no page says. A list that comes back with fewer than it should can then be an error.
    static func itemsAndTotal<Item: Decodable>(
        _ type: Item.Type, under key: String?, in output: Data
    ) throws -> (items: [Item], total: Int?) {
        let decoder = Self.decoder
        if let key { decoder.userInfo[listKey] = key }
        var items: [Item] = []
        var total: Int?
        for document in documents(in: output) {
            if document.first == UInt8(ascii: "[") {
                items += try decoder.decode([Item].self, from: document)
            } else {
                let page = try decoder.decode(Envelope<Item>.self, from: document)
                items += page.items
                if let pageTotal = page.total { total = max(total ?? 0, pageTotal) }
            }
        }
        return (items, total)
    }

    /// The one JSON document acli printed, such as the answer of `view`, decoded with Jira's dates. A notice before it
    /// is skipped.
    static func decode<T: Decodable>(_ type: T.Type, from output: Data) throws -> T {
        try decoder.decode(T.self, from: jsonPart(of: output))
    }

    /// Where the decoder's `userInfo` keeps the name a page holds its items under.
    fileprivate static let listKey = CodingUserInfoKey(rawValue: "JiraWrapper.listKey")!

    /// Just after the closing bracket of the object or array that starts at `start`, or the end of the output when it
    /// isn't closed. Brackets inside strings don't count.
    private static func endOfDocument(in bytes: [UInt8], from start: Int) -> Int {
        var depth = 0
        var inString = false
        var index = start
        while index < bytes.count {
            let byte = bytes[index]
            if inString {
                if byte == UInt8(ascii: "\\") {
                    index += 1  // The escaped byte, such as a quote, doesn't end the string.
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
            } else if byte == UInt8(ascii: "\"") {
                inString = true
            } else if byte == UInt8(ascii: "{") || byte == UInt8(ascii: "[") {
                depth += 1
            } else if byte == UInt8(ascii: "}") || byte == UInt8(ascii: "]") {
                depth -= 1
                if depth == 0 { return index + 1 }
            }
            index += 1
        }
        return bytes.count
    }

    private static func isBlank(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }
}

/// A page that holds its items under the name in the decoder's `userInfo`. Without a name, an object is not a list.
private struct Envelope<Item: Decodable>: Decodable {
    var items: [Item]
    /// How many items the list has in all, when the page says.
    var total: Int?

    init(from decoder: any Decoder) throws {
        guard let name = decoder.userInfo[JiraCLI.listKey] as? String else {
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: [], debugDescription: "A list was expected"))
        }
        let container = try decoder.container(keyedBy: NamedKey.self)
        items = try container.decode([Item].self, forKey: NamedKey(stringValue: name))
        total = try? container.decodeIfPresent(Int.self, forKey: NamedKey(stringValue: "total"))
    }
}

/// A key known only when the program runs.
private struct NamedKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}
