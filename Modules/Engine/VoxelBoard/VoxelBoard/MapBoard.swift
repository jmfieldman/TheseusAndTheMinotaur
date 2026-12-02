//
//  MapBoard.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel

/// Where a biome map's levels sit, and its decorative paths
/// (`docs/design/game-structure.md#Maps (decided 2026-11-28)`). Tiles:
/// x east, y south from the map's north-west corner; the map scrolls
/// vertically, so later levels sit lower.
public struct MapLayout: Sendable {
    public struct Entry: Sendable {
        public var level: Level
        /// The level's north-west tile on the map.
        public var x: Int
        public var y: Int

        public init(level: Level, x: Int, y: Int) {
            self.level = level
            self.x = x
            self.y = y
        }
    }

    /// The map's id (the biome's), for seeds and chunk names.
    public var id: String
    /// Map size in tiles.
    public var width: Int
    public var height: Int
    public var entries: [Entry]
    /// Decorative paths as tile points; empty means one path from each
    /// level's exit to the next level's entrance.
    public var paths: [[SIMD2<Int>]]
    /// Extra exit-to-entrance paths to levels off this map (the zone above
    /// or below on the climb), in this map's tiles; drawn as far as the map
    /// reaches, so the neighbor drawing the same path continues it.
    public var links: [(from: Entry, to: Entry)] = []
    /// Varies the ground; change it to reroll a map.
    public var seed: Int
    /// A transition band at the bottom of the map, blending into the zone
    /// below (`docs/design/the-climb.md#Blended transitions`).
    public var blend: Blend?
    /// Rows at the top that are built (so terrain continues across a band
    /// above) but not saved: the zone above saves them, blended.
    public var cropTop: Int

    /// The band at the bottom of a climb segment: its last `rows` rows mix
    /// this map's terrain with the terrain of `below`'s top `rows` rows.
    public struct Blend: Sendable {
        public var biome: any Biome
        /// The zone below's own map frame (its band rows at the top).
        public var below: [MapLayout]
        public var rows: Int

        public init(biome: any Biome, below: MapLayout, rows: Int) {
            self.biome = biome
            self.below = [below]
            self.rows = rows
        }
    }

    public init(id: String, width: Int, height: Int, entries: [Entry], paths: [[SIMD2<Int>]] = [], seed: Int = 0, blend: Blend? = nil, cropTop: Int = 0) {
        self.id = id
        self.width = width
        self.height = height
        self.entries = entries
        self.paths = paths
        self.seed = seed
        self.blend = blend
        self.cropTop = cropTop
    }

    /// Ground to leave above the first level and below the last, tiles:
    /// enough that a level at play zoom on the tallest phone shows map, not
    /// sky, so the zoom into the level screen matches.
    public static let topRoom = 6
    public static let bottomRoom = 8

    /// The smallest map holding every level with room around it.
    public static func fittedSize(_ entries: [Entry], room: Int = 3) -> (width: Int, height: Int) {
        let right = entries.map { $0.x + $0.level.width }.max() ?? 0
        let bottom = entries.map { $0.y + $0.level.height }.max() ?? 0
        return (right + room, bottom + bottomRoom)
    }
}

/// One level's place on a map, in tiles.
public struct MapLevel: Sendable, Equatable, Codable {
    public var id: String
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
}

/// A built biome map: the ground and every level at its place, split into
/// horizontal chunks so the game only meshes what's on screen. Each chunk
/// is a ``VoxelBoard`` whose volume sits at its place in map voxels.
public struct VoxelMap: Sendable, Equatable {
    public var id: String
    /// A fingerprint of the layout (level content included) it was built from.
    public var fingerprint: UInt64
    public var generatorVersion: Int
    public var biomeID: String
    /// Tiles.
    public var width: Int
    public var height: Int
    public var atmosphere: Atmosphere
    public var levels: [MapLevel]
    public var chunks: [VoxelBoard]
    /// Each level's moving pieces (spikes, plates, plate bars, the
    /// portcullis), by level id: a ``VoxelBoard`` with an empty volume whose
    /// ``VoxelBoard/boardOrigin`` is the level's north-west corner in map
    /// voxels. The game poses them at rest on the map and animates them
    /// when the level is played.
    public var levelPieces: [String: VoxelBoard] = [:]
}

/// Builds a ``VoxelMap``: the biome's terrain over the whole map (with each
/// level's plinth as "the board" it measures distance to), decorative
/// paths, then every level built in place by the standard level passes.
/// Deterministic for a layout and biome.
public struct MapBoardBuilder: Sendable {
    /// Bumped when the map output for the same layout changes.
    public static let version = 3
    /// How far door corridors run out on a map, voxels.
    public static let corridorLength = 28
    /// Chunk height, tiles.
    public static let chunkTiles = 12

    /// The passes run for each level (everything but terrain).
    public var levelPasses: [any BoardBuildPass] = [
        PlinthPass(), FloorPass(), SpikePass(), PlatePass(), BlockerPass(), WallPass(), DoorPass(), SpillPass(), LampPass(), DecorPass(),
    ]

    public init() {}

    /// The seed a map's ground uses (also when a zone above rebuilds this
    /// map's top rows for its band).
    static func seed(for layout: MapLayout) -> Int {
        VoxelBoardBuilder.seed(for: "map:\(layout.id)") &+ layout.seed
    }

    /// A context holding a map frame's terrain only.
    static func terrainContext(_ layout: MapLayout, biome: any Biome) -> BuildContext {
        let t = VoxelScale.tile
        let ctx = BuildContext(
            map: layout.width * t, layout.height * t,
            plinths: layout.entries.map { ($0.x, $0.y, $0.level.width, $0.level.height) },
            firstPlan: BoardPlan(level: layout.entries.first?.level ?? Self.placeholder), biome: biome, seed: seed(for: layout),
        )
        biome.terrain(ctx)
        return ctx
    }

    public func build(_ layout: MapLayout, biome: any Biome) -> VoxelMap {
        let t = VoxelScale.tile
        let seed = Self.seed(for: layout)
        let plans = layout.entries.map { BoardPlan(level: $0.level) }
        let ctx = Self.terrainContext(layout, biome: biome)
        if let blend = layout.blend, let below = blend.below.first {
            Self.blendBand(into: ctx, rows: blend.rows, below: Self.terrainContext(below, biome: blend.biome))
        }
        drawPaths(ctx, layout: layout)

        // Which pieces each level's passes made.
        var pieceRanges: [String: Range<Int>] = [:]
        for (entry, plan) in zip(layout.entries, plans) {
            ctx.focus(on: plan, x: entry.x, z: entry.y)
            ctx.applyBlockers(keepWalls: false)
            let first = ctx.pieces.count
            for pass in levelPasses {
                pass.run(ctx)
            }
            pieceRanges[entry.level.id] = first ..< ctx.pieces.count
        }
        let (pieces, effects) = settlePieces(ctx)

        // Drop the rows above that the zone above saves.
        let dz = layout.cropTop * t
        let volume = Self.cropped(ctx.vol, from: dz)
        let (shiftedPieces, shiftedEffects) = Self.cropped(pieces: pieces, effects: effects, dz: dz)
        let shiftedLights = ctx.lights.map { Self.shifted($0, dz: dz) }
        let height = layout.height - layout.cropTop

        let levels = layout.entries.map { MapLevel(id: $0.level.id, x: $0.x, y: $0.y - layout.cropTop, width: $0.level.width, height: $0.level.height) }
        let fingerprint = Self.contentHash(layout, biome: biome)
        let chunks = Self.chunk(volume, pieces: shiftedPieces, effects: shiftedEffects, lights: shiftedLights, id: layout.id, width: layout.width, height: height, biomeID: biome.id, atmosphere: biome.atmosphere, seed: seed, fingerprint: fingerprint, version: Self.combinedVersion)
        var levelPieces: [String: VoxelBoard] = [:]
        for entry in layout.entries {
            let range = pieceRanges[entry.level.id] ?? 0 ..< 0
            let mechanisms = ctx.pieces[range]
                .filter {
                    if case .ambient = $0.role {
                        false
                    } else {
                        true
                    }
                }
                .map { Self.shifted($0, dz: dz) }
            let y = entry.y - layout.cropTop
            let x0 = Float(entry.x * t), z0 = Float(y * t)
            let x1 = Float((entry.x + entry.level.width) * t), z1 = Float((y + entry.level.height) * t)
            let near = shiftedLights.filter { $0.position.x > x0 - 48 && $0.position.x < x1 + 48 && $0.position.z > z0 - 48 && $0.position.z < z1 + 48 }
            let lights = near.enumerated().sorted { ($0.element.intensity, -$0.offset) > ($1.element.intensity, -$1.offset) }.prefix(10).map(\.element)
            levelPieces[entry.level.id] = VoxelBoard(
                levelID: entry.level.id,
                levelFingerprint: VoxelBoardBuilder.contentHash(entry.level),
                generatorVersion: Self.combinedVersion,
                biomeID: biome.id,
                seed: seed,
                width: entry.level.width,
                height: entry.level.height,
                boardOrigin: SIMD2(entry.x * t, y * t),
                atmosphere: biome.atmosphere,
                volume: VoxelVolume(1, 1, 1),
                pieces: mechanisms,
                lights: lights,
                effects: [],
            )
        }
        return VoxelMap(id: layout.id, fingerprint: fingerprint, generatorVersion: Self.combinedVersion, biomeID: biome.id, width: layout.width, height: height, atmosphere: biome.atmosphere, levels: levels, chunks: chunks, levelPieces: levelPieces)
    }

    /// The map builder's version together with the level builder's.
    public static var combinedVersion: Int {
        VoxelBoard.generatorVersion * 1000 + version
    }

    // MARK: Paths

    /// Paths as a band of the biome's path color laid on the ground.
    private func drawPaths(_ ctx: BuildContext, layout: MapLayout) {
        let t = VoxelScale.tile
        var polylines: [[SIMD2<Int>]] = layout.paths.map { $0.map { $0 &* t &+ t / 2 } }
        var pairs: [(from: MapLayout.Entry, to: MapLayout.Entry)] = layout.links
        if polylines.isEmpty {
            pairs += zip(layout.entries, layout.entries.dropFirst()).map { ($0, $1) }
        }
        for (a, b) in pairs {
            let start = Self.doorEnd(a, door: a.level.exit)
            let end = Self.doorEnd(b, door: b.level.entrance)
            // Through the gap between the two levels: up or down from the
            // exit, across, then on to the entrance.
            let middle =
                if b.y >= a.y + a.level.height {
                    ((a.y + a.level.height) * t + b.y * t) / 2
                } else if a.y >= b.y + b.level.height {
                    ((b.y + b.level.height) * t + a.y * t) / 2
                } else {
                    (start.y + end.y) / 2
                }
            polylines.append([start, SIMD2(start.x, middle), SIMD2(end.x, middle), end])
        }

        let palette = ctx.palette
        let color = palette.path ?? palette.floorB
        let radius = 3
        for line in polylines {
            for (p, q) in zip(line, line.dropFirst()) {
                let steps = max(abs(q.x - p.x), abs(q.y - p.y), 1)
                for i in 0 ... steps {
                    let cx = p.x + (q.x - p.x) * i / steps, cz = p.y + (q.y - p.y) * i / steps
                    for dz in -radius ... radius {
                        for dx in -radius ... radius where dx * dx + dz * dz <= radius * radius + 1 {
                            let x = cx + dx, z = cz + dz
                            guard x >= 0, z >= 0, x < ctx.sizeX, z < ctx.sizeZ, !ctx.inPlinth(x, z) else {
                                continue
                            }

                            let key = z * ctx.sizeX + x
                            guard ctx.reserved.insert(key).inserted else {
                                continue
                            }

                            let g = max(ctx.ground(x, z), VoxelScale.floorY - 5)
                            ctx.fill(x, z, 0, g, palette.under)
                            ctx.vol.set(x, g, z, VoxelColor.jit(color, 0.08, VoxelNoise.hash(x, 5, z, ctx.seed)))
                        }
                    }
                }
            }
        }
    }

    /// The voxel point a path leaves from or arrives at: just past a door's
    /// corridor.
    static func doorEnd(_ entry: MapLayout.Entry, door: Door) -> SIMD2<Int> {
        let t = VoxelScale.tile
        let level = entry.level
        // Level tiles count y up from the south; map rows go down.
        let column = door.tile.x, row = level.height - 1 - door.tile.y
        let cx = (entry.x + column) * t + t / 2, cz = (entry.y + row) * t + t / 2
        let reach = t / 2 + corridorLength
        return switch door.side {
        case .north: SIMD2(cx, cz - reach)
        case .south: SIMD2(cx, cz + reach)
        case .west: SIMD2(cx - reach, cz)
        case .east: SIMD2(cx + reach, cz)
        }
    }

    // MARK: Pieces

    /// Ambient pieces go to the chunks so they keep moving; mechanism pieces
    /// are kept per level (``VoxelMap/levelPieces``).
    // MARK: Climb segments

    /// A 2×2 level, only so a context with no levels has a plan.
    static let placeholder = Level(
        id: "map-placeholder", width: 2, height: 2,
        entrance: Door(tile: Tile(x: 0, y: 0), side: .west), exit: Door(tile: Tile(x: 1, y: 1), side: .east),
        minotaurStart: Tile(x: 1, y: 0),
    )

    /// Mixes the bottom `rows` rows of `ctx` with the top `rows` rows of
    /// `below` (the zone below, built in its own frame): column by column,
    /// a noisy threshold that runs from all-this at the band's top to
    /// all-below at its bottom, so the band's last row meets the segment
    /// below without a seam.
    static func blendBand(into ctx: BuildContext, rows: Int, below: BuildContext) {
        let t = VoxelScale.tile
        let depth = min(rows * t, ctx.sizeZ, below.sizeZ)
        guard depth > 0, ctx.sizeY == below.sizeY else {
            return
        }

        let top = ctx.sizeZ - depth
        let width = min(ctx.sizeX, below.sizeX)
        let seed = ctx.seed &* 31 &+ 17
        for z in 0 ..< depth {
            // 0 at the band's top, 1 at its bottom; the ends are pinned.
            let w = (Double(z) + 0.5) / Double(depth)
            for x in 0 ..< width {
                // Value noise bunches around 0.5: stretch it so the
                // boundary wanders over the whole band, with a little grain.
                let blob = 0.5 + (VoxelNoise.fbm(x, top + z, 26, seed) - 0.5) * 2.8
                let n = min(1, max(0, blob + (VoxelNoise.hash(x, 0, top + z, seed) - 0.5) * 0.12))
                let edge = z < t / 2 ? 1.0 : (z >= depth - t / 2 ? 0.0 : n)
                guard w > edge else {
                    continue
                }

                for y in 0 ..< ctx.sizeY {
                    ctx.vol.cells[ctx.vol.localIndex(x, y, top + z)] = below.vol.cells[below.vol.localIndex(x, y, z)]
                }
            }
        }
    }

    /// Drops ambient pieces (and their effects) whose pivot lies in the
    /// first `dz` voxel rows, and moves the rest up by `dz`.
    static func cropped(pieces: [VoxelPiece], effects: [AmbientEffect], dz: Int) -> ([VoxelPiece], [AmbientEffect]) {
        guard dz > 0 else {
            return (pieces, effects)
        }

        var kept: [VoxelPiece] = []
        var remap: [Int: Int] = [:]
        for (index, piece) in pieces.enumerated() where piece.pivot.z >= Float(dz) {
            remap[index] = kept.count
            kept.append(shifted(piece, dz: dz))
        }
        let keptEffects = effects.compactMap { effect -> AmbientEffect? in
            var effect = effect
            if let piece = effect.piece {
                guard let mapped = remap[piece] else {
                    return nil
                }

                effect.piece = mapped
            } else if effect.position.z < Float(dz) {
                return nil
            }
            effect.position.z -= Float(dz)
            return effect
        }
        return (kept, keptEffects)
    }

    /// The volume without its first `dz` voxel rows.
    static func cropped(_ volume: VoxelVolume, from dz: Int) -> VoxelVolume {
        guard dz > 0 else {
            return volume
        }

        let depth = max(0, volume.sizeZ - dz)
        var out = VoxelVolume(volume.sizeX, volume.sizeY, depth, origin: volume.origin)
        for y in 0 ..< volume.sizeY {
            for z in 0 ..< depth {
                let from = volume.localIndex(0, y, z + dz), to = out.localIndex(0, y, z)
                for x in 0 ..< volume.sizeX {
                    out.cells[to + x] = volume.cells[from + x]
                }
            }
        }
        return out
    }

    static func shifted(_ piece: VoxelPiece, dz: Int) -> VoxelPiece {
        guard dz != 0 else {
            return piece
        }

        let v = piece.volume
        var moved = piece
        moved.volume = VoxelVolume(v.sizeX, v.sizeY, v.sizeZ, origin: v.origin &- SIMD3(0, 0, dz), cells: v.cells)
        moved.volume.paintChannel = v.paintChannel
        moved.pivot.z -= Float(dz)
        return moved
    }

    static func shifted(_ light: VoxelLight, dz: Int) -> VoxelLight {
        var light = light
        light.position.z -= Float(dz)
        return light
    }

    private func settlePieces(_ ctx: BuildContext) -> ([VoxelPiece], [AmbientEffect]) {
        var kept: [VoxelPiece] = []
        var remap: [Int: Int] = [:]
        for (index, piece) in ctx.pieces.enumerated() {
            switch piece.role {
            case .ambient:
                remap[index] = kept.count
                kept.append(piece)

            case .spikes, .plate, .linkedEdge, .entranceGate:
                break
            }
        }
        let effects = ctx.effects.compactMap { effect -> AmbientEffect? in
            var effect = effect
            if let piece = effect.piece {
                guard let mapped = remap[piece] else {
                    return nil
                }

                effect.piece = mapped
            }
            return effect
        }
        // Ambient roles are renumbered per chunk (`chunk`).
        return (kept, effects)
    }

    // MARK: Chunks

    /// Splits a map volume into chunks of ``chunkTiles`` rows, each with the
    /// pieces, effects and nearby lights that belong to it.
    static func chunk(_ volume: VoxelVolume, pieces: [VoxelPiece], effects: [AmbientEffect], lights: [VoxelLight], id: String, width: Int, height: Int, biomeID: String, atmosphere: Atmosphere, seed: Int, fingerprint: UInt64, version: Int) -> [VoxelBoard] {
        let depth = Self.chunkTiles * VoxelScale.tile
        var chunks: [VoxelBoard] = []
        var z0 = 0
        while z0 < volume.sizeZ {
            let z1 = min(volume.sizeZ, z0 + depth)
            var slice = VoxelVolume(volume.sizeX, volume.sizeY, z1 - z0, origin: SIMD3(0, 0, z0))
            for y in 0 ..< volume.sizeY {
                for z in z0 ..< z1 {
                    let from = volume.localIndex(0, y, z), to = slice.localIndex(0, y, z - z0)
                    for x in 0 ..< volume.sizeX {
                        slice.cells[to + x] = volume.cells[from + x]
                    }
                }
            }
            let range = Float(z0) ..< Float(z1)
            var chunkPieces: [VoxelPiece] = []
            var chunkEffects: [AmbientEffect] = []
            for effect in effects {
                if let piece = effect.piece {
                    guard range.contains(pieces[piece].pivot.z) else {
                        continue
                    }

                    var moved = effect
                    moved.piece = chunkPieces.count
                    var copy = pieces[piece]
                    copy.role = .ambient(chunkEffects.count)
                    chunkPieces.append(copy)
                    chunkEffects.append(moved)
                } else if range.contains(effect.position.z) {
                    chunkEffects.append(effect)
                }
            }
            // The ten strongest lights near the chunk shade it.
            let near = lights.filter { $0.position.z > Float(z0 - 96) && $0.position.z < Float(z1 + 96) }
            let chunkLights = near.enumerated().sorted { ($0.element.intensity, -$0.offset) > ($1.element.intensity, -$1.offset) }.prefix(10).map(\.element)

            chunks.append(VoxelBoard(
                levelID: "\(id)#\(chunks.count)",
                levelFingerprint: fingerprint,
                generatorVersion: version,
                biomeID: biomeID,
                seed: seed,
                width: width,
                height: height,
                boardOrigin: .zero,
                atmosphere: atmosphere,
                volume: slice.cropped() ?? slice,
                pieces: chunkPieces,
                lights: chunkLights,
                effects: chunkEffects,
            ))
            z0 = z1
        }
        return chunks
    }

    // MARK: Fingerprint

    /// FNV-1a over everything a map is built from.
    public static func contentHash(_ layout: MapLayout, biome: any Biome) -> UInt64 {
        var text = "\(layout.id)|\(layout.width)x\(layout.height)|\(layout.seed)|\(biome.id)|\(combinedVersion)|crop\(layout.cropTop)"
        if let blend = layout.blend, let below = blend.below.first {
            var frame = below
            frame.blend = nil
            text += "|blend\(blend.rows):\(contentHash(frame, biome: blend.biome))"
        }
        for entry in layout.entries {
            text += "|\(entry.level.id)@\(entry.x),\(entry.y):\(VoxelBoardBuilder.contentHash(entry.level))"
        }
        for link in layout.links {
            text += "|link:\(link.from.level.id)@\(link.from.x),\(link.from.y)>\(link.to.level.id)@\(link.to.x),\(link.to.y)"
        }
        for path in layout.paths {
            text += "|" + path.map { "\($0.x),\($0.y)" }.joined(separator: ";")
        }
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            h ^= UInt64(byte)
            h = h &* 0x100_0000_01B3
        }
        return h
    }
}
