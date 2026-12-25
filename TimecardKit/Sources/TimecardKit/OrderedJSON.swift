import Foundation

/// A JSON value whose objects keep their members in the order given.
///
/// `JSONEncoder` writes an object's members either sorted by key or in no
/// particular order, so it can't put `schemaVersion` first in the file or a
/// node's `children` after its own fields. The document is therefore built as
/// one of these (see ``TimecardData/orderedJSON()``) and written by
/// ``serialized()``. Reading still goes through `JSONDecoder`, which doesn't
/// care about order.
enum OrderedJSON: Equatable {
    case object([Member])
    case array([OrderedJSON])
    case string(String)
    case number(Double)
    case integer(Int)

    struct Member: Equatable {
        let key: String
        let value: OrderedJSON

        init(_ key: String, _ value: OrderedJSON) {
            self.key = key
            self.value = value
        }
    }

    // MARK: Building

    static func date(_ date: Date) -> OrderedJSON {
        // Seconds since the Cocoa reference date: what `JSONDecoder` reads as a
        // `Date` by default, and what the files have always held.
        .number(date.timeIntervalSinceReferenceDate)
    }

    static func uuid(_ id: UUID) -> OrderedJSON { .string(id.uuidString) }

    // MARK: Writing

    /// The value as pretty-printed UTF-8 JSON: two-space indentation, one
    /// member or element per line, members in their given order. Throws for a
    /// number JSON can't hold (infinity, not-a-number).
    func serialized() throws -> Data {
        var text = ""
        try write(to: &text, indent: 0)
        text.append("\n")
        return Data(text.utf8)
    }

    private func write(to text: inout String, indent: Int) throws {
        switch self {
        case .object(let members):
            guard !members.isEmpty else {
                text.append("{}")
                return
            }
            text.append("{\n")
            for (index, member) in members.enumerated() {
                Self.pad(&text, indent + 1)
                Self.quote(member.key, into: &text)
                text.append(": ")
                try member.value.write(to: &text, indent: indent + 1)
                text.append(index == members.count - 1 ? "\n" : ",\n")
            }
            Self.pad(&text, indent)
            text.append("}")
        case .array(let items):
            guard !items.isEmpty else {
                text.append("[]")
                return
            }
            text.append("[\n")
            for (index, item) in items.enumerated() {
                Self.pad(&text, indent + 1)
                try item.write(to: &text, indent: indent + 1)
                text.append(index == items.count - 1 ? "\n" : ",\n")
            }
            Self.pad(&text, indent)
            text.append("]")
        case .string(let string):
            Self.quote(string, into: &text)
        case .integer(let value):
            text.append(String(value))
        case .number(let value):
            guard value.isFinite else {
                throw EncodingError.invalidValue(value, EncodingError.Context(
                    codingPath: [], debugDescription: "JSON can't hold \(value)."))
            }
            // A whole number is written without ".0"; anything else in the
            // shortest form that reads back as exactly the same value.
            if value == value.rounded(), abs(value) < 1e15 {
                text.append(String(Int64(value)))
            } else {
                text.append("\(value)")
            }
        }
    }

    private static func pad(_ text: inout String, _ level: Int) {
        for _ in 0..<level { text.append("  ") }
    }

    /// Appends `string` as a JSON string. Only what JSON requires is escaped
    /// (quotes, backslashes, control characters): a path keeps its `/`.
    private static func quote(_ string: String, into text: inout String) {
        text.append("\"")
        // Nearly every string (ids, names) needs no escaping at all.
        guard string.utf8.contains(where: { $0 < 0x20 || $0 == 0x22 || $0 == 0x5C }) else {
            text.append(string)
            text.append("\"")
            return
        }
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": text.append("\\\"")
            case "\\": text.append("\\\\")
            case "\n": text.append("\\n")
            case "\r": text.append("\\r")
            case "\t": text.append("\\t")
            default:
                if scalar.value < 0x20 {
                    text.append(String(format: "\\u%04x", scalar.value))
                } else {
                    text.unicodeScalars.append(scalar)
                }
            }
        }
        text.append("\"")
    }
}

// So that a type built on this can still be handed to any `Encoder` (the order
// is then up to that encoder; the content is the same).
extension OrderedJSON: Encodable {
    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ string: String) { stringValue = string }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .object(let members):
            var container = encoder.container(keyedBy: Key.self)
            for member in members {
                try container.encode(member.value, forKey: Key(member.key))
            }
        case .array(let items):
            var container = encoder.unkeyedContainer()
            for item in items { try container.encode(item) }
        case .string(let string):
            var container = encoder.singleValueContainer()
            try container.encode(string)
        case .integer(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .number(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        }
    }
}
