//
//  Mechanisms.swift
//  Copyright © 2026 Theseus.
//

/// A corner shared by four tiles, the pivot of a turnstile. `Junction(x, y)`
/// is the bottom-left corner of tile `(x, y)`, so its four tiles are
/// `(x-1, y)` (NW), `(x, y)` (NE), `(x, y-1)` (SE) and `(x-1, y-1)` (SW).
/// Only interior corners (`1…width-1`, `1…height-1`) can hold a turnstile.
public struct Junction: Hashable, Codable, Sendable, CustomStringConvertible {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    /// The four tiles around the corner: NW, NE, SE, SW (clockwise).
    public var quadrants: [Tile] {
        [Tile(x: x - 1, y: y), Tile(x: x, y: y), Tile(x: x, y: y - 1), Tile(x: x - 1, y: y - 1)]
    }

    /// The edge running from the corner toward `direction` (an *arm*).
    /// North: between NW and NE. East: between NE and SE. South: between
    /// SE and SW. West: between SW and NW.
    public func arm(_ direction: Direction) -> Edge {
        switch direction {
        case .north: Edge(tile: Tile(x: x - 1, y: y), side: .east)
        case .east: Edge(tile: Tile(x: x, y: y - 1), side: .north)
        case .south: Edge(tile: Tile(x: x - 1, y: y - 1), side: .east)
        case .west: Edge(tile: Tile(x: x - 1, y: y - 1), side: .north)
        }
    }

    /// The four arms, by direction.
    public var arms: [Edge] {
        Direction.allCases.map(arm)
    }

    /// The 12 edges of the 2×2 block: the four arms plus the eight outer
    /// sides of its tiles (an auto-turnstile rotates all of them).
    public var blockEdges: [Edge] {
        var edges = Set(arms)
        for tile in quadrants {
            for side in Direction.allCases {
                edges.insert(Edge(tile: tile, side: side))
            }
        }
        return edges.sorted { ($0.tile.y, $0.tile.x, $0.side.rawValue) < ($1.tile.y, $1.tile.x, $1.side.rawValue) }
    }

    public func isInterior(width: Int, height: Int) -> Bool {
        x >= 1 && y >= 1 && x <= width - 1 && y <= height - 1
    }

    public var description: String {
        "corner(\(x), \(y))"
    }
}

/// An edge as stored in level files.
public struct EdgeRecord: Hashable, Codable, Sendable {
    public var x: Int
    public var y: Int
    public var side: Direction

    public init(_ edge: Edge) {
        self.x = edge.tile.x
        self.y = edge.tile.y
        self.side = edge.side
    }

    public var edge: Edge {
        Edge(tile: Tile(x: x, y: y), side: side)
    }
}

/// Which plate of a toggle group (`docs/features/toggle-plate.md`). Plate
/// A sets each linked edge to its `wallWhenA` state; plate B to the
/// opposite. A lone plate is always A.
public enum ToggleRole: String, Codable, Sendable, CaseIterable {
    case a
    case b
}

/// A toggle plate: one-touch, setting its group's edges one way.
public struct TogglePlate: Hashable, Codable, Sendable {
    public var tile: Tile
    public var group: Int
    public var role: ToggleRole

    public init(tile: Tile, group: Int, role: ToggleRole) {
        self.tile = tile
        self.group = group
        self.role = role
    }
}

/// An edge driven by a toggle group. Before either plate is pressed the
/// edge has its drawn (rest) wall state.
public struct ToggleLink: Hashable, Codable, Sendable {
    public var group: Int
    public var edge: EdgeRecord
    /// The edge's wall state after plate A (B sets the opposite).
    public var wallWhenA: Bool

    public init(group: Int, edge: Edge, wallWhenA: Bool) {
        self.group = group
        self.edge = EdgeRecord(edge)
        self.wallWhenA = wallWhenA
    }
}

/// A conveyor belt tile and the way it pushes (`docs/features/conveyor.md`).
public struct ConveyorBelt: Hashable, Codable, Sendable {
    public var tile: Tile
    public var direction: Direction

    public init(tile: Tile, direction: Direction) {
        self.tile = tile
        self.direction = direction
    }
}

/// Two linked teleporter tiles (`docs/features/teleporter.md`).
public struct TeleporterPair: Hashable, Codable, Sendable {
    public var a: Tile
    public var b: Tile

    public init(_ a: Tile, _ b: Tile) {
        self.a = a
        self.b = b
    }

    public func partner(of tile: Tile) -> Tile? {
        tile == a ? b : tile == b ? a : nil
    }
}

/// A straight track a box slides along (`docs/features/groove-box.md`):
/// `length` tiles from `start` toward `direction` (east or north), with the
/// box on tile `box` (an offset into the track).
public struct Groove: Hashable, Codable, Sendable {
    public var start: Tile
    public var direction: Direction
    public var length: Int
    public var box: Int

    public init(start: Tile, direction: Direction, length: Int, box: Int) {
        self.start = start
        self.direction = direction
        self.length = length
        self.box = box
    }

    public var tiles: [Tile] {
        (0 ..< max(0, length)).map { Tile(x: start.x + direction.dx * $0, y: start.y + direction.dy * $0) }
    }

    public var boxTile: Tile {
        Tile(x: start.x + direction.dx * box, y: start.y + direction.dy * box)
    }

    public func contains(_ tile: Tile) -> Bool {
        tiles.contains(tile)
    }
}

/// A manual turnstile: walls (arms) on a pivot that Theseus pushes round
/// 90° (`docs/features/manual-turnstile.md`). `arms` holds `Direction.bit`s
/// of the arms present at the start.
public struct Turnstile: Hashable, Codable, Sendable {
    public var pivot: Junction
    public var arms: UInt8

    public init(pivot: Junction, arms: UInt8) {
        self.pivot = pivot
        self.arms = arms & 0x0F
    }

    public var armDirections: [Direction] {
        Direction.allCases.filter { arms & $0.bit != 0 }
    }
}

/// An auto-turnstile: the 2×2 floor block around `pivot`, with its walls,
/// rotating 90° every turn and carrying actors (`docs/features/auto-turnstile.md`).
/// Its walls at the start are the level's walls on the block's edges.
public struct Rotor: Hashable, Codable, Sendable {
    public var pivot: Junction
    public var clockwise: Bool

    public init(pivot: Junction, clockwise: Bool) {
        self.pivot = pivot
        self.clockwise = clockwise
    }
}

/// A moving floor tile travelling a path over pits, one tile per turn
/// (`docs/features/moving-platform.md`). A loop path wraps from its last
/// tile to its first; otherwise it runs back and forth.
public struct MovingFloor: Hashable, Codable, Sendable {
    public var path: [Tile]
    public var loops: Bool
    /// Where in its cycle the floor starts (`0 ..< period`): for a loop the
    /// path index; back and forth, `0 ..< count` runs forward from that
    /// index and `count ..< period` runs back.
    public var start: Int

    public init(path: [Tile], loops: Bool, start: Int = 0) {
        self.path = path
        self.loops = loops
        self.start = start
    }

    /// Turns until the floor is back where it started.
    public var period: Int {
        path.count <= 1 ? 1 : loops ? path.count : 2 * (path.count - 1)
    }

    /// The path index after `turns` turns.
    public func index(after turns: Int) -> Int {
        guard path.count > 1 else {
            return 0
        }

        if loops {
            return (start + turns) % path.count
        }
        // Back and forth: positions 0…n-1…1 repeat. `start` begins forward.
        let cycle = 2 * (path.count - 1)
        let position = (start + turns) % cycle
        return position < path.count ? position : cycle - position
    }

    /// The tile the floor is on after `turns` turns.
    public func tile(after turns: Int) -> Tile {
        path.isEmpty ? Tile(x: -1, y: -1) : path[index(after: turns)]
    }
}

/// Mechanisms that aren't a single tile's feature: locking gates, toggle
/// links, grooves, turnstiles and moving floors. Stored in the level file
/// under `mechanisms` (omitted when empty).
public struct Mechanisms: Hashable, Codable, Sendable {
    /// Locking gates: open interior edges that lock after an actor passes.
    public var gates: [EdgeRecord] = []
    public var toggleLinks: [ToggleLink] = []
    public var grooves: [Groove] = []
    public var turnstiles: [Turnstile] = []
    public var rotors: [Rotor] = []
    public var movingFloors: [MovingFloor] = []

    public init() {}

    public var isEmpty: Bool {
        gates.isEmpty && toggleLinks.isEmpty && grooves.isEmpty && turnstiles.isEmpty && rotors.isEmpty && movingFloors.isEmpty
    }

    private enum CodingKeys: String, CodingKey {
        case gates
        case toggleLinks
        case grooves
        case turnstiles
        case rotors
        case movingFloors
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.gates = try container.decodeIfPresent([EdgeRecord].self, forKey: .gates) ?? []
        self.toggleLinks = try container.decodeIfPresent([ToggleLink].self, forKey: .toggleLinks) ?? []
        self.grooves = try container.decodeIfPresent([Groove].self, forKey: .grooves) ?? []
        self.turnstiles = try container.decodeIfPresent([Turnstile].self, forKey: .turnstiles) ?? []
        self.rotors = try container.decodeIfPresent([Rotor].self, forKey: .rotors) ?? []
        self.movingFloors = try container.decodeIfPresent([MovingFloor].self, forKey: .movingFloors) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !gates.isEmpty {
            try container.encode(gates, forKey: .gates)
        }
        if !toggleLinks.isEmpty {
            try container.encode(toggleLinks, forKey: .toggleLinks)
        }
        if !grooves.isEmpty {
            try container.encode(grooves, forKey: .grooves)
        }
        if !turnstiles.isEmpty {
            try container.encode(turnstiles, forKey: .turnstiles)
        }
        if !rotors.isEmpty {
            try container.encode(rotors, forKey: .rotors)
        }
        if !movingFloors.isEmpty {
            try container.encode(movingFloors, forKey: .movingFloors)
        }
    }

    /// Whether `edge` is a locking gate.
    public func isGate(_ edge: Edge) -> Bool {
        gates.contains { $0.edge == edge }
    }

    /// The toggle link on `edge`, if any.
    public func toggleLink(on edge: Edge) -> ToggleLink? {
        toggleLinks.first { $0.edge.edge == edge }
    }

    /// The groove through `tile`, if any.
    public func groove(at tile: Tile) -> Int? {
        grooves.firstIndex { $0.contains(tile) }
    }

    /// Edges a mechanism owns, which ordinary wall editing (and the
    /// generator) must leave alone: turnstile arms and auto-turnstile block
    /// edges (gates and toggle links are handled by their own tools).
    public var reservedEdges: Set<Edge> {
        var edges = Set<Edge>()
        for turnstile in turnstiles {
            edges.formUnion(turnstile.pivot.arms)
        }
        for rotor in rotors {
            edges.formUnion(rotor.pivot.blockEdges)
        }
        return edges
    }

    /// Tiles a mechanism owns (no other feature may sit there): groove
    /// tiles are excluded (weight plates may sit in a groove).
    public var reservedTiles: Set<Tile> {
        var tiles = Set<Tile>()
        for rotor in rotors {
            tiles.formUnion(rotor.pivot.quadrants)
        }
        for floor in movingFloors {
            tiles.formUnion(floor.path)
        }
        return tiles
    }

    /// Drops everything that doesn't fit a `width` × `height` board.
    public func resized(width: Int, height: Int) -> Mechanisms {
        func fits(_ tile: Tile) -> Bool {
            tile.x >= 0 && tile.y >= 0 && tile.x < width && tile.y < height
        }
        func fits(_ edge: Edge) -> Bool {
            fits(edge.tile) && fits(edge.neighbor)
        }
        var copy = self
        copy.gates = gates.filter { fits($0.edge) }
        copy.toggleLinks = toggleLinks.filter { fits($0.edge.edge) }
        copy.grooves = grooves.filter { $0.tiles.allSatisfy(fits) }
        copy.turnstiles = turnstiles.filter { $0.pivot.isInterior(width: width, height: height) }
        copy.rotors = rotors.filter { $0.pivot.isInterior(width: width, height: height) }
        copy.movingFloors = movingFloors.filter { $0.path.allSatisfy(fits) }
        return copy
    }
}
