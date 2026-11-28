//
//  Arguments.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel

/// A failure the tool reports and exits non-zero on.
public enum ToolError: Error, Equatable, Sendable {
    /// The command line is wrong (exit 2).
    case usage(String)
    /// The command ran into a problem (exit 1).
    case failure(String)

    public var message: String {
        switch self {
        case let .usage(text), let .failure(text): text
        }
    }

    var exitCode: Int32 {
        switch self {
        case .usage: 2
        case .failure: 1
        }
    }
}

/// One command's arguments: positionals in order, `--name value` (or
/// `--name=value`) options, which may repeat, and `--flag` switches.
struct Arguments {
    private(set) var positionals: [String] = []
    private(set) var options: [String: [String]] = [:]
    private(set) var flags: Set<String> = []

    /// Parses `raw`; names in `flags` take no value, names in `options` take
    /// one, anything else is an error.
    init(_ raw: [String], options allowed: Set<String> = [], flags allowedFlags: Set<String> = []) throws(ToolError) {
        var index = 0
        while index < raw.count {
            let argument = raw[index]
            index += 1
            guard argument.hasPrefix("--"), argument.count > 2 else {
                positionals.append(argument)
                continue
            }

            var name = String(argument.dropFirst(2))
            var inline: String?
            if let equals = name.firstIndex(of: "=") {
                inline = String(name[name.index(after: equals)...])
                name = String(name[..<equals])
            }
            if allowedFlags.contains(name), inline == nil {
                flags.insert(name)
            } else if allowed.contains(name) {
                if let inline {
                    options[name, default: []].append(inline)
                } else {
                    guard index < raw.count else {
                        throw .usage("--\(name) needs a value")
                    }

                    options[name, default: []].append(raw[index])
                    index += 1
                }
            } else {
                throw .usage("Unknown option --\(name)")
            }
        }
    }

    func flag(_ name: String) -> Bool {
        flags.contains(name)
    }

    func value(_ name: String) -> String? {
        options[name]?.last
    }

    func values(_ name: String) -> [String] {
        options[name] ?? []
    }

    func int(_ name: String) throws(ToolError) -> Int? {
        guard let text = value(name) else {
            return nil
        }

        guard let number = Int(text) else {
            throw .usage("--\(name) needs a whole number, not “\(text)”")
        }

        return number
    }

    func positional(_ index: Int, _ what: String) throws(ToolError) -> String {
        guard index < positionals.count else {
            throw .usage("Missing \(what)")
        }

        return positionals[index]
    }
}

/// Coordinates and sides as written on the command line: `3,4` is a tile
/// (x right, y up, from 0), `3,4,n` an edge (the north side of that tile),
/// `8x8` a size. Sides are `n e s w` or `north east south west`.
enum Parse {
    static func tile(_ text: String) throws(ToolError) -> Tile {
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let x = Int(parts[0]), let y = Int(parts[1]) else {
            throw .usage("“\(text)” isn't a tile; write x,y")
        }

        return Tile(x: x, y: y)
    }

    static func direction(_ text: String) throws(ToolError) -> Direction {
        switch text.localizedLowercase {
        case "n", "north", "up": .north
        case "e", "east", "right": .east
        case "s", "south", "down": .south
        case "w", "west", "left": .west
        default: throw .usage("“\(text)” isn't a side; use n, e, s or w")
        }
    }

    /// A tile and a side: `x,y,side`.
    static func side(_ text: String) throws(ToolError) -> (tile: Tile, side: Direction) {
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3, let x = Int(parts[0]), let y = Int(parts[1]) else {
            throw .usage("“\(text)” isn't an edge; write x,y,side (side n, e, s or w)")
        }

        return try (Tile(x: x, y: y), direction(parts[2]))
    }

    static func size(_ text: String) throws(ToolError) -> (width: Int, height: Int) {
        let parts = text.localizedLowercase.split(separator: "x")
        guard parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]) else {
            throw .usage("“\(text)” isn't a size; write WxH, like 8x8")
        }

        return (width, height)
    }

    static func onOff(_ text: String) throws(ToolError) -> Bool {
        switch text.localizedLowercase {
        case "on", "yes", "true", "add", "1": true
        case "off", "no", "false", "remove", "0": false
        default: throw .usage("“\(text)” should be on or off")
        }
    }
}

extension Tile {
    /// `3,4`, the form the tool reads and prints.
    var short: String {
        "\(x),\(y)"
    }
}

extension Direction {
    var letter: String {
        switch self {
        case .north: "n"
        case .east: "e"
        case .south: "s"
        case .west: "w"
        }
    }
}

extension Edge {
    /// `3,4,n`.
    var short: String {
        "\(tile.short),\(side.letter)"
    }
}
