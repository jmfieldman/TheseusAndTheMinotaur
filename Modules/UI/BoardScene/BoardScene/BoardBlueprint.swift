//
//  BoardBlueprint.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import simd

/// One axis-aligned box of board geometry, in grid space.
public struct BlueprintBox: Equatable, Sendable {
    public enum WallKind: Equatable, Sendable {
        /// Runs along x (a north or south tile side).
        case horizontal
        /// Runs along z (an east or west tile side).
        case vertical
        /// A block where walls meet.
        case corner
    }

    public enum Surface: Equatable, Sendable {
        /// Procedural stone slabs with the wall gradient.
        case wall(WallKind)
        /// Flat color with a bevelled, grainy finish (door frames, trim).
        case trim
        /// Flat color.
        case flat
    }

    public var min: SIMD3<Float>
    public var size: SIMD3<Float>
    public var color: SIMD3<Float>
    public var surface: Surface
    /// Darkens the floor lightmap.
    public var castsShadow: Bool

    public var max: SIMD3<Float> {
        min + size
    }
}

/// The static board as boxes: the SDL diorama generator's walls, door
/// frames, exit inlay and edge border (`SDL/src/render/diorama_gen.c`),
/// plus the per-tile floor colors. Weight-plate doors are listed apart
/// because they move.
public struct BoardBlueprint: Sendable {
    public var boxes: [BlueprintBox] = []
    /// Interior edges a weight plate links, with their wall box.
    public var linkedWalls: [(edge: Edge, box: BlueprintBox)] = []
    /// Floor color per tile, `[row][column]` (checker plus jitter).
    public var floorColors: [[SIMD3<Float>]] = []
    public var pointLights: [SceneLighting.PointLight] = []

    public static func make(_ stage: BoardStage, style: BoardStyle) -> BoardBlueprint {
        var blueprint = Self()
        let level = stage.level
        var random = DioramaRandom(levelID: level.id)

        // Floor: checker, one brightness jitter per tile, row-major.
        for r in 0 ..< level.height {
            var row: [SIMD3<Float>] = []
            for c in 0 ..< level.width {
                let base = (c + r).isMultiple(of: 2) ? style.palette.floorA : style.palette.floorB
                row.append(base + SIMD3(repeating: random.jitter(style.floorColorJitter)))
            }
            blueprint.floorColors.append(row)
        }

        blueprint.addWalls(level, style: style)
        blueprint.addDoors(level, style: style)
        blueprint.addFeatures(stage, style: style)
        blueprint.addEdgeBorder(level, style: style)

        let exit = stage.geometry.center(level.exit.tile)
        blueprint.pointLights.append(.init(position: SIMD3(exit.x, 0.2, exit.z), color: style.palette.accent * SIMD3(0.8, 0.6, 0.3), radius: 3))
        return blueprint
    }

    // MARK: Walls

    /// Whether a wall runs along the horizontal grid line `vz` from `x = vx`
    /// to `vx + 1` (doors and plate-linked edges excluded).
    static func hasHorizontalWall(_ level: Level, _ vx: Int, _ vz: Int, includeLinked: Bool = false) -> Bool {
        guard vx >= 0, vx < level.width, vz >= 0, vz <= level.height else {
            return false
        }

        if vz == 0 {
            return !isDoor(level, Tile(x: vx, y: 0), .south)
        }
        if vz == level.height {
            return !isDoor(level, Tile(x: vx, y: vz - 1), .north)
        }
        let edge = Edge(tile: Tile(x: vx, y: vz - 1), side: .north)
        if level.features.plate(linking: edge) != nil {
            return includeLinked
        }
        return level.edges.hasWall(edge)
    }

    /// Whether a wall runs along the vertical grid line `vx` from `z = vz`
    /// to `vz + 1`.
    static func hasVerticalWall(_ level: Level, _ vx: Int, _ vz: Int, includeLinked: Bool = false) -> Bool {
        guard vz >= 0, vz < level.height, vx >= 0, vx <= level.width else {
            return false
        }

        if vx == 0 {
            return !isDoor(level, Tile(x: 0, y: vz), .west)
        }
        if vx == level.width {
            return !isDoor(level, Tile(x: vx - 1, y: vz), .east)
        }
        let edge = Edge(tile: Tile(x: vx - 1, y: vz), side: .east)
        if level.features.plate(linking: edge) != nil {
            return includeLinked
        }
        return level.edges.hasWall(edge)
    }

    static func isDoor(_ level: Level, _ tile: Tile, _ side: Direction) -> Bool {
        let door = Door(tile: tile, side: side)
        return door == level.entrance || door == level.exit
    }

    /// A corner block stands where a horizontal and a vertical wall meet
    /// (L, T or cross), never on a straight run or a free end
    /// (`diorama_gen.c:497-501`).
    static func isCorner(_ level: Level, _ vx: Int, _ vz: Int) -> Bool {
        let horizontal = hasHorizontalWall(level, vx - 1, vz) || hasHorizontalWall(level, vx, vz)
        let vertical = hasVerticalWall(level, vx, vz - 1) || hasVerticalWall(level, vx, vz)
        return horizontal && vertical
    }

    private mutating func addWalls(_ level: Level, style: BoardStyle) {
        let half = BoardGeometry.wallThickness / 2
        let height = BoardGeometry.wallHeight
        let trim = half - 0.002
        let color = style.palette.wall

        for vz in 0 ... level.height {
            for vx in 0 ... level.width where Self.isCorner(level, vx, vz) {
                boxes.append(.init(min: SIMD3(Float(vx) - half, 0, Float(vz) - half), size: SIMD3(2 * half, height, 2 * half), color: color, surface: .wall(.corner), castsShadow: true))
            }
        }

        func horizontal(_ vx: Int, _ vz: Int) -> BlueprintBox? {
            let start = Float(vx) + (Self.isCorner(level, vx, vz) ? trim : 0)
            let end = Float(vx + 1) - (Self.isCorner(level, vx + 1, vz) ? trim : 0)
            guard end - start > 0.001 else {
                return nil
            }

            return .init(min: SIMD3(start, 0, Float(vz) - half), size: SIMD3(end - start, height, 2 * half), color: color, surface: .wall(.horizontal), castsShadow: true)
        }

        func vertical(_ vx: Int, _ vz: Int) -> BlueprintBox? {
            let start = Float(vz) + (Self.isCorner(level, vx, vz) ? trim : 0)
            let end = Float(vz + 1) - (Self.isCorner(level, vx, vz + 1) ? trim : 0)
            guard end - start > 0.001 else {
                return nil
            }

            return .init(min: SIMD3(Float(vx) - half, 0, start), size: SIMD3(2 * half, height, end - start), color: color, surface: .wall(.vertical), castsShadow: true)
        }

        for vz in 0 ... level.height {
            for vx in 0 ..< level.width {
                if Self.hasHorizontalWall(level, vx, vz), let box = horizontal(vx, vz) {
                    boxes.append(box)
                } else if !Self.hasHorizontalWall(level, vx, vz), Self.hasHorizontalWall(level, vx, vz, includeLinked: true), var box = horizontal(vx, vz) {
                    box.castsShadow = false
                    linkedWalls.append((Edge(tile: Tile(x: vx, y: vz - 1), side: .north), box))
                }
            }
        }
        for vz in 0 ..< level.height {
            for vx in 0 ... level.width {
                if Self.hasVerticalWall(level, vx, vz), let box = vertical(vx, vz) {
                    boxes.append(box)
                } else if !Self.hasVerticalWall(level, vx, vz), Self.hasVerticalWall(level, vx, vz, includeLinked: true), var box = vertical(vx, vz) {
                    box.castsShadow = false
                    linkedWalls.append((Edge(tile: Tile(x: vx - 1, y: vz), side: .east), box))
                }
            }
        }
    }

    // MARK: Doors and exit

    private mutating func addDoors(_ level: Level, style: BoardStyle) {
        let frameHeight = Float(style.doorFrameBlocks) * 0.1
        let post = BoardGeometry.wallThickness
        let half = post / 2
        for door in [level.entrance, level.exit] {
            let t = door.tile
            switch door.side {
            case .south, .north:
                let z = Float(door.side == .south ? t.y : t.y + 1) - half
                let x0 = Float(t.x)
                boxes.append(.init(min: SIMD3(x0, 0, z), size: SIMD3(post, frameHeight, post), color: style.palette.wall * 0.9, surface: .trim, castsShadow: true))
                boxes.append(.init(min: SIMD3(x0 + 1 - post, 0, z), size: SIMD3(post, frameHeight, post), color: style.palette.wall * 0.9, surface: .trim, castsShadow: true))
                boxes.append(.init(min: SIMD3(x0, frameHeight - 0.06, z), size: SIMD3(1, 0.06, post), color: style.palette.wall * 0.85, surface: .trim, castsShadow: true))

            case .east, .west:
                let x = Float(door.side == .west ? t.x : t.x + 1) - half
                let z0 = Float(t.y)
                boxes.append(.init(min: SIMD3(x, 0, z0), size: SIMD3(post, frameHeight, post), color: style.palette.wall * 0.9, surface: .trim, castsShadow: true))
                boxes.append(.init(min: SIMD3(x, 0, z0 + 1 - post), size: SIMD3(post, frameHeight, post), color: style.palette.wall * 0.9, surface: .trim, castsShadow: true))
                boxes.append(.init(min: SIMD3(x, frameHeight - 0.06, z0), size: SIMD3(post, 0.06, 1), color: style.palette.wall * 0.85, surface: .trim, castsShadow: true))
            }

            // A step outside the door for Theseus to stand on (not in SDL,
            // which left the virtual tile empty).
            let outside = t.moved(door.side)
            let center = SIMD3(Float(outside.x) + 0.5, 0, Float(outside.y) + 0.5)
            boxes.append(.init(min: center - SIMD3(0.45, BoardGeometry.floorThickness, 0.45), size: SIMD3(0.9, BoardGeometry.floorThickness, 0.9), color: style.palette.platformSide * 1.5, surface: .trim, castsShadow: false))
        }

        // The exit inlay and its trim (`diorama_gen.c:725-769`).
        let e = level.exit.tile
        let x = Float(e.x)
        let z = Float(e.y)
        let accent = style.palette.accent
        boxes.append(.init(min: SIMD3(x + 0.15, 0, z + 0.15), size: SIMD3(0.70, 0.02, 0.70), color: accent, surface: .flat, castsShadow: true))
        let trimColor = accent * SIMD3(1.2, 1.1, 0.8)
        boxes.append(.init(min: SIMD3(x + 0.15, 0.02, z + 0.15), size: SIMD3(0.70, 0.006, 0.04), color: trimColor, surface: .flat, castsShadow: false))
        boxes.append(.init(min: SIMD3(x + 0.15, 0.02, z + 0.81), size: SIMD3(0.70, 0.006, 0.04), color: trimColor, surface: .flat, castsShadow: false))
        boxes.append(.init(min: SIMD3(x + 0.15, 0.02, z + 0.19), size: SIMD3(0.04, 0.006, 0.62), color: trimColor, surface: .flat, castsShadow: false))
        boxes.append(.init(min: SIMD3(x + 0.81, 0.02, z + 0.19), size: SIMD3(0.04, 0.006, 0.62), color: trimColor, surface: .flat, castsShadow: false))
    }

    // MARK: Features

    private mutating func addFeatures(_ stage: BoardStage, style: BoardStyle) {
        let level = stage.level
        // Spike traps: a recessed panel with five holes (`diorama_gen.c:832+`).
        for tile in level.features.tiles(with: .spikes) {
            let x = Float(tile.x)
            let z = Float(tile.y)
            boxes.append(.init(min: SIMD3(x + 0.1, 0, z + 0.1), size: SIMD3(0.8, 0.004, 0.8), color: SIMD3(0.35, 0.30, 0.25), surface: .flat, castsShadow: false))
            for pip in SpikeLayout.pips {
                boxes.append(.init(min: SIMD3(x + 0.5 + pip.x - 0.045, 0.004, z + 0.5 + pip.y - 0.045), size: SIMD3(0.09, 0.002, 0.09), color: SIMD3(0.07, 0.06, 0.05), surface: .flat, castsShadow: false))
            }
        }
        // Weight plates: a dark recess under the moving plate.
        for tile in level.features.plates {
            boxes.append(.init(min: SIMD3(Float(tile.x) + 0.12, 0, Float(tile.y) + 0.12), size: SIMD3(0.76, 0.004, 0.76), color: style.wall.gapColor, surface: .flat, castsShadow: false))
        }
        // Medusa faces: a carved green mask on the wall, looking into its tile.
        for face in level.features.medusas {
            let inward = -BoardGeometry.offset(face.side)
            let mid = stage.geometry.center(face.tile) + BoardGeometry.offset(face.side) * 0.5 + inward * (BoardGeometry.wallThickness / 2 + 0.015)
            let along: SIMD3<Float> = face.side == .north || face.side == .south ? [0.24, 0, 0.03] : [0.03, 0, 0.24]
            boxes.append(.init(min: SIMD3(mid.x - along.x / 2, 0.08, mid.z - along.z / 2), size: SIMD3(along.x, 0.16, along.z), color: SIMD3(0.20, 0.55, 0.42), surface: .trim, castsShadow: false))
        }
    }

    // MARK: Edge border

    /// A low ring around the board, 3 cm below the floor (symmetric; the SDL
    /// version left gaps on three sides).
    private mutating func addEdgeBorder(_ level: Level, style: BoardStyle) {
        let w = Float(level.width)
        let h = Float(level.height)
        let color = style.palette.platformSide * 0.9
        let y: Float = -BoardGeometry.floorThickness
        let height = BoardGeometry.floorThickness * 0.8
        for i in 0 ..< max(style.edgeBorderDepth, 1) {
            let inner = 0.5 * Float(i)
            let outer = inner + 0.5
            boxes.append(.init(min: SIMD3(-outer, y, -outer), size: SIMD3(w + 2 * outer, height, 0.5), color: color, surface: .flat, castsShadow: false))
            boxes.append(.init(min: SIMD3(-outer, y, h + inner), size: SIMD3(w + 2 * outer, height, 0.5), color: color, surface: .flat, castsShadow: false))
            boxes.append(.init(min: SIMD3(-outer, y, -inner), size: SIMD3(0.5, height, h + 2 * inner), color: color, surface: .flat, castsShadow: false))
            boxes.append(.init(min: SIMD3(w + inner, y, -inner), size: SIMD3(0.5, height, h + 2 * inner), color: color, surface: .flat, castsShadow: false))
        }
    }
}

/// Spike trap pip positions: a die's five (`diorama_gen.c`, offset 0.175).
public enum SpikeLayout {
    public static let pips: [SIMD2<Float>] = [[0, 0], [-0.175, -0.175], [0.175, -0.175], [-0.175, 0.175], [0.175, 0.175]]
}
