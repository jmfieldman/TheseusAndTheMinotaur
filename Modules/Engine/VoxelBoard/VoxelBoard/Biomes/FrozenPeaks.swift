//
//  FrozenPeaks.swift
//  Copyright © 2026 Theseus.
//

private let FY = VoxelScale.floorY

/// Snowfields and frozen pools. Blocked tiles crack open onto black water;
/// a lone one holds ice crystals (`research/voxel-art/site/p3-biomes.js:357-408`).
public struct FrozenPeaks: Biome {
    public let id = "frozen"
    public let name = "Frozen Peaks"
    public let palette = BiomePalette(wall: 0xD6CBAD, cap: 0xEBE3CB, post: 0xC4B99B, floorA: 0x9EACBC, floorB: 0x8796AA, under: 0x5D6A80, plinth: 0x56627A, path: 0x9AA8B8)
    public let atmosphere = Atmosphere(
        background: 0x0B1220, vignette: 0x060A16, vignetteAlpha: 0.9,
        sunColor: 0xF3F7FF, sunIntensity: 1.55, sunDirection: SIMD3(-0.5, 1.3, -0.3),
        skyColor: 0xDAE8FF, groundColor: 0x5D6B86, hemisphereIntensity: 1.2,
    )

    static let iceHole: BiomeKit.Pit = {
        var pit = BiomeKit.Pit(level: FY - 5)
        pit.rock = 0x6A778C
        pit.slope = 1.2
        pit.lip = { _, x, z in VoxelColor.jit(0xEEF4FB, 0.03, VoxelNoise.hash(x, 1, z)) }
        pit.stepTop = { _, x, y, z in VoxelColor.jit(0xDFE8F4, 0.04, VoxelNoise.hash(x, y, z)) }
        pit.island = { ctx, x, z, _ in VoxelNoise.fbm(x, z, 4, ctx.seed + 3) > 0.64 ? FY - 4 : nil }
        pit.islandTop = { _, x, y, z in VoxelColor.jit(VoxelNoise.hash(x >> 1, 1, z >> 1) > 0.5 ? 0xEAF4FC : 0xCDE6F4, 0.03, VoxelNoise.hash(x, y, z)) }
        pit.liquid = { ctx, x, z, _ in
            SpillVoxel(VoxelColor.jit(VoxelNoise.fbm(x, z, 6, ctx.seed) > 0.55 ? 0x1F4A6B : 0x16364F, 0.05, VoxelNoise.hash(x, 1, z)))
        }
        return pit
    }()

    public init() {}

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed
        ctx.forMargin { x, z, _, _ in
            let pool = fbm(x, z, 13, seed + 9) < 0.33
            let g = pool ? FY - 5 : FY - 3 + jsRound(fbm(x, z, 10, seed) * 3)
            ctx.fill(x, z, 0, g - 1, 0x8A98AE)
            let sn = vnoise(x, z, 5, seed + 1)
            let top =
                if pool {
                    (x * 2 + z) % 11 == 0 ? 0xD8F1FB : jit(0x8FC6E0, 0.04, hash(x, 1, z))
                } else {
                    jit(sn > 0.6 ? 0xF2F6FC : sn > 0.35 ? 0xE2EAF5 : 0xCFDBEA, 0.03, hash(x, 2, z))
                }
            ctx.vol.set(x, g, z, top)
        }
    }

    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone _: Bool) {
        Self.iceHole.column(ctx, x, z, d)
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        for t in tiles where t.alone {
            Props.shard(&ctx.vol, t.x + 8, t.z + 8, FY - 6, h: 15, w: 4, tilt: [0.05, -0.05], col: 0x6FC0EA, edge: 0xBFEAFF, em: .soft, emEdgeOnly: true)
            Props.shard(&ctx.vol, t.x + 5, t.z + 10, FY - 6, h: 9, w: 3, tilt: [-0.2, 0.1], col: 0x6FC0EA, edge: 0xBFEAFF)
            Props.shard(&ctx.vol, t.x + 11, t.z + 6, FY - 6, h: 8, w: 2, tilt: [0.2, -0.1], col: 0x6FC0EA, edge: 0xBFEAFF)
        }
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 6, 0x6A778C)
        Props.shard(&ctx.vol, cx, cz, FY, h: 12, w: 3, col: 0x6FE3EF, edge: 0xC8FBFF, em: .bright)
        Props.shard(&ctx.vol, cx - 2, cz + 1, FY, h: 7, w: 2, tilt: [-0.2, 0.1], col: 0x6FE3EF, edge: 0xC8FBFF, em: .bright)
        Props.shard(&ctx.vol, cx + 2, cz - 1, FY, h: 6, w: 2, tilt: [0.2, -0.1], col: 0x6FE3EF, edge: 0xC8FBFF, em: .bright)
        ctx.addLight(x: Double(cx), y: Double(FY + 8), z: Double(cz), color: 0x6FE3EF, intensity: 22, distance: 75)
    }

    public func decorate(_ ctx: BuildContext) {
        ctx.decorate(step: 22, distance: 13, sides: [.north]) { x, z, _, i, g in
            Props.pine(&ctx.vol, x, z, g, tiers: 4 + i % 2, R: Double(5 + i % 2), seed: i, snow: true)
        }
        ctx.decorate(step: 26, distance: 13, sides: [.west, .east]) { x, z, _, i, g in
            if i % 2 != 0 {
                Props.shard(&ctx.vol, x, z, g, h: 10 + (i % 4) * 2, w: 4, tilt: [0.1 * Double(i % 3 - 1), 0], col: 0x6FC0EA, edge: 0xBFEAFF)
            } else {
                Props.pine(&ctx.vol, x, z, g, tiers: 3, R: 4, seed: i, snow: true)
            }
        }
        ctx.decorate(step: 22, distance: 8, sides: [.south]) { x, z, _, i, _ in
            Props.rubble(&ctx.vol, x, z, n: 3, R: 3, palette: [0xF2F6FC, 0x8A98AE], max: 3, seed: i)
        }
    }

    public func wallTint(_: BuildContext, x: Int, y: Int, z: Int, top: Bool, color: Int) -> Int {
        if top {
            return jit(0xF4F8FE, 0.03, hash(x, y, z))
        }
        if y == FY + 4, hash(x, y, z, 4) < 0.3 {
            return 0xE9F1FB
        }
        return color
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = vnoise(x, z, 4, ctx.seed + 4)
        return n > 0.5 + Double(d) * 0.04 ? SpillVoxel(jit(0xEEF4FB, 0.03, hash(x, 2, z))) : nil
    }
}
