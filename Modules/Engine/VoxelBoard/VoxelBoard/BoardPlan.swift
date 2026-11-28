//
//  BoardPlan.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// A level read for building scenery: which tiles are floor and which are
/// blocked, what stands on every edge, and where the doors are.
///
/// Rows run from the north (row 0, far from the camera) to the south, and
/// columns from the west, like the research maps
/// (`research/voxel-art/site/p3-engine.js`, `genMap`). Voxel x follows the
/// column and voxel z follows the row, so +z points at the camera.
public struct BoardPlan: Sendable {
    /// What stands on an edge.
    public enum EdgeKind: Equatable, Sendable {
        case open
        case wall
        /// A wall carrying Medusa faces. `normals` are the directions the
        /// faces look (each face sits on the wall's surface on that side).
        case medusa(normals: [Direction])
        /// A wall a weight plate opens (`closedAtRest`) or a gap it closes.
        case linked(plate: Tile, closedAtRest: Bool)
        case entrance
        case exit

        public var isSolid: Bool {
            switch self {
            case .wall, .medusa: true
            case let .linked(_, closed): closed
            case .open, .entrance, .exit: false
            }
        }

        /// Walls that block sight-lines in the builder (joints, wall heights).
        public var isWallLike: Bool {
            switch self {
            case .wall, .medusa: true
            case .open, .linked, .entrance, .exit: false
            }
        }
    }

    /// A door in the boundary.
    public struct DoorSpot: Equatable, Sendable {
        public var side: Direction
        /// Column for north and south doors, row for east and west.
        public var index: Int
        public var isExit: Bool
    }

    public let width: Int
    public let height: Int
    public let level: Level
    /// `blocked[r][c]`: the tile can never be entered and becomes scenery.
    public private(set) var blocked: [[Bool]]
    /// Whether a blocked tile has no blocked neighbor.
    public private(set) var isolated: [[Bool]]
    /// `horizontal[r][c]`: the edge along the north side of row `r`;
    /// `r == height` is the south boundary.
    public private(set) var horizontal: [[EdgeKind]]
    /// `vertical[r][c]`: the edge along the west side of column `c`;
    /// `c == width` is the east boundary.
    public private(set) var vertical: [[EdgeKind]]
    public let doors: [DoorSpot]

    public init(level: Level) {
        self.level = level
        let width = level.width, height = level.height
        self.width = width
        self.height = height
        let edges = level.edges
        let features = level.features

        func edgeKind(_ edge: Edge) -> EdgeKind {
            if let plate = features.plate(linking: edge) {
                return .linked(plate: plate, closedAtRest: edges.hasWall(edge))
            }
            guard edges.hasWall(edge) else {
                return .open
            }

            let faces = features.medusas(on: edge)
            return faces.isEmpty ? .wall : .medusa(normals: faces.map(\.side.opposite))
        }

        func tile(_ r: Int, _ c: Int) -> Tile {
            Tile(x: c, y: height - 1 - r)
        }

        var horizontal = [[EdgeKind]](repeating: [EdgeKind](repeating: .wall, count: width), count: height + 1)
        var vertical = [[EdgeKind]](repeating: [EdgeKind](repeating: .wall, count: width + 1), count: height)
        for r in 1 ..< max(1, height) {
            for c in 0 ..< width {
                horizontal[r][c] = edgeKind(Edge(tile: tile(r, c), side: .north))
            }
        }
        for r in 0 ..< height {
            for c in 1 ..< max(1, width) {
                vertical[r][c] = edgeKind(Edge(tile: tile(r, c - 1), side: .east))
            }
        }

        var doors: [DoorSpot] = []
        for (door, isExit) in [(level.entrance, false), (level.exit, true)] {
            let r = height - 1 - door.tile.y, c = door.tile.x
            let kind: EdgeKind = isExit ? .exit : .entrance
            switch door.side {
            case .north:
                horizontal[0][c] = kind
                doors.append(DoorSpot(side: .north, index: c, isExit: isExit))

            case .south:
                horizontal[height][c] = kind
                doors.append(DoorSpot(side: .south, index: c, isExit: isExit))

            case .west:
                vertical[r][0] = kind
                doors.append(DoorSpot(side: .west, index: r, isExit: isExit))

            case .east:
                vertical[r][width] = kind
                doors.append(DoorSpot(side: .east, index: r, isExit: isExit))
            }
        }
        self.doors = doors

        // A tile walled on all four sides can never be entered. (A level
        // flag for blocked tiles will join this when the editor has one.)
        let special: Set<Tile> = [level.entrance.tile, level.exit.tile, level.minotaurStart]
        var blocked = [[Bool]](repeating: [Bool](repeating: false, count: width), count: height)
        for r in 0 ..< height {
            for c in 0 ..< width {
                let t = tile(r, c)
                guard !special.contains(t), features[t].isEmpty else {
                    continue
                }

                let sides = [horizontal[r][c], horizontal[r + 1][c], vertical[r][c], vertical[r][c + 1]]
                blocked[r][c] = sides.allSatisfy(\.isWallLike)
            }
        }
        self.blocked = blocked
        self.horizontal = horizontal
        self.vertical = vertical
        self.isolated = blocked
        for r in 0 ..< height {
            for c in 0 ..< width where blocked[r][c] {
                isolated[r][c] = ![(r - 1, c), (r + 1, c), (r, c - 1), (r, c + 1)].contains { isBlocked($0.0, $0.1) }
            }
        }
    }

    public func isBlocked(_ r: Int, _ c: Int) -> Bool {
        r >= 0 && c >= 0 && r < height && c < width && blocked[r][c]
    }

    /// The level tile at a plan row and column.
    public func tile(_ r: Int, _ c: Int) -> Tile {
        Tile(x: c, y: height - 1 - r)
    }

    /// The plan row of a level tile.
    public func row(of tile: Tile) -> Int {
        height - 1 - tile.y
    }

    public func features(_ r: Int, _ c: Int) -> TileFeatures {
        level.features[tile(r, c)]
    }

    public var exitTile: (r: Int, c: Int) {
        (row(of: level.exit.tile), level.exit.tile.x)
    }

    /// Opens the scenery up: drops walls between two blocked tiles, the
    /// boundary next to a blocked tile and, unless `keepWalls`, walls
    /// between blocked and walkable tiles (`applyBlockers`).
    public mutating func applyBlockers(keepWalls: Bool) {
        func drop(_ kind: EdgeKind) -> EdgeKind {
            kind == .entrance || kind == .exit ? kind : .open
        }
        for r in 0 ... height {
            for c in 0 ..< width {
                let a = isBlocked(r - 1, c), b = isBlocked(r, c), edge = r == 0 || r == height
                if (a && b) || (edge && (a || b)) || (!keepWalls && (a || b)) {
                    horizontal[r][c] = drop(horizontal[r][c])
                }
            }
        }
        for r in 0 ..< height {
            for c in 0 ... width {
                let a = isBlocked(r, c - 1), b = isBlocked(r, c), edge = c == 0 || c == width
                if (a && b) || (edge && (a || b)) || (!keepWalls && (a || b)) {
                    vertical[r][c] = drop(vertical[r][c])
                }
            }
        }
    }
}
