//
//  JSONValue.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// Any JSON value. Save slots and campaign map data are open dictionaries of
/// these, so new keys can be added without a migration and keys a build
/// doesn't know survive a round trip.
public enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public var bool: Bool? {
        if case let .bool(value) = self {
            value
        } else {
            nil
        }
    }

    public var double: Double? {
        if case let .number(value) = self {
            value
        } else {
            nil
        }
    }

    /// The number, if it's a whole number.
    public var int: Int? {
        guard case let .number(value) = self, value.rounded() == value, abs(value) < 9E15 else {
            return nil
        }

        return Int(value)
    }

    public var string: String? {
        if case let .string(value) = self {
            value
        } else {
            nil
        }
    }

    public var array: [JSONValue]? {
        if case let .array(value) = self {
            value
        } else {
            nil
        }
    }

    public var object: [String: JSONValue]? {
        if case let .object(value) = self {
            value
        } else {
            nil
        }
    }

    /// `value["key"]` on an object; `nil` otherwise.
    public subscript(key: String) -> JSONValue? {
        object?[key]
    }

    public init(_ value: Int) {
        self = .number(Double(value))
    }
}

extension JSONValue: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = try .object(container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        }
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral
{
    public init(stringLiteral value: String) {
        self = .string(value)
    }

    public init(integerLiteral value: Int) {
        self = .number(Double(value))
    }

    public init(floatLiteral value: Double) {
        self = .number(value)
    }

    public init(booleanLiteral value: Bool) {
        self = .bool(value)
    }

    public init(arrayLiteral elements: JSONValue...) {
        self = .array(elements)
    }

    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements) { _, last in last })
    }

    public init(nilLiteral _: ()) {
        self = .null
    }
}
