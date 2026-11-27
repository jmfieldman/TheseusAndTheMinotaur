//
//  CompiledLevel.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// A level flattened into the lookup tables the rules engine runs on.
///
/// Tiles are addressed by a compact index `x + y * width` (at most 256 tiles,
/// so an index fits in a `UInt8`). Each tile's wall mask has a
/// ``Direction/bit`` set for every side that blocks movement, boundary
/// included, so a move is one mask test plus one add.
public struct CompiledLevel: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let tileCount: Int
    /// Blocked sides per compact tile index (`Direction.bit` flags).
    public let wallMasks: [UInt8]
    /// Column of each compact tile index (avoids division in hot loops).
    public let columns: [UInt8]
    /// Row of each compact tile index.
    public let rows: [UInt8]
    /// Feature flags per compact tile index (`TileFeatures.rawValue`).
    public let tileFlags: [UInt8]
    /// Whether any tile has spikes (solvers skip spike state otherwise).
    public let hasSpikes: Bool
    public let entrance: Int
    public let exit: Int
    public let minotaurStart: Int

    /// Compiles a level. The level should be valid (`Level.issues` empty);
    /// out-of-range doors or starts trap.
    public init(_ level: Level) {
        precondition(level.width >= 1 && level.height >= 1 && level.width * level.height <= 256, "Board too large to compile")
        self.width = level.width
        self.height = level.height
        self.tileCount = level.width * level.height
        var masks = [UInt8](repeating: 0, count: level.width * level.height)
        for y in 0 ..< level.height {
            for x in 0 ..< level.width {
                let tile = Tile(x: x, y: y)
                var mask: UInt8 = 0
                for direction in Direction.allCases where level.edges.hasWall(at: tile, side: direction) {
                    mask |= direction.bit
                }
                masks[x + y * level.width] = mask
            }
        }
        self.wallMasks = masks
        (self.columns, self.rows) = Self.coordinateTables(width: level.width, height: level.height)
        var flags = [UInt8](repeating: 0, count: level.width * level.height)
        for tile in level.features.occupiedTiles where level.contains(tile) {
            flags[tile.x + tile.y * level.width] = level.features[tile].rawValue
        }
        self.tileFlags = flags
        self.hasSpikes = flags.contains { $0 & TileFeatures.spikes.rawValue != 0 }
        self.entrance = Self.index(of: level.entrance.tile, width: level.width, height: level.height)
        self.exit = Self.index(of: level.exit.tile, width: level.width, height: level.height)
        self.minotaurStart = Self.index(of: level.minotaurStart, width: level.width, height: level.height)
    }

    /// Builds a compiled level directly from wall masks (used by the
    /// generator, which mutates masks without going through `Level`).
    public init(width: Int, height: Int, wallMasks: [UInt8], tileFlags: [UInt8]? = nil, entrance: Int, exit: Int, minotaurStart: Int) {
        precondition(wallMasks.count == width * height, "Mask count must match the board")
        self.width = width
        self.height = height
        self.tileCount = width * height
        self.wallMasks = wallMasks
        (self.columns, self.rows) = Self.coordinateTables(width: width, height: height)
        let flags = tileFlags ?? [UInt8](repeating: 0, count: width * height)
        precondition(flags.count == width * height, "Flag count must match the board")
        self.tileFlags = flags
        self.hasSpikes = flags.contains { $0 & TileFeatures.spikes.rawValue != 0 }
        self.entrance = entrance
        self.exit = exit
        self.minotaurStart = minotaurStart
    }

    private static func coordinateTables(width: Int, height: Int) -> ([UInt8], [UInt8]) {
        var columns = [UInt8](repeating: 0, count: width * height)
        var rows = [UInt8](repeating: 0, count: width * height)
        for index in 0 ..< width * height {
            columns[index] = UInt8(index % width)
            rows[index] = UInt8(index / width)
        }
        return (columns, rows)
    }

    private static func index(of tile: Tile, width: Int, height: Int) -> Int {
        precondition(tile.x >= 0 && tile.y >= 0 && tile.x < width && tile.y < height, "Tile \(tile) is off the board")
        return tile.x + tile.y * width
    }

    @inlinable
    public func tileIndex(_ tile: Tile) -> Int {
        tile.x + tile.y * width
    }

    @inlinable
    public func tile(at index: Int) -> Tile {
        Tile(x: index % width, y: index / width)
    }

    /// The compact-index offset of one step in `direction`.
    @inlinable
    public func offset(_ direction: Direction) -> Int {
        switch direction {
        case .north: width
        case .east: 1
        case .south: -width
        case .west: -1
        }
    }

    /// Whether the tile at compact index `tile` has spikes.
    @inlinable
    public func isSpike(_ tile: Int) -> Bool {
        tileFlags[tile] & TileFeatures.spikes.rawValue != 0
    }

    /// The initial state: Theseus on the entrance, the Minotaur on its
    /// start, no spikes raised.
    public var initialState: GameState {
        GameState(theseus: UInt8(entrance), minotaur: UInt8(minotaurStart))
    }
}
