//
//  EdgeGrid.swift
//  Copyright © 2026 Theseus.
//

/// The interior walls of a board and their generator locks.
///
/// Each interior edge is stored once, on the tile to its south or west, as one
/// byte per tile: bit 0 is a wall on the tile's north edge, bit 1 a wall on its
/// east edge, bits 2–3 the north edge's ``WallLock`` and bits 4–5 the east
/// edge's. Boundary edges aren't stored; the boundary is always walled.
public struct EdgeGrid: Hashable, Sendable {
    public let width: Int
    public let height: Int
    @usableFromInline var cells: [UInt8]

    @usableFromInline static let wallNorthBit: UInt8 = 0b0000_0001
    @usableFromInline static let wallEastBit: UInt8 = 0b0000_0010
    @usableFromInline static let lockNorthShift: UInt8 = 2
    @usableFromInline static let lockEastShift: UInt8 = 4

    public init(width: Int, height: Int) {
        precondition(width > 0 && height > 0, "EdgeGrid needs a positive size")
        self.width = width
        self.height = height
        self.cells = [UInt8](repeating: 0, count: width * height)
    }

    /// Whether `edge` lies inside the board, between two in-bounds tiles.
    @inlinable
    public func isInterior(_ edge: Edge) -> Bool {
        let tile = edge.tile
        guard tile.x >= 0, tile.y >= 0, tile.x < width, tile.y < height else {
            return false
        }

        switch edge.side {
        case .north: return tile.y + 1 < height
        case .east: return tile.x + 1 < width
        case .south, .west: return false
        }
    }

    /// Whether there is a wall on `edge`. Boundary edges always report a wall.
    @inlinable
    public func hasWall(_ edge: Edge) -> Bool {
        guard isInterior(edge) else {
            return true
        }

        let cell = cells[edge.tile.x + edge.tile.y * width]
        return edge.side == .north ? (cell & Self.wallNorthBit) != 0 : (cell & Self.wallEastBit) != 0
    }

    /// Whether there is a wall on `side` of `tile`.
    @inlinable
    public func hasWall(at tile: Tile, side: Direction) -> Bool {
        hasWall(Edge(tile: tile, side: side))
    }

    /// Sets or clears the wall on an interior edge. Boundary edges are ignored.
    public mutating func setWall(_ edge: Edge, _ present: Bool) {
        guard isInterior(edge) else {
            return
        }

        let index = edge.tile.x + edge.tile.y * width
        let bit = edge.side == .north ? Self.wallNorthBit : Self.wallEastBit
        if present {
            cells[index] |= bit
        } else {
            cells[index] &= ~bit
        }
    }

    /// The generator lock on an interior edge. Boundary edges report `.wall`.
    public func lock(_ edge: Edge) -> WallLock {
        guard isInterior(edge) else {
            return .wall
        }

        let shift = edge.side == .north ? Self.lockNorthShift : Self.lockEastShift
        let raw = (cells[edge.tile.x + edge.tile.y * width] >> shift) & 0b11
        return WallLock(rawValue: raw) ?? .soft
    }

    /// Sets the lock on an interior edge. Locking to `.wall` or `.open` also
    /// sets the wall to match, so a level is never inconsistent with its locks.
    public mutating func setLock(_ edge: Edge, _ lock: WallLock) {
        guard isInterior(edge) else {
            return
        }

        let index = edge.tile.x + edge.tile.y * width
        let shift = edge.side == .north ? Self.lockNorthShift : Self.lockEastShift
        cells[index] = (cells[index] & ~(0b11 << shift)) | (lock.rawValue << shift)
        switch lock {
        case .soft: break
        case .wall: setWall(edge, true)
        case .open: setWall(edge, false)
        }
    }

    /// Every interior edge, in a stable order (row by row, north before east).
    public var interiorEdges: [Edge] {
        var edges: [Edge] = []
        edges.reserveCapacity(2 * width * height)
        for y in 0 ..< height {
            for x in 0 ..< width {
                let tile = Tile(x: x, y: y)
                if y + 1 < height {
                    edges.append(Edge(tile: tile, side: .north))
                }
                if x + 1 < width {
                    edges.append(Edge(tile: tile, side: .east))
                }
            }
        }
        return edges
    }

    /// Interior edges that currently have a wall.
    public var walls: [Edge] {
        interiorEdges.filter { hasWall($0) }
    }

    /// Number of interior edges with a wall.
    public var wallCount: Int {
        cells.reduce(0) { $0 + Int(($1 & Self.wallNorthBit) != 0 ? 1 : 0) + Int(($1 & Self.wallEastBit) != 0 ? 1 : 0) }
    }

    /// Returns a copy resized to `width` × `height`, keeping edges that still
    /// fit inside the new board.
    public func resized(width newWidth: Int, height newHeight: Int) -> EdgeGrid {
        var grid = EdgeGrid(width: newWidth, height: newHeight)
        for edge in interiorEdges where grid.isInterior(edge) {
            grid.setWall(edge, hasWall(edge))
            let edgeLock = lock(edge)
            if edgeLock != .soft {
                grid.setLock(edge, edgeLock)
            }
        }
        return grid
    }
}

// MARK: - Codable

/// Level files store walls and locks as lists of normalized edges, which keeps
/// them readable and diffable.
extension EdgeGrid: Codable {
    private struct EdgeRecord: Codable {
        var x: Int
        var y: Int
        var side: Direction
        var lock: WallLock?
    }

    private enum CodingKeys: String, CodingKey {
        case width
        case height
        case walls
        case locks
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let width = try container.decode(Int.self, forKey: .width)
        let height = try container.decode(Int.self, forKey: .height)
        guard width > 0, height > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .width, in: container, debugDescription: "Board size must be positive")
        }

        self.init(width: width, height: height)
        for record in try container.decodeIfPresent([EdgeRecord].self, forKey: .walls) ?? [] {
            setWall(Edge(tile: Tile(x: record.x, y: record.y), side: record.side), true)
        }
        for record in try container.decodeIfPresent([EdgeRecord].self, forKey: .locks) ?? [] {
            setLock(Edge(tile: Tile(x: record.x, y: record.y), side: record.side), record.lock ?? .soft)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(width, forKey: .width)
        try container.encode(height, forKey: .height)
        try container.encode(walls.map { EdgeRecord(x: $0.tile.x, y: $0.tile.y, side: $0.side) }, forKey: .walls)
        let locked = interiorEdges.compactMap { edge -> EdgeRecord? in
            let edgeLock = lock(edge)
            return edgeLock == .soft ? nil : EdgeRecord(x: edge.tile.x, y: edge.tile.y, side: edge.side, lock: edgeLock)
        }
        try container.encode(locked, forKey: .locks)
    }
}
