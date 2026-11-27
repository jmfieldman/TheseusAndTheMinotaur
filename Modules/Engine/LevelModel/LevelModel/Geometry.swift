//
//  Geometry.swift
//  Copyright © 2026 Theseus.
//

/// A cardinal direction on the board.
///
/// The raw value doubles as a bit index, so `bit` is the wall-mask flag for a
/// wall on that side of a tile. The board's origin is the bottom-left tile;
/// `north` is +y (away from the camera) and `east` is +x.
public enum Direction: UInt8, CaseIterable, Sendable {
    case north = 0
    case east = 1
    case south = 2
    case west = 3

    /// The wall-mask flag for this side of a tile.
    @inlinable
    public var bit: UInt8 {
        1 &<< rawValue
    }

    @inlinable
    public var opposite: Direction {
        switch self {
        case .north: .south
        case .east: .west
        case .south: .north
        case .west: .east
        }
    }

    @inlinable
    public var dx: Int {
        switch self {
        case .east: 1
        case .west: -1
        case .north, .south: 0
        }
    }

    @inlinable
    public var dy: Int {
        switch self {
        case .north: 1
        case .south: -1
        case .east, .west: 0
        }
    }

    /// The lowercase name used in level files.
    public var name: String {
        switch self {
        case .north: "north"
        case .east: "east"
        case .south: "south"
        case .west: "west"
        }
    }

    public init?(name: String) {
        switch name {
        case "north": self = .north
        case "east": self = .east
        case "south": self = .south
        case "west": self = .west
        default: return nil
        }
    }
}

extension Direction: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let name = try container.decode(String.self)
        guard let direction = Direction(name: name) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown direction '\(name)'")
        }

        self = direction
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}

/// A tile position. `x` is the column (west to east), `y` the row (south to
/// north); `(0, 0)` is the bottom-left tile.
public struct Tile: Hashable, Codable, Sendable, CustomStringConvertible {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    @inlinable
    public func moved(_ direction: Direction) -> Tile {
        Tile(x: x + direction.dx, y: y + direction.dy)
    }

    public var description: String {
        "(\(x), \(y))"
    }
}

/// A door in the board's boundary wall: the tile just inside it and the side
/// of that tile the door is on. A corner tile touches two boundary sides,
/// which is why the side is stored explicitly.
public struct Door: Hashable, Codable, Sendable {
    public var tile: Tile
    public var side: Direction

    public init(tile: Tile, side: Direction) {
        self.tile = tile
        self.side = side
    }
}

/// How the level generator may treat an interior wall position.
public enum WallLock: UInt8, Sendable, CaseIterable {
    /// The generator may add or remove a wall here.
    case soft = 0
    /// A wall is always here.
    case wall = 1
    /// No wall is ever here.
    case open = 2
}

/// One interior edge between two adjacent tiles, normalized so that `side` is
/// always `.north` or `.east` of `tile`.
public struct Edge: Hashable, Sendable, CustomStringConvertible {
    public let tile: Tile
    public let side: Direction

    /// Creates the normalized edge on `side` of `tile`.
    public init(tile: Tile, side: Direction) {
        switch side {
        case .north, .east:
            self.tile = tile
            self.side = side

        case .south, .west:
            self.tile = tile.moved(side)
            self.side = side.opposite
        }
    }

    /// The tile on the other side of the edge.
    public var neighbor: Tile {
        tile.moved(side)
    }

    public var description: String {
        "\(tile).\(side.name)"
    }
}

extension WallLock: Codable {
    public var name: String {
        switch self {
        case .soft: "soft"
        case .wall: "wall"
        case .open: "open"
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let name = try container.decode(String.self)
        guard let lock = WallLock.allCases.first(where: { $0.name == name }) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown wall lock '\(name)'")
        }

        self = lock
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}
