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
    /// Weight plates (`docs/features/weight-plate.md`).
    public let plates: PlateTable
    /// Medusa faces per tile: `Direction.bit` set for each side whose wall
    /// carries a face looking into the tile (`docs/features/medusa-wall.md`).
    public let faceMasks: [UInt8]
    /// Whether any face exists.
    public let hasMedusas: Bool
    /// `tile * 4 + direction`: with the walls at rest, the tile whose wall a
    /// gaze toward `direction` from `tile` ends on if that wall carries a
    /// face looking back, else -1. Empty without faces.
    public let gazeTargets: [Int16]
    public let entrance: Int
    public let exit: Int
    public let minotaurStart: Int
    /// The newer mechanics, or `nil` when the level has none (then the
    /// original fast rules and the dense solver apply).
    public let mechanics: MechanicsTable?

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
        let width = level.width
        let plateTiles = level.features.plates.filter { level.contains($0) }
        self.plates = PlateTable(tileCount: level.width * level.height, plates: plateTiles.map { plate in
            (tile: plate.x + plate.y * width, edges: level.features.links(of: plate).map { PlateTable.LinkedEdge($0, width: width) })
        })
        var faces = [UInt8](repeating: 0, count: level.width * level.height)
        for face in level.features.medusas where level.contains(face.tile) {
            faces[face.tile.x + face.tile.y * width] |= face.side.bit
        }
        self.faceMasks = faces
        self.hasMedusas = faces.contains { $0 != 0 }
        self.gazeTargets = Self.gazeTable(width: level.width, height: level.height, wallMasks: masks, faceMasks: faces)
        self.entrance = Self.index(of: level.entrance.tile, width: level.width, height: level.height)
        self.exit = Self.index(of: level.exit.tile, width: level.width, height: level.height)
        self.minotaurStart = Self.index(of: level.minotaurStart, width: level.width, height: level.height)
        self.mechanics = MechanicsTable.isNeeded(for: level) ? MechanicsTable(level) : nil
    }

    /// Builds a compiled level directly from wall masks (used by the
    /// generator, which mutates masks without going through `Level`).
    public init(
        width: Int,
        height: Int,
        wallMasks: [UInt8],
        tileFlags: [UInt8]? = nil,
        plates: PlateTable? = nil,
        faceMasks: [UInt8]? = nil,
        entrance: Int,
        exit: Int,
        minotaurStart: Int,
        mechanics: MechanicsTable? = nil,
    ) {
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
        self.plates = plates ?? .empty
        let faces = faceMasks ?? [UInt8](repeating: 0, count: width * height)
        precondition(faces.count == width * height, "Face count must match the board")
        self.faceMasks = faces
        self.hasMedusas = faces.contains { $0 != 0 }
        self.gazeTargets = Self.gazeTable(width: width, height: height, wallMasks: wallMasks, faceMasks: faces)
        self.entrance = entrance
        self.exit = exit
        self.minotaurStart = minotaurStart
        self.mechanics = mechanics
    }

    /// Precomputes ``gazeTargets`` for the walls at rest.
    private static func gazeTable(width: Int, height: Int, wallMasks: [UInt8], faceMasks: [UInt8]) -> [Int16] {
        guard faceMasks.contains(where: { $0 != 0 }) else {
            return []
        }

        let count = width * height
        var table = [Int16](repeating: -1, count: count * 4)
        for tile in 0 ..< count {
            for direction in Direction.allCases {
                var current = tile
                while wallMasks[current] & direction.bit == 0 {
                    current += direction.dx + direction.dy * width
                }
                if faceMasks[current] & direction.bit != 0 {
                    table[tile * 4 + Int(direction.rawValue)] = Int16(current)
                }
            }
        }
        return table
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

    /// Whether any weight plate links an edge (otherwise walls never change).
    @inlinable
    public var hasPlates: Bool {
        plates.count > 0
    }

    /// The blocked sides of `tile` with Theseus on `theseus` and the
    /// Minotaur on `minotaur`: the static walls, with the links of every
    /// plate they stand on flipped. Doors react instantly, so every movement
    /// asks this with the actors where they stand at that moment.
    @inlinable @inline(__always)
    public func wallMask(_ tile: Int, theseus: Int, minotaur: Int) -> UInt8 {
        var mask = wallMasks[tile]
        guard plates.count > 0 else {
            return mask
        }

        let underTheseus = Int(plates.plateOf[theseus])
        if underTheseus >= 0 {
            mask ^= plates.toggles[underTheseus * tileCount + tile]
        }
        let underMinotaur = Int(plates.plateOf[minotaur])
        if underMinotaur >= 0, underMinotaur != underTheseus {
            mask ^= plates.toggles[underMinotaur * tileCount + tile]
        }
        return mask
    }

    /// The Medusa face that sees Theseus on `theseus` moving `direction`
    /// (toward it), as `faceTile * 4 + direction`, or -1. The gaze runs from
    /// the face straight out until a wall (live plate doors count); the
    /// Minotaur's body on `minotaur` blocks it. Doesn't check whether the
    /// move itself is blocked.
    @inlinable
    public func petrifyingFace(theseus: Int, direction: Direction, minotaur: Int) -> Int {
        guard hasMedusas else {
            return -1
        }

        let d = Int(direction.rawValue)
        if !hasPlates {
            let target = Int(gazeTargets[theseus * 4 + d])
            guard target >= 0 else {
                return -1
            }

            // The Minotaur blocks the gaze if he stands between them.
            let step = offset(direction)
            var current = theseus
            while current != target {
                current += step
                if current == minotaur {
                    return -1
                }
            }
            return target * 4 + d
        }
        // Plates: walls depend on where the actors stand, so look live.
        var current = theseus
        while wallMask(current, theseus: theseus, minotaur: minotaur) & direction.bit == 0 {
            current += offset(direction)
            if current == minotaur {
                return -1
            }
        }
        return faceMasks[current] & direction.bit != 0 ? current * 4 + d : -1
    }

    /// Number of Medusa faces.
    public var medusaCount: Int {
        faceMasks.reduce(0) { $0 + $1.nonzeroBitCount }
    }

    /// Whether the tile at compact index `tile` has a weight plate.
    @inlinable
    public func isPlate(_ tile: Int) -> Bool {
        plates.count > 0 && plates.plateOf[tile] >= 0
    }

    /// The initial state: Theseus on the entrance, the Minotaur on its
    /// start, no spikes raised.
    public var initialState: GameState {
        initialState(minotaur: minotaurStart)
    }

    /// The initial state with the Minotaur starting on `minotaur`.
    public func initialState(minotaur: Int) -> GameState {
        GameState(theseus: UInt8(entrance), minotaur: UInt8(minotaur), mech: mechanics?.initialMech ?? 0)
    }
}

/// Weight plates flattened for the rules engine: which plate (if any) is on
/// each tile, and for each plate the wall-mask bits it flips on each tile.
/// A plate with no links still counts as a plate but flips nothing.
public struct PlateTable: Sendable, Equatable {
    /// One linked edge as the two wall-mask bits it touches.
    public struct LinkedEdge: Sendable, Equatable {
        public let tileA: Int
        public let bitA: UInt8
        public let tileB: Int
        public let bitB: UInt8

        public init(tileA: Int, bitA: UInt8, tileB: Int, bitB: UInt8) {
            self.tileA = tileA
            self.bitA = bitA
            self.tileB = tileB
            self.bitB = bitB
        }

        public init(_ edge: Edge, width: Int) {
            let neighbor = edge.neighbor
            self.init(tileA: edge.tile.x + edge.tile.y * width, bitA: edge.side.bit, tileB: neighbor.x + neighbor.y * width, bitB: edge.side.opposite.bit)
        }
    }

    /// Plate index per compact tile, or -1.
    public let plateOf: [Int8]
    /// `plate * tileCount + tile`: the wall bits that plate flips on that tile.
    public let toggles: [UInt8]
    /// Number of plates.
    public let count: Int
    /// Compact tile of each plate, by plate index.
    public let tiles: [Int]

    /// No plates: empty tables, so plate-free levels allocate nothing.
    public static let empty = PlateTable(plateOf: [], toggles: [], count: 0, tiles: [])

    private init(plateOf: [Int8], toggles: [UInt8], count: Int, tiles: [Int]) {
        self.plateOf = plateOf
        self.toggles = toggles
        self.count = count
        self.tiles = tiles
    }

    /// The tables for `plates`. `plateOf` and `toggles` are only read when
    /// ``count`` is positive.
    public init(tileCount: Int, plates: [(tile: Int, edges: [LinkedEdge])]) {
        guard !plates.isEmpty else {
            self = .empty
            return
        }

        precondition(plates.count <= Int(Int8.max), "Too many plates")
        var plateOf = [Int8](repeating: -1, count: tileCount)
        var toggles = [UInt8](repeating: 0, count: plates.count * tileCount)
        for (index, plate) in plates.enumerated() {
            plateOf[plate.tile] = Int8(index)
            for edge in plate.edges {
                toggles[index * tileCount + edge.tileA] ^= edge.bitA
                toggles[index * tileCount + edge.tileB] ^= edge.bitB
            }
        }
        self.plateOf = plateOf
        self.toggles = toggles
        self.count = plates.count
        self.tiles = plates.map(\.tile)
    }
}
