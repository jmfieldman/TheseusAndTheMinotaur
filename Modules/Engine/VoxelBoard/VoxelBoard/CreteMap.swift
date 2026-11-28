//
//  CreteMap.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel

/// Where each biome sits on the Crete map (`campaign.json`). Tiles: x east,
/// y south; earlier biomes higher up, as the map scrolls vertically.
public struct CreteLayout: Sendable {
    public struct Site: Sendable {
        /// The biome's id (its folder).
        public var id: String
        /// How its patch of land looks.
        public var biome: any Biome
        /// The center of its podium, tiles.
        public var x: Int
        public var y: Int

        public init(id: String, biome: any Biome, x: Int, y: Int) {
            self.id = id
            self.biome = biome
            self.x = x
            self.y = y
        }
    }

    /// The campaign's id.
    public var id: String
    /// Tiles.
    public var width: Int
    public var height: Int
    public var sites: [Site]
    public var seed: Int

    public init(id: String, width: Int, height: Int, sites: [Site], seed: Int = 0) {
        self.id = id
        self.width = width
        self.height = height
        self.sites = sites
        self.seed = seed
    }

    /// The smallest map holding every site's patch with a little sea around.
    public static func fittedSize(_ sites: [Site]) -> (width: Int, height: Int) {
        let room = CreteMapBuilder.patchRadius + 2
        return ((sites.map(\.x).max() ?? 0) + room, (sites.map(\.y).max() ?? 0) + room)
    }
}

/// Builds the Crete map: an island in the sea running through every biome,
/// a road from one biome to the next, and at each biome a patch of that
/// biome's own ground, lamps and props around a small podium (the marker
/// the player taps). Saved and shown like a biome map (``VoxelMap``), with
/// one ``MapLevel`` per biome: its podium.
public struct CreteMapBuilder: Sendable {
    public static let version = 1
    /// A biome patch's radius, tiles.
    public static let patchRadius = 5
    /// The podium's side, tiles.
    public static let podium = 2

    public init() {}

    public static var combinedVersion: Int {
        VoxelBoard.generatorVersion * 1000 + version
    }

    /// The island's look: the shore's sun and sky.
    static var atmosphere: Atmosphere {
        ShipwreckShore().atmosphere
    }

    public func build(_ layout: CreteLayout) -> VoxelMap {
        let t = VoxelScale.tile
        let seed = VoxelBoardBuilder.seed(for: "crete:\(layout.id)") &+ layout.seed
        var volume = VoxelVolume(layout.width * t, VoxelScale.volumeHeight, layout.height * t)
        let centers = layout.sites.map { SIMD2(Double($0.x * t), Double($0.y * t)) }
        island(&volume, centers: centers, seed: seed)
        road(&volume, centers: centers, seed: seed)

        var pieces: [VoxelPiece] = []
        var effects: [AmbientEffect] = []
        var lights: [VoxelLight] = []
        for (index, site) in layout.sites.enumerated() {
            patch(site, index: index, into: &volume, pieces: &pieces, effects: &effects, lights: &lights, seed: seed)
        }
        olives(&volume, centers: centers, seed: seed)

        let levels = layout.sites.map { MapLevel(id: $0.id, x: $0.x - Self.podium / 2, y: $0.y - Self.podium / 2, width: Self.podium, height: Self.podium) }
        let hash = Self.contentHash(layout)
        let chunks = MapBoardBuilder.chunk(
            volume, pieces: pieces, effects: effects, lights: lights, id: "crete:\(layout.id)",
            width: layout.width, height: layout.height, biomeID: "crete", atmosphere: Self.atmosphere,
            seed: seed, fingerprint: hash, version: Self.combinedVersion,
        )
        return VoxelMap(id: "crete:\(layout.id)", fingerprint: hash, generatorVersion: Self.combinedVersion, biomeID: "crete", width: layout.width, height: layout.height, atmosphere: Self.atmosphere, levels: levels, chunks: chunks)
    }

    // MARK: Island

    /// Voxels from (x, z) to the chain of biome centers.
    private static func distanceToChain(_ x: Double, _ z: Double, _ centers: [SIMD2<Double>]) -> Double {
        guard let first = centers.first else {
            return .infinity
        }

        var best = hypot(x - first.x, z - first.y)
        for (a, b) in zip(centers, centers.dropFirst()) {
            let ab = b - a, ap = SIMD2(x, z) - a
            let t = max(0, min(1, (ap.x * ab.x + ap.y * ab.y) / max(1, ab.x * ab.x + ab.y * ab.y)))
            let q = a + ab * t
            best = min(best, hypot(x - q.x, z - q.y))
        }
        return best
    }

    /// Land along the chain of biomes with a ragged coast; sea elsewhere.
    private func island(_ volume: inout VoxelVolume, centers: [SIMD2<Double>], seed: Int) {
        let FY = VoxelScale.floorY
        let t = Double(VoxelScale.tile)
        for z in 0 ..< volume.sizeZ {
            for x in 0 ..< volume.sizeX {
                let d = Self.distanceToChain(Double(x), Double(z), centers)
                let reach = (Double(Self.patchRadius) + 2.2) * t + (VoxelNoise.fbm(x, z, 36, seed) - 0.5) * 3.2 * t
                let coast = reach - d
                if coast > 0 {
                    let rise = coast > t * 1.2 ? 1 + Int(VoxelNoise.vnoise(x, z, 22, seed + 3) * 2.4) : 0
                    let top = FY - 5 + rise
                    let h = VoxelNoise.hash(x, 1, z, seed)
                    let color: Int =
                        if coast < t * 0.7 {
                            VoxelColor.jit(0xE2CC94, 0.05, h)
                        } else if VoxelNoise.vnoise(x, z, 14, seed + 9) > 0.62 {
                            VoxelColor.jit(0x9A9284, 0.08, h)
                        } else {
                            VoxelColor.jit(VoxelColor.mix(0x8E9C58, 0xB9A56C, VoxelNoise.vnoise(x, z, 30, seed + 5)), 0.06, h)
                        }
                    for y in 0 ..< top {
                        volume.set(x, y, z, 0x7A6A55)
                    }
                    volume.set(x, top, z, color)
                } else {
                    for y in 0 ..< FY - 9 {
                        volume.set(x, y, z, 0x24414E)
                    }
                    let shallow = -coast < t * 1.2
                    let foam = -coast < 3 && VoxelNoise.hash(x, 4, z, seed) < 0.55
                    let water = foam ? 0xEAF6F8 : VoxelColor.jit(shallow ? 0x4AA3BE : 0x2B78A2, 0.05, VoxelNoise.hash(x, 2, z, seed))
                    volume.set(x, FY - 9, z, 0x24414E)
                    volume.set(x, FY - 8, z, water, channel: .ripple)
                }
            }
        }
    }

    /// A sandy road from each biome to the next.
    private func road(_ volume: inout VoxelVolume, centers: [SIMD2<Double>], seed: Int) {
        for (a, b) in zip(centers, centers.dropFirst()) {
            let steps = Int(max(abs(b.x - a.x), abs(b.y - a.y)))
            guard steps > 0 else {
                continue
            }

            for i in 0 ... steps {
                let f = Double(i) / Double(steps)
                // A gentle wiggle so roads don't run ruler-straight.
                let wiggle = (VoxelNoise.vnoise(Double(i), 0, 40, seed + 11) - 0.5) * 18
                let cx = Int(a.x + (b.x - a.x) * f + wiggle), cz = Int(a.y + (b.y - a.y) * f)
                for dz in -2 ... 2 {
                    for dx in -2 ... 2 where dx * dx + dz * dz <= 5 {
                        let x = cx + dx, z = cz + dz
                        let top = volume.top(x, z)
                        guard top >= VoxelScale.floorY - 5 else {
                            continue
                        }

                        volume.set(x, top, z, VoxelColor.jit(0xCDB88C, 0.06, VoxelNoise.hash(x, 7, z, seed)))
                    }
                }
            }
        }
    }

    /// Olive trees dotted over the open land.
    private func olives(_ volume: inout VoxelVolume, centers: [SIMD2<Double>], seed: Int) {
        let reach = Double(Self.patchRadius * VoxelScale.tile) + 10
        for z in stride(from: 6, to: volume.sizeZ - 6, by: 9) {
            for x in stride(from: 6, to: volume.sizeX - 6, by: 9) {
                let h = VoxelNoise.hash(x, 13, z, seed)
                guard h < 0.16, centers.allSatisfy({ hypot(Double(x) - $0.x, Double(z) - $0.y) > reach }) else {
                    continue
                }

                let jx = x + Int(VoxelNoise.hash(x, 14, z, seed) * 6), jz = z + Int(VoxelNoise.hash(x, 15, z, seed) * 6)
                let ground = volume.top(jx, jz)
                let color = VoxelVolume.color(of: volume.cell(jx, ground, jz))
                // Only on grass (not sand, road, rock or sea).
                guard ground >= VoxelScale.floorY - 4, (color >> 8) & 0xFF > (color >> 16) & 0xFF else {
                    continue
                }

                for y in 1 ... 3 {
                    volume.set(jx, ground + y, jz, 0x5E4630)
                }
                let crown = 0x6E8540
                for dy in 3 ... 5 {
                    let r = dy == 4 ? 2 : 1
                    for dz in -r ... r {
                        for dx in -r ... r where dx * dx + dz * dz <= r * r + 1 {
                            volume.set(jx + dx, ground + dy, jz + dz, VoxelColor.jit(crown, 0.1, VoxelNoise.hash(jx + dx, dy, jz + dz, seed)))
                        }
                    }
                }
            }
        }
    }

    // MARK: Biome patches

    /// A disc of the biome's own ground, lamps and props around its podium,
    /// built in a scratch context and copied in.
    private func patch(_ site: CreteLayout.Site, index: Int, into volume: inout VoxelVolume, pieces: inout [VoxelPiece], effects: inout [AmbientEffect], lights: inout [VoxelLight], seed: Int) {
        let t = VoxelScale.tile, FY = VoxelScale.floorY
        let radius = Self.patchRadius * t
        let size = 2 * radius + 2 * t
        let half = size / 2
        let podiumTile = half / t - Self.podium / 2
        let ctx = BuildContext(
            map: size, size, plinths: [(podiumTile, podiumTile, Self.podium, Self.podium)],
            firstPlan: BoardPlan(level: Self.placeholder), biome: site.biome, seed: seed &+ index &* 977,
        )
        site.biome.terrain(ctx)

        // The podium: the biome's plinth stone, a checkered top at floor
        // height, a capped rim.
        let p0 = podiumTile * t, p1 = (podiumTile + Self.podium) * t
        ctx.focus(x0: p0 - 4, z0: p0 - 4, x1: p1 + 4, z1: p1 + 4)
        let palette = site.biome.palette
        for z in p0 - 4 ..< p1 + 4 {
            for x in p0 - 4 ..< p1 + 4 {
                let h = VoxelNoise.hash(x, 6, z, seed)
                for y in 0 ..< FY - 1 {
                    ctx.vol.set(x, y, z, VoxelColor.jit(palette.plinth, 0.05, h))
                }
                let rim = x < p0 || x >= p1 || z < p0 || z >= p1
                let checker = ((x - p0) / 8 + (z - p0) / 8) % 2 == 0
                ctx.vol.set(x, FY - 1, z, rim ? VoxelColor.jit(palette.cap, 0.04, h) : VoxelColor.jit(checker ? palette.floorA : palette.floorB, 0.04, h))
            }
        }
        for spot in ctx.lampSpots {
            site.biome.lamp(ctx, x: spot.x, z: spot.z)
        }
        site.biome.decorate(ctx)

        // Copy the disc (with a ragged edge) centered on the site.
        let ox = site.x * t - half, oz = site.y * t - half
        for z in 0 ..< size {
            for x in 0 ..< size {
                let edge = Double(radius) + (VoxelNoise.fbm(x + ox, z + oz, 18, seed + 21) - 0.5) * 20
                guard hypot(Double(x - half), Double(z - half)) < edge else {
                    continue
                }

                let wx = x + ox, wz = z + oz
                guard wx >= 0, wz >= 0, wx < volume.sizeX, wz < volume.sizeZ else {
                    continue
                }

                for y in 0 ..< volume.sizeY {
                    let cell = ctx.vol.cells[ctx.vol.localIndex(x, y, z)]
                    volume.cells[volume.index(wx, y, wz)] = cell
                }
            }
        }

        // Moving props, effects and lights come along, shifted.
        let shift = SIMD3<Float>(Float(ox), 0, Float(oz))
        var remap: [Int: Int] = [:]
        for (i, piece) in ctx.pieces.enumerated() {
            guard case .ambient = piece.role else {
                continue
            }

            let v = piece.volume
            let moved = VoxelVolume(v.sizeX, v.sizeY, v.sizeZ, origin: v.origin &+ SIMD3(ox, 0, oz), cells: v.cells)
            remap[i] = pieces.count
            pieces.append(VoxelPiece(role: piece.role, volume: moved, pivot: piece.pivot + shift))
        }
        for effect in ctx.effects {
            var moved = effect
            moved.position += shift
            if let piece = effect.piece {
                guard let mapped = remap[piece] else {
                    continue
                }

                moved.piece = mapped
            }
            effects.append(moved)
        }
        for light in ctx.lights {
            var moved = light
            moved.position += shift
            lights.append(moved)
        }
    }

    /// A 2×2 level, only so a scratch context has a plan.
    private static let placeholder = Level(
        id: "crete-placeholder", width: 2, height: 2,
        entrance: Door(tile: Tile(x: 0, y: 0), side: .west), exit: Door(tile: Tile(x: 1, y: 1), side: .east),
        minotaurStart: Tile(x: 1, y: 0),
    )

    // MARK: Fingerprint

    public static func contentHash(_ layout: CreteLayout) -> UInt64 {
        var text = "crete|\(layout.id)|\(layout.width)x\(layout.height)|\(layout.seed)|\(combinedVersion)"
        for site in layout.sites {
            text += "|\(site.id):\(site.biome.id)@\(site.x),\(site.y)"
        }
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            h ^= UInt64(byte)
            h = h &* 0x100_0000_01B3
        }
        return h
    }
}

public extension VoxelMapHeader {
    /// Whether this Crete map was built from `layout` by this generator.
    func isCurrent(for layout: CreteLayout) -> Bool {
        generatorVersion == CreteMapBuilder.combinedVersion && fingerprint == String(CreteMapBuilder.contentHash(layout), radix: 16)
    }
}
