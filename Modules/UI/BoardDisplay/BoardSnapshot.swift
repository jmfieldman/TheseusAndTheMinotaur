//
//  BoardSnapshot.swift
//  Copyright © 2026 Theseus.
//

import CoreGraphics
import LevelModel

/// Everything the board renderer draws, as plain values.
public struct BoardSnapshot: Equatable, Sendable {
    public var edges: EdgeGrid
    public var entrance: Door
    public var exit: Door
    public var theseus: Tile?
    public var minotaur: Tile?
    public var isMinotaurPinned: Bool
    /// Draw generator locks on walls and openings.
    public var showsLocks: Bool
    /// Theseus's tiles along a route (an optimal path overlay).
    public var theseusPath: [Tile]
    /// The Minotaur's tiles along the same route.
    public var minotaurPath: [Tile]
    /// A suggested next move from Theseus's tile.
    public var hint: BoardHint?
    public var outcome: BoardOutcome
    /// Tiles with spike traps.
    public var spikes: [Tile]
    /// The spike trap that's currently up, if any.
    public var raisedSpike: Tile?
    /// Tiles whose features the generator may not change (drawn when
    /// `showsLocks`).
    public var lockedTiles: [Tile]
    /// Weight plates, in tint order.
    public var plates: [Tile]
    /// Each plate's linked edges. `edges` holds their current state.
    public var plateLinks: [PlateLink]
    /// Plates someone stands on (drawn sunk).
    public var pressedPlates: Set<Tile>
    /// The plate the plate tool is linking to (drawn with a ring).
    public var selectedPlate: Tile?
    /// Medusa faces, each drawn on its wall with its gaze across the floor.
    public var medusas: [MedusaFace]
    /// The newer mechanics. `edges` already holds their walls as they are
    /// now (turnstile arms, locked gates, toggled doors).
    public var mechanisms: MechanismDisplay

    public init(
        edges: EdgeGrid,
        entrance: Door,
        exit: Door,
        theseus: Tile?,
        minotaur: Tile?,
        isMinotaurPinned: Bool = false,
        showsLocks: Bool = false,
        theseusPath: [Tile] = [],
        minotaurPath: [Tile] = [],
        hint: BoardHint? = nil,
        outcome: BoardOutcome = .ongoing,
        spikes: [Tile] = [],
        raisedSpike: Tile? = nil,
        lockedTiles: [Tile] = [],
        plates: [Tile] = [],
        plateLinks: [PlateLink] = [],
        pressedPlates: Set<Tile> = [],
        selectedPlate: Tile? = nil,
        medusas: [MedusaFace] = [],
        mechanisms: MechanismDisplay = MechanismDisplay(),
    ) {
        self.edges = edges
        self.entrance = entrance
        self.exit = exit
        self.theseus = theseus
        self.minotaur = minotaur
        self.isMinotaurPinned = isMinotaurPinned
        self.showsLocks = showsLocks
        self.theseusPath = theseusPath
        self.minotaurPath = minotaurPath
        self.hint = hint
        self.outcome = outcome
        self.spikes = spikes
        self.raisedSpike = raisedSpike
        self.lockedTiles = lockedTiles
        self.plates = plates
        self.plateLinks = plateLinks
        self.pressedPlates = pressedPlates
        self.selectedPlate = selectedPlate
        self.medusas = medusas
        self.mechanisms = mechanisms
    }

    /// A snapshot of a level at its starting position.
    public init(level: Level, showsLocks: Bool = false) {
        self.init(
            edges: level.edges,
            entrance: level.entrance,
            exit: level.exit,
            theseus: level.entrance.tile,
            minotaur: level.minotaurStart,
            isMinotaurPinned: level.isMinotaurStartPinned,
            showsLocks: showsLocks,
            spikes: level.features.tiles(with: .spikes),
            lockedTiles: level.features.lockedTiles,
            plates: level.features.plates,
            plateLinks: level.features.links,
            medusas: level.features.medusas,
            mechanisms: MechanismDisplay(level: level),
        )
        // Turnstile arms are mechanism walls, not level walls: draw them.
        for turnstile in level.features.mechanisms.turnstiles {
            for direction in turnstile.armDirections {
                edges.setWall(turnstile.pivot.arm(direction), true)
            }
        }
    }

    /// The tiles a face's gaze covers right now: from its own tile straight
    /// out until a wall, stopping short of the Minotaur.
    public func gaze(of face: MedusaFace) -> [Tile] {
        var tiles: [Tile] = []
        var current = face.tile
        let boxes = Set(mechanisms.grooves.map(\.boxTile))
        while current.x >= 0, current.y >= 0, current.x < width, current.y < height, current != minotaur, !boxes.contains(current) {
            tiles.append(current)
            guard !edges.hasWall(at: current, side: face.gaze) else {
                break
            }

            current = current.moved(face.gaze)
        }
        return tiles
    }

    /// Presses the plates under the actors (as the rules do) and flips
    /// their linked edges, so `edges` shows the doors as they are now.
    public mutating func pressPlates() {
        let occupied = Set([theseus, minotaur].compactMap(\.self))
        pressedPlates = Set(plates.filter { occupied.contains($0) })
        for link in plateLinks where pressedPlates.contains(link.plate) {
            edges.setWall(link.edge, !edges.hasWall(link.edge))
        }
    }

    /// The tint index of the plate on `tile`.
    public func plateIndex(_ tile: Tile) -> Int? {
        plates.firstIndex(of: tile)
    }

    public var width: Int {
        edges.width
    }

    public var height: Int {
        edges.height
    }

    /// Theseus stands on a lowered spike trap: it rises when he leaves.
    public var isSpikeArmed: Bool {
        guard let theseus, outcome == .ongoing else {
            return false
        }

        return spikes.contains(theseus) && raisedSpike != theseus
    }
}

public enum BoardHint: Equatable, Sendable {
    case move(Direction)
    case wait
}

public enum BoardOutcome: Equatable, Sendable {
    case ongoing
    case captured
    case impaled
    case petrified
    /// Theseus fell into the chasm (waited on a crumbling floor).
    case fell
    case escaped
}

/// What a point on the board refers to, for editing.
public enum BoardHit: Hashable, Sendable {
    /// An edge of `tile` on `side`. `isBoundary` edges are on the board's rim.
    case edge(tile: Tile, side: Direction, isBoundary: Bool)
    case tile(Tile)
    /// An interior corner (only when the hit test asks for corners).
    case corner(Junction)

    /// The tile the hit is on (for a corner, the tile north-east of it).
    public var tile: Tile {
        switch self {
        case let .edge(tile, _, _): tile
        case let .tile(tile): tile
        case let .corner(junction): Tile(x: junction.x, y: junction.y)
        }
    }
}

/// Maps between board tiles and view coordinates. Tile `(0, 0)` is the
/// bottom-left; a margin around the grid leaves room for the doors.
public struct BoardGeometry: Equatable, Sendable {
    public let size: CGSize
    public let columns: Int
    public let rows: Int
    public let tileSize: CGFloat
    public let origin: CGPoint

    public init(size: CGSize, columns: Int, rows: Int) {
        self.size = size
        self.columns = columns
        self.rows = rows
        // One extra tile of margin (half on each side) for door markers.
        let tile = min(size.width / (CGFloat(columns) + 1), size.height / (CGFloat(rows) + 1))
        self.tileSize = max(tile.rounded(.down), 1)
        let gridWidth = tileSize * CGFloat(columns)
        let gridHeight = tileSize * CGFloat(rows)
        self.origin = CGPoint(x: ((size.width - gridWidth) / 2).rounded(), y: ((size.height - gridHeight) / 2).rounded())
    }

    public var gridRect: CGRect {
        CGRect(x: origin.x, y: origin.y, width: tileSize * CGFloat(columns), height: tileSize * CGFloat(rows))
    }

    /// The rectangle of a tile (row 0 at the bottom).
    public func rect(_ tile: Tile) -> CGRect {
        CGRect(
            x: origin.x + CGFloat(tile.x) * tileSize,
            y: origin.y + CGFloat(rows - 1 - tile.y) * tileSize,
            width: tileSize,
            height: tileSize,
        )
    }

    public func center(_ tile: Tile) -> CGPoint {
        let rect = rect(tile)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    /// The segment along `side` of `tile`.
    public func segment(_ tile: Tile, _ side: Direction) -> (CGPoint, CGPoint) {
        let rect = rect(tile)
        switch side {
        case .north: return (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY))
        case .south: return (CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY))
        case .east: return (CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY))
        case .west: return (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.minX, y: rect.maxY))
        }
    }

    /// The view point of a grid corner.
    public func corner(_ junction: Junction) -> CGPoint {
        CGPoint(x: origin.x + CGFloat(junction.x) * tileSize, y: origin.y + CGFloat(rows - junction.y) * tileSize)
    }

    /// A unit vector pointing out of `side` in view space.
    public func outward(_ side: Direction) -> CGVector {
        switch side {
        case .north: CGVector(dx: 0, dy: -1)
        case .south: CGVector(dx: 0, dy: 1)
        case .east: CGVector(dx: 1, dy: 0)
        case .west: CGVector(dx: -1, dy: 0)
        }
    }

    /// What `point` refers to: an edge if it's within `edgeSlop` (a share of
    /// a tile) of one, otherwise the tile. `nil` outside the board.
    public func hit(_ point: CGPoint, edgeSlop: CGFloat = 0.22, corners: Bool = false) -> BoardHit? {
        let localX = (point.x - origin.x) / tileSize
        let localY = (point.y - origin.y) / tileSize
        let slop = edgeSlop
        guard localX > -slop, localY > -slop, localX < CGFloat(columns) + slop, localY < CGFloat(rows) + slop else {
            return nil
        }

        if corners {
            // Near an interior grid vertex: that corner.
            let vx = localX.rounded()
            let vy = localY.rounded()
            if abs(localX - vx) < slop, abs(localY - vy) < slop {
                let x = Int(vx)
                let y = rows - Int(vy)
                if x >= 1, x <= columns - 1, y >= 1, y <= rows - 1 {
                    return .corner(Junction(x: x, y: y))
                }
            }
        }

        let column = min(max(Int(localX.rounded(.down)), 0), columns - 1)
        let rowFromTop = min(max(Int(localY.rounded(.down)), 0), rows - 1)
        let tile = Tile(x: column, y: rows - 1 - rowFromTop)
        let fx = localX - CGFloat(column)
        let fy = localY - CGFloat(rowFromTop)
        // Distance to each side of the tile, in tile units.
        let candidates: [(Direction, CGFloat)] = [(.north, fy), (.south, 1 - fy), (.west, fx), (.east, 1 - fx)]
        guard let nearest = candidates.min(by: { $0.1 < $1.1 }), nearest.1 < slop else {
            return .tile(tile)
        }

        let neighbor = tile.moved(nearest.0)
        let isBoundary = neighbor.x < 0 || neighbor.y < 0 || neighbor.x >= columns || neighbor.y >= rows
        return .edge(tile: tile, side: nearest.0, isBoundary: isBoundary)
    }
}

/// `LevelModel.Edge`, renamed because SwiftUI also declares an `Edge`.
public typealias BoardEdge = LevelModel.Edge
