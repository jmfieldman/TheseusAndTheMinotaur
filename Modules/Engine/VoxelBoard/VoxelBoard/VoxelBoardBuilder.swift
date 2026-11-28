//
//  VoxelBoardBuilder.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel

/// One step of building a board. Passes run in order on a shared
/// ``BuildContext``; a new mechanic or kind of scenery is a new pass (or a
/// new biome hook), so nothing else changes when one is added.
public protocol BoardBuildPass: Sendable {
    func run(_ ctx: BuildContext)
}

/// Builds a level's ``VoxelBoard`` (`buildLevel` in
/// `research/voxel-art/site/p3-engine.js`). Deterministic: the same level,
/// biome and generator version always give the same board.
public struct VoxelBoardBuilder: Sendable {
    public var passes: [any BoardBuildPass]
    /// Keep walls between blocked and walkable tiles (the study's
    /// "wall off blocked tiles" option; off by default).
    public var keepBlockerWalls = false

    /// The standard passes, in order.
    public static let standardPasses: [any BoardBuildPass] = [
        TerrainPass(), PlinthPass(), FloorPass(), SpikePass(), PlatePass(),
        BlockerPass(), WallPass(), DoorPass(), SpillPass(), LampPass(), DecorPass(),
    ]

    public init(passes: [any BoardBuildPass] = Self.standardPasses) {
        self.passes = passes
    }

    public func build(_ level: Level, biome: any Biome = BiomeCatalog.fallback) -> VoxelBoard {
        let seed = Self.seed(for: level.id)
        let ctx = BuildContext(plan: BoardPlan(level: level), biome: biome, seed: seed)
        ctx.applyBlockers(keepWalls: keepBlockerWalls)
        for pass in passes {
            pass.run(ctx)
        }
        // The study shades with the ten strongest lights.
        let lights = ctx.lights.enumerated().sorted { ($0.element.intensity, -$0.offset) > ($1.element.intensity, -$1.offset) }.prefix(10).map(\.element)
        return VoxelBoard(
            levelID: level.id,
            levelFingerprint: Self.contentHash(level),
            generatorVersion: VoxelBoard.generatorVersion,
            biomeID: biome.id,
            seed: seed,
            width: level.width,
            height: level.height,
            boardOrigin: SIMD2(ctx.tx(0), ctx.tz(0)),
            atmosphere: biome.atmosphere,
            volume: ctx.vol,
            pieces: ctx.pieces,
            lights: lights,
            effects: ctx.effects,
        )
    }

    /// A stable seed from a level id (djb2).
    public static func seed(for id: String) -> Int {
        var h: UInt32 = 5381
        for byte in id.utf8 {
            h = (h &<< 5) &+ h &+ UInt32(byte)
        }
        return Int(h & 0x7FFF_FFFF)
    }

    /// FNV-1a over the level's gameplay content (not its name or notes).
    public static func contentHash(_ level: Level) -> UInt64 {
        var copy = level
        copy.name = ""
        copy.notes = ""
        copy.solverSummary = nil
        copy.generation = nil
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(copy)) ?? Data()
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in data {
            h = (h ^ UInt64(byte)) &* 0x100_0000_01B3
        }
        return h
    }
}

// MARK: - Shared helpers

private let T = VoxelScale.tile
private let FY = VoxelScale.floorY

private func hash(_ a: Int, _ b: Int, _ c: Int, _ s: Int = 0) -> Double {
    VoxelNoise.hash(a, b, c, s)
}

private func jit(_ color: Int, _ amount: Double, _ h: Double) -> Int {
    VoxelColor.jit(color, amount, h)
}

private func shade(_ color: Int, _ factor: Double) -> Int {
    VoxelColor.shade(color, factor)
}

/// A wall voxel: 4×2 bricks staggered by 2, a lighter cap course.
func brickColor(_ ctx: BuildContext, _ x: Int, _ y: Int, _ z: Int, along: Int, line: Int, height h: Int, base: Int) -> Int {
    let course = (y - FY) / 2, brick = Int((Double(along + (course % 2) * 2) / 4).rounded(.down))
    let top = y == FY + h - 1
    let color = top ? jit(ctx.palette.cap, 0.04, hash(x, y, z)) : jit(jit(base, 0.07, hash(brick, course, line, ctx.seed)), 0.025, hash(x, y, z))
    return ctx.biome.wallTint(ctx, x: x, y: y, z: z, top: top, color: color)
}

// MARK: - Passes

/// The biome's ground around the plinth.
public struct TerrainPass: BoardBuildPass {
    public init() {}
    public func run(_ ctx: BuildContext) {
        ctx.biome.terrain(ctx)
    }
}

/// The stone block the board sits on, in 3-high courses of 6-wide bricks.
public struct PlinthPass: BoardBuildPass {
    public init() {}
    public func run(_ ctx: BuildContext) {
        let y0 = ctx.palette.plinthBottom ?? 0
        for z in ctx.pz0 ..< ctx.pz1 {
            for x in ctx.px0 ..< ctx.px1 {
                for y in y0 ..< FY {
                    let course = y / 3, brick = (x + z + (course % 2) * 3) / 6
                    let color = jit(jit(ctx.palette.plinth, 0.1, hash(brick, course, 5, ctx.seed)), 0.03, hash(x, y, z))
                    ctx.vol.set(x, y, z, ctx.biome.plinthTint(ctx, x: x, y: y, z: z, color: color))
                }
            }
        }
        ctx.biome.underside(ctx)
    }
}

/// The two-tone checker with hairline grout (the north and west ring of
/// each tile 14% darker).
public struct FloorPass: BoardBuildPass {
    public init() {}
    public func run(_ ctx: BuildContext) {
        let palette = ctx.palette
        for r in 0 ..< ctx.height {
            for c in 0 ..< ctx.width {
                let light = (r + c) % 2 == 0, tileTint = 1 + (hash(c, r, 1, ctx.seed) - 0.5) * 0.08
                let base = shade(light ? palette.floorA : palette.floorB, tileTint)
                for lz in 0 ..< T {
                    for lx in 0 ..< T {
                        let x = ctx.tx(c) + lx, z = ctx.tz(r) + lz
                        for y in FY - 6 ..< FY - 1 {
                            ctx.vol.set(x, y, z, palette.under)
                        }
                        let blot = VoxelNoise.vnoise(x, z, 5, ctx.seed + 3) * 0.08 - 0.04
                        var color = jit(shade(base, 1 + blot), 0.035, hash(x, 0, z, ctx.seed))
                        color = ctx.biome.floorDetail(ctx, x: x, z: z, lx: lx, lz: lz, color: color)
                        if lx == 0 || lz == 0 {
                            color = shade(color, 0.86)
                        }
                        ctx.vol.set(x, FY - 1, z, color)
                    }
                }
            }
        }
    }
}

/// Spike traps: an iron plate inlaid in the floor, and five spikes in an X
/// as a moving piece.
public struct SpikePass: BoardBuildPass {
    public static let spikeSpots = [(3, 3), (11, 3), (7, 7), (3, 11), (11, 11)]

    public init() {}
    public func run(_ ctx: BuildContext) {
        for tile in ctx.plan.level.features.tiles(with: .spikes) {
            let r = ctx.plan.row(of: tile), c = tile.x
            let x0 = ctx.tx(c), z0 = ctx.tz(r)
            for lz in 2 ... 13 {
                for lx in 2 ... 13 {
                    let x = x0 + lx, z = z0 + lz
                    let rim = lx == 2 || lx == 13 || lz == 2 || lz == 13
                    ctx.vol.set(x, FY - 1, z, rim ? 0x3A3D42 : jit(0x5B6067, 0.05, hash(x, 0, z)))
                }
            }
            ctx.addPiece(.spikes(tile), x0: x0, y0: FY, z0: z0, w: T, h: 5, d: T) { v in
                for (ox, oz) in Self.spikeSpots {
                    v.box(x0 + ox, FY, z0 + oz, 2, 2, 2) { x, y, z in jit(0xA9AFB8, 0.06, hash(x, y, z)) }
                    v.box(x0 + ox, FY + 2, z0 + oz, 1, 2, 1) { _, y, _ in y == FY + 3 ? 0xF0F3F6 : 0xC9CED5 }
                }
            }
        }
    }
}

/// Weight plates: a 10×10 brass plate with a darker rim, as a moving piece.
public struct PlatePass: BoardBuildPass {
    public init() {}
    public func run(_ ctx: BuildContext) {
        for tile in ctx.plan.level.features.plates {
            let r = ctx.plan.row(of: tile), c = tile.x
            let x0 = ctx.tx(c), z0 = ctx.tz(r)
            ctx.addPiece(.plate(tile), x0: x0, y0: FY, z0: z0, w: T, h: 1, d: T) { v in
                for lz in 3 ... 12 {
                    for lx in 3 ... 12 {
                        let rim = lx == 3 || lx == 12 || lz == 3 || lz == 12
                        v.set(x0 + lx, FY, z0 + lz, rim ? 0x86661F : jit(0xCFA53C, 0.05, hash(lx, lz, 7)))
                    }
                }
            }
        }
    }
}

/// Blocked tiles become biome scenery. Computes each blocked column's
/// distance to walkable floor (a two-pass chamfer transform), clears the
/// plinth there, and hands every column to the biome.
public struct BlockerPass: BoardBuildPass {
    public init() {}
    public func run(_ ctx: BuildContext) {
        let plan = ctx.plan
        let nx = ctx.px1 - ctx.px0, nz = ctx.pz1 - ctx.pz0
        let infinity = Float(1E9)
        var mask = [UInt8](repeating: 0, count: nx * nz)
        var dist = [Float](repeating: infinity, count: nx * nz)
        var alone = [UInt8](repeating: 0, count: nx * nz)
        var any = false
        for z in ctx.pz0 ..< ctx.pz1 {
            for x in ctx.px0 ..< ctx.px1 {
                let c = min(ctx.width - 1, max(0, Int((Double(x - ctx.tx(0)) / Double(T)).rounded(.down))))
                let r = min(ctx.height - 1, max(0, Int((Double(z - ctx.tz(0)) / Double(T)).rounded(.down))))
                let i = (z - ctx.pz0) * nx + (x - ctx.px0)
                let inBoard = x >= ctx.tx(0) && x < ctx.tx(ctx.width) && z >= ctx.tz(0) && z < ctx.tz(ctx.height)
                if plan.isBlocked(r, c) {
                    mask[i] = 1
                    any = true
                    alone[i] = plan.isolated[r][c] ? 1 : 0
                } else if inBoard {
                    dist[i] = 0
                }
            }
        }
        guard any else {
            return
        }

        let diagonal = Float(2).squareRoot()
        func relax(_ i: Int, _ j: Int, _ w: Float) {
            if dist[j] + w < dist[i] {
                dist[i] = dist[j] + w
            }
        }
        for z in 0 ..< nz {
            for x in 0 ..< nx {
                let i = z * nx + x
                if x > 0 {
                    relax(i, i - 1, 1)
                }
                if z > 0 {
                    relax(i, i - nx, 1)
                    if x > 0 {
                        relax(i, i - nx - 1, diagonal)
                    }
                    if x < nx - 1 {
                        relax(i, i - nx + 1, diagonal)
                    }
                }
            }
        }
        for z in stride(from: nz - 1, through: 0, by: -1) {
            for x in stride(from: nx - 1, through: 0, by: -1) {
                let i = z * nx + x
                if x < nx - 1 {
                    relax(i, i + 1, 1)
                }
                if z < nz - 1 {
                    relax(i, i + nx, 1)
                    if x < nx - 1 {
                        relax(i, i + nx + 1, diagonal)
                    }
                    if x > 0 {
                        relax(i, i + nx - 1, diagonal)
                    }
                }
            }
        }
        ctx.blockMask = mask
        ctx.blockDistance = dist
        ctx.blockAlone = alone

        for z in ctx.pz0 ..< ctx.pz1 {
            for x in ctx.px0 ..< ctx.px1 {
                let i = (z - ctx.pz0) * nx + (x - ctx.px0)
                guard mask[i] != 0 else {
                    continue
                }

                for y in 0 ..< ctx.sizeY {
                    ctx.vol.clear(x, y, z)
                }
                let edgeDistance = min(x - ctx.px0, ctx.px1 - 1 - x, z - ctx.pz0, ctx.pz1 - 1 - z)
                ctx.biome.blocker(ctx, x: x, z: z, distance: Double(dist[i]), edgeDistance: edgeDistance, alone: alone[i] != 0)
            }
        }
        var tiles: [BlockedTile] = []
        for r in 0 ..< ctx.height {
            for c in 0 ..< ctx.width where plan.isBlocked(r, c) {
                tiles.append(BlockedTile(r: r, c: c, x: ctx.tx(c), z: ctx.tz(r), alone: plan.isolated[r][c]))
            }
        }
        ctx.biome.blockerProps(ctx, tiles: tiles)
    }
}

/// Walls (2 thick × 6 high inside, 4 × 8 on the boundary), Medusa walls,
/// plate-linked bars, and flush joints where walls meet.
public struct WallPass: BoardBuildPass {
    static let medusaFace = [" ssssssss ", "ssFFFFFFss", "sFFFFFFFFs", "FFEEFFEEFF", "FFFFNNFFFF", "FFMMMMMMFF", " FFFFFFFF ", "  FFFFFF  "].map { Array($0) }

    public init() {}

    func height(_ kind: BoardPlan.EdgeKind, boundary: Bool) -> Int {
        if case .medusa = kind {
            return VoxelScale.medusaHeight
        }
        return boundary ? VoxelScale.boundaryHeight : VoxelScale.wallHeight
    }

    public func run(_ ctx: BuildContext) {
        let plan = ctx.plan
        let medusaStone = 0x8D9A7C
        // Horizontal edges: along x.
        for r in 0 ... ctx.height {
            for c in 0 ..< ctx.width {
                let kind = plan.horizontal[r][c], line = ctx.tz(r), boundary = r == 0 || r == ctx.height
                let zRange = r == 0 ? (line - 3) ..< (line + 1) : r == ctx.height ? (line - 1) ..< (line + 3) : (line - 1) ..< (line + 1)
                if kind.isWallLike {
                    let h = height(kind, boundary: boundary)
                    let base =
                        if case .medusa = kind {
                            medusaStone
                        } else {
                            ctx.palette.wall
                        }
                    for y in FY ..< FY + h {
                        for z in zRange {
                            for x in ctx.tx(c) + 1 ..< ctx.tx(c) + T - 1 {
                                ctx.vol.set(x, y, z, brickColor(ctx, x, y, z, along: x - ctx.tx(c), line: line, height: h, base: base))
                            }
                        }
                    }
                    if case let .medusa(normals) = kind {
                        for normal in normals {
                            medusa(ctx, along: ctx.tx(c) + 3, line: line, horizontal: true, outward: normal == .south ? 1 : -1)
                        }
                    }
                } else if case let .linked(plateTile, _) = kind {
                    let edge = Edge(tile: plan.tile(r, c), side: .north)
                    bars(ctx, edge: edge, plate: plateTile, start: ctx.tx(c), line: line, horizontal: true)
                }
            }
        }
        // Vertical edges: along z.
        for r in 0 ..< ctx.height {
            for c in 0 ... ctx.width {
                let kind = plan.vertical[r][c], line = ctx.tx(c), boundary = c == 0 || c == ctx.width
                let xRange = c == 0 ? (line - 3) ..< (line + 1) : c == ctx.width ? (line - 1) ..< (line + 3) : (line - 1) ..< (line + 1)
                if kind.isWallLike {
                    let h = height(kind, boundary: boundary)
                    let base =
                        if case .medusa = kind {
                            medusaStone
                        } else {
                            ctx.palette.wall
                        }
                    for y in FY ..< FY + h {
                        for z in ctx.tz(r) + 1 ..< ctx.tz(r) + T - 1 {
                            for x in xRange {
                                ctx.vol.set(x, y, z, brickColor(ctx, x, y, z, along: z - ctx.tz(r), line: line + 1000, height: h, base: base))
                            }
                        }
                    }
                    if case let .medusa(normals) = kind {
                        for normal in normals {
                            medusa(ctx, along: ctx.tz(r) + 3, line: line, horizontal: false, outward: normal == .east ? 1 : -1)
                        }
                    }
                } else if case let .linked(plateTile, _) = kind {
                    let edge = Edge(tile: plan.tile(r, c - 1), side: .east)
                    bars(ctx, edge: edge, plate: plateTile, start: ctx.tz(r), line: line, horizontal: false)
                }
            }
        }
        // Joints: flush with the tallest wall meeting there.
        for r in 0 ... ctx.height {
            for c in 0 ... ctx.width {
                let incident: [BoardPlan.EdgeKind?] = [
                    r < ctx.height ? plan.vertical[r][c] : nil, r > 0 ? plan.vertical[r - 1][c] : nil,
                    c < ctx.width ? plan.horizontal[r][c] : nil, c > 0 ? plan.horizontal[r][c - 1] : nil,
                ]
                let boundary = r == 0 || r == ctx.height || c == 0 || c == ctx.width
                var h = 0
                for kind in incident.compactMap(\.self) where kind != .open {
                    h = max(h, height(kind, boundary: boundary))
                }
                guard h > 0 else {
                    continue
                }

                let lx = ctx.tx(c), lz = ctx.tz(r)
                let xRange = c == 0 ? (lx - 3) ..< (lx + 1) : c == ctx.width ? (lx - 1) ..< (lx + 3) : (lx - 1) ..< (lx + 1)
                let zRange = r == 0 ? (lz - 3) ..< (lz + 1) : r == ctx.height ? (lz - 1) ..< (lz + 3) : (lz - 1) ..< (lz + 1)
                for y in FY ..< FY + h {
                    for z in zRange {
                        for x in xRange {
                            let top = y == FY + h - 1
                            var color = top ? jit(ctx.palette.cap, 0.04, hash(x, y, z)) : jit(jit(ctx.palette.wall, 0.07, hash((y - FY) / 2, r * 31 + c, 77, ctx.seed)), 0.025, hash(x, y, z))
                            color = ctx.biome.wallTint(ctx, x: x, y: y, z: z, top: top, color: color)
                            ctx.vol.set(x, y, z, color)
                        }
                    }
                }
            }
        }
    }

    /// Plate-linked bars: six 1×2 bars on 2-voxel spacing with two rails,
    /// level with the walls (the study's locking gate), as a moving piece.
    func bars(_ ctx: BuildContext, edge: Edge, plate _: Tile, start: Int, line: Int, horizontal: Bool) {
        let x0 = horizontal ? start : line - 1, z0 = horizontal ? line - 1 : start
        let w = horizontal ? T : 2, d = horizontal ? 2 : T
        ctx.addPiece(.linkedEdge(edge), x0: x0, y0: FY, z0: z0, w: w, h: VoxelScale.wallHeight, d: d) { v in
            for a in 1 ..< T - 1 {
                for y in FY ..< FY + VoxelScale.wallHeight {
                    for b in -1 ..< 1 {
                        let rail = y == FY + VoxelScale.wallHeight - 1 || y == FY + 3
                        if !rail, a % 2 != 0 {
                            continue
                        }
                        if rail, b == -1, y == FY + 3 {
                            continue
                        }

                        let x = horizontal ? start + a : line + b, z = horizontal ? line + b : start + a
                        v.set(x, y, z, rail ? 0x5D646E : jit(0x454B54, 0.08, hash(x, y, z)))
                    }
                }
            }
        }
    }

    /// A 10×8 Medusa face in relief on a wall surface, glowing eyes, moss on
    /// top. `outward` is +1 when the face looks toward +x/+z.
    func medusa(_ ctx: BuildContext, along start: Int, line: Int, horizontal: Bool, outward: Int) {
        // The wall occupies line-1 ..< line+1 across; the face sits one voxel proud.
        let surface = outward > 0 ? line + 1 : line - 2
        func put(_ a: Int, _ y: Int, _ across: Int, _ color: Int, _ glow: VoxelGlow = .off) {
            if horizontal {
                ctx.vol.set(a, y, across, color, glow)
            } else {
                ctx.vol.set(across, y, a, color, glow)
            }
        }
        for (i, row) in Self.medusaFace.enumerated() {
            let y = FY + 9 - i
            for (j, ch) in row.enumerated() where ch != " " {
                // Mirror the face when it looks the other way so it isn't reversed.
                let a = outward > 0 ? start + j : start + 9 - j
                let x = horizontal ? a : surface, z = horizontal ? surface : a
                switch ch {
                case "E": put(a, y, surface, 0x7DFF8A, .bright)
                case "s": put(a, y, surface, jit(0x4F8A3C, 0.12, hash(x, y, z)))
                case "N": put(a, y, surface, 0x6F7B60)
                case "M": put(a, y, surface, 0x3A4234)
                default: put(a, y, surface, jit(0xA3AE8F, 0.05, hash(x, y, z)))
                }
            }
        }
        for j in 0 ..< 12 where hash(j, 1, start) > 0.35 {
            put(start - 1 + j, FY + 10, surface - outward * (1 + j % 2), jit(0x4F8A3C, 0.12, hash(j, 2, 3)))
        }
        let lightAcross = Double(surface + outward * 3)
        let lightAlong = Double(start + 5)
        ctx.addLight(x: horizontal ? lightAlong : lightAcross, y: Double(FY + 7), z: horizontal ? lightAcross : lightAlong, color: 0x7DFF8A, intensity: 4, distance: 22)
    }
}

/// Doors: a flat corridor at floor height running off the scene, gateposts
/// with lantern caps (gold at the exit), and at the entrance the floor
/// slots and portcullis that rises behind Theseus.
public struct DoorPass: BoardBuildPass {
    public init() {}

    public func run(_ ctx: BuildContext) {
        let palette = ctx.palette
        for door in ctx.doors {
            let direction = door.side == .north || door.side == .west ? -1 : 1
            let far = direction < 0 ? 0 : (door.horizontal ? ctx.sizeZ : ctx.sizeX)
            // On a map, corridors stop a short way out (paths carry on).
            let length = abs(far - door.line)
            let frame = DoorFrame(door: door, direction: direction, length: ctx.isMap ? min(length, MapBoardBuilder.corridorLength) : length)
            let base = palette.plinthBottom ?? 0
            let span0 = door.span0, span1 = door.span1
            for s in 0 ..< frame.length {
                for k in span0 - 6 ..< span1 + 6 {
                    for y in base ..< ctx.sizeY {
                        frame.clear(&ctx.vol, frame.a(s), k, y)
                    }
                }
            }
            for s in 0 ..< frame.length {
                for k in span0 - 6 ..< span1 + 6 {
                    let inPath = k >= span0 && k < span1, edge = k >= span0 - 2 && k < span1 + 2
                    if ctx.biome.corridorBase(ctx, frame: frame, door: door, a: frame.a(s), k: k, s: s) {
                        // The biome built the base.
                    } else if inPath || edge {
                        for y in base ..< FY - 1 {
                            frame.put(&ctx.vol, frame.a(s), k, y, palette.plinth)
                        }
                    }
                    if inPath {
                        let fade = max(0.5, 1 - Double(s) / (Double(frame.length) * 1.6))
                        var color = jit(shade(palette.path ?? palette.floorB, fade * ((s >> 2) % 2 != 0 ? 0.96 : 1)), 0.04, hash(s, k, 3))
                        // The finish line: a faint checkerboard of 2-voxel squares
                        // on the tile-sized patch Theseus steps out onto, since
                        // he wins by leaving the board.
                        if door.isExit, s >= 1, s <= T - 2 {
                            let light = (((k - span0) >> 1) + ((s - 1) >> 1)) % 2 == 0
                            color = VoxelColor.mix(color, light ? 0xF4F2EC : 0x1C1C20, light ? 0.42 : 0.32)
                        }
                        frame.put(&ctx.vol, frame.a(s), k, FY - 1, color)
                    } else if edge {
                        let h = s < 8 ? VoxelScale.boundaryHeight - 2 : 2
                        for y in FY - 1 ..< FY + h {
                            let a = frame.a(s)
                            let color = y == FY + h - 1 ? jit(palette.cap, 0.04, hash(s, y, k)) : y < FY ? palette.plinth : brickColor(ctx, a, y, k, along: s, line: k, height: 99, base: palette.wall)
                            frame.put(&ctx.vol, a, k, y, color)
                        }
                    }
                }
            }
            // Gateposts with lantern caps.
            let glow = door.isExit ? 0xFFD27A : (palette.doorGlow ?? 0x6FE3EF)
            let top = VoxelScale.gateTop
            for k0 in [span0 - 4, span1] {
                for s in -1 ..< 3 {
                    for k in k0 ..< k0 + 4 {
                        for y in FY ..< top {
                            let color = y == top - 1 ? jit(palette.cap, 0.04, hash(s, y, k)) : jit(shade(palette.post, ((y - FY) / 3) % 2 != 0 ? 0.92 : 1), 0.04, hash(s, y, k))
                            frame.put(&ctx.vol, frame.a(s), k, y, color)
                        }
                    }
                }
                for s in 0 ..< 2 {
                    for k in k0 + 1 ..< k0 + 3 {
                        let p = frame.position(frame.a(s), k)
                        ctx.vol.set(p.x, top, p.z, glow, .bright, channel: .flicker)
                        frame.put(&ctx.vol, frame.a(s), k, top + 1, 0x2A2D33)
                    }
                }
                let p = frame.position(frame.a(1), k0 + 2)
                ctx.addLight(x: Double(p.x), y: Double(top + 2), z: Double(p.z), color: glow, intensity: door.isExit ? 5 : 6, distance: 30)
            }
            if !door.isExit {
                for k in span0 ..< span1 {
                    frame.put(&ctx.vol, frame.a(1), k, FY - 1, (k - span0) % 2 == 1 ? 0x1A1C1E : shade(palette.path ?? palette.floorB, 0.7))
                }
                portcullis(ctx, frame: frame)
            }
        }
    }

    /// Spiked iron bars, three deep, built raised (closed) as a piece; the
    /// renderer keeps it sunk in its floor slots until Theseus is in.
    func portcullis(_ ctx: BuildContext, frame: DoorFrame) {
        let door = frame.door
        let a0 = min(frame.a(0), frame.a(2)), k0 = door.span0 - 1
        let w = door.horizontal ? door.span1 - door.span0 + 2 : 3
        let d = door.horizontal ? 3 : door.span1 - door.span0 + 2
        let origin = frame.position(a0, k0)
        ctx.addPiece(.entranceGate, x0: origin.x, y0: FY, z0: origin.z, w: w, h: VoxelScale.portcullisHeight + 2, d: d) { v in
            let h = VoxelScale.portcullisHeight
            for s in 0 ..< 3 {
                for k in door.span0 - 1 ..< door.span1 + 1 {
                    let bar = (k - door.span0) % 2 == 1
                    for y in FY ..< FY + h {
                        let rail = y == FY + 2 || y >= FY + h - 2
                        if bar || rail {
                            frame.put(&v, frame.a(s), k, y, rail ? (y == FY + h - 1 ? 0x22262C : 0x3A3F46) : jit(0x30353C, 0.08, hash(k, y, s)))
                        }
                    }
                    if bar, s == 1 {
                        frame.put(&v, frame.a(s), k, FY + h, 0xB8BEC6)
                        frame.put(&v, frame.a(s), k, FY + h + 1, 0xE6E9EE)
                    }
                }
            }
        }
    }
}

/// Biome debris on plain floor tiles near the board's edge.
public struct SpillPass: BoardBuildPass {
    public init() {}
    public func run(_ ctx: BuildContext) {
        let plan = ctx.plan
        let skip: Set<Tile> = [plan.level.entrance.tile, plan.level.exit.tile]
        for r in 0 ..< ctx.height {
            for c in 0 ..< ctx.width {
                guard !plan.isBlocked(r, c), plan.features(r, c).isEmpty, !skip.contains(plan.tile(r, c)) else {
                    continue
                }

                for lz in 1 ..< T - 1 {
                    for lx in 1 ..< T - 1 {
                        let x = ctx.tx(c) + lx, z = ctx.tz(r) + lz
                        let d = min(x - ctx.tx(0), ctx.tx(ctx.width) - x, z - ctx.tz(0), ctx.tz(ctx.height) - z)
                        guard d <= 26, ctx.vol.solid(x, FY - 1, z), !ctx.vol.solid(x, FY, z),
                              let spill = ctx.biome.spill(ctx, x: x, z: z, distance: d)
                        else {
                            continue
                        }

                        ctx.vol.set(x, FY, z, spill.color, spill.glow)
                    }
                }
            }
        }
    }
}

/// A lamp at each plinth corner.
public struct LampPass: BoardBuildPass {
    public init() {}
    public func run(_ ctx: BuildContext) {
        for spot in ctx.lampSpots {
            ctx.biome.lamp(ctx, x: spot.x, z: spot.z)
        }
    }
}

/// The biome's props around the board.
public struct DecorPass: BoardBuildPass {
    public init() {}
    public func run(_ ctx: BuildContext) {
        ctx.biome.decorate(ctx)
    }
}
