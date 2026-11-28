//
//  Volcano.swift
//  Copyright © 2026 Theseus.
//

private let FY = VoxelScale.floorY

/// A forge on a lava sea. Blocked tiles break away into lava pits
/// (`research/voxel-art/site/p3-biomes.js:306-355`).
public struct Volcano: Biome {
    public let id = "volcano"
    public let name = "Volcano"
    public let palette = BiomePalette(wall: 0xD6CBAD, cap: 0xEBE3CB, post: 0xC4B99B, floorA: 0x6E5545, floorB: 0x574236, under: 0x3A2B24, plinth: 0x2C2523, path: 0x6A5040)
    public let atmosphere = Atmosphere(
        background: 0x140805, vignette: 0x100502, vignetteAlpha: 0.88,
        sunColor: 0xFFE2C4, sunIntensity: 1.45, sunDirection: SIMD3(-0.45, 1.3, -0.35),
        skyColor: 0xF2D6C4, groundColor: 0x3A1A10, hemisphereIntensity: 1.1,
    )

    static let lavaPit: BiomeKit.Pit = {
        var pit = BiomeKit.Pit(level: FY - 8)
        pit.rock = 0x3B3331
        pit.island = { ctx, x, z, _ in
            VoxelNoise.fbm(x, z, 7, ctx.seed + 1) > 0.68 ? FY - 7 + jsRound(VoxelNoise.hash(x >> 2, 1, z >> 2, ctx.seed) * 2) : nil
        }
        pit.islandTop = { _, x, y, z in VoxelNoise.hash(x, y, z, 11) < 0.05 ? 0xFF7A2A : VoxelColor.jit(0x3B3331, 0.15, VoxelNoise.hash(x, y, z)) }
        pit.liquid = { ctx, x, z, _ in BiomeKit.lava(x, z, seed: ctx.seed) }
        pit.liquidChannel = .churn
        return pit
    }()

    public init() {}

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed, lavaY = FY - 8
        ctx.forMargin { x, z, d, south in
            ctx.vol.set(x, lavaY - 1, z, 0x5A1A08)
            let lava = BiomeKit.lava(x, z, seed: seed)
            ctx.vol.set(x, lavaY, z, lava.color, lava.glow, channel: .churn)
            let n = fbm(x, z, 9, seed) + Double(max(0, 6 - d)) * 0.06
            guard n > 0.56 else {
                return
            }

            let h = min(jsRound((n - 0.56) * 30), south ? 5 : 12)
            guard h >= 0 else {
                return
            }

            for y in lavaY ... lavaY + h {
                let top = y == lavaY + h
                var col = jit(jit(0x3B3331, 0.18, hash(x >> 2, y >> 2, z >> 2, seed)), 0.05, hash(x, y, z)), em = VoxelGlow.off
                if top, hash(x, y, z, 5) < 0.03 {
                    col = 0xFF7A2A
                    em = .bright
                } else if !top, y == lavaY + 1, hash(x, y, z, 6) < 0.25 {
                    col = 0xB8380E
                    em = .soft
                }
                ctx.vol.set(x, y, z, col, em)
            }
        }
    }

    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone _: Bool) {
        Self.lavaPit.column(ctx, x, z, d)
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        for t in tiles {
            ctx.addLight(x: Double(t.x + 8), y: Double(FY - 2), z: Double(t.z + 8), color: 0xFF7A2A, intensity: 14, distance: 45)
        }
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 8, 0x3D3533)
        Props.fireBowl(&ctx.vol, cx, cz, FY + 1, w: 8)
        ctx.addLight(x: Double(cx), y: Double(FY + 7), z: Double(cz), color: 0xFF8A2A, intensity: 26, distance: 80)
    }

    public func decorate(_ ctx: BuildContext) {
        ctx.decorate(step: 28, distance: 13, sides: [.north]) { x, z, _, i, g in
            if i % 2 != 0 {
                Props.basaltCols(&ctx.vol, x, z, g, seed: i, h: 12)
            } else {
                Props.shard(&ctx.vol, x, z, g, h: 12, w: 3, tilt: [0.15, -0.1], col: 0x16131A, edge: 0x3A2A44)
            }
        }
        ctx.decorate(step: 30, distance: 13, sides: [.west, .east]) { x, z, _, i, g in
            if i % 2 != 0 {
                Props.vent(&ctx.vol, x, z, g)
            } else {
                Props.basaltCols(&ctx.vol, x, z, g, seed: i, n: 4, h: 6)
            }
        }
    }

    public func plinthTint(_: BuildContext, x: Int, y: Int, z: Int, color: Int) -> Int {
        y % 3 == 0 && hash(x, y, z) < 0.12 ? 0x8A2A0C : color
    }

    public func wallTint(_: BuildContext, x: Int, y: Int, z: Int, top _: Bool, color: Int) -> Int {
        y == FY && hash(x, y, z, 3) < 0.25 ? shade(color, 0.72) : color
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = vnoise(x, z, 3, ctx.seed + 4)
        guard n > 0.6 + Double(d) * 0.05 else {
            return nil
        }

        return hash(x, 6, z) < 0.12 ? SpillVoxel(0xFF7A2A, .bright) : SpillVoxel(jit(0x3B3331, 0.15, hash(x, 4, z)))
    }
}
