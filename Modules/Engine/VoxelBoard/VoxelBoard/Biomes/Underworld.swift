//
//  Underworld.swift
//  Copyright © 2026 Theseus.
//

private let FY = VoxelScale.floorY

/// Black rock, teal fire and the river Styx glowing in the cracks. Blocked
/// tiles open onto the river (`research/voxel-art/site/p3-biomes.js:519-558`).
public struct Underworld: Biome {
    public let id = "underworld"
    public let name = "Underworld"
    public let palette = BiomePalette(wall: 0xB3AEA4, cap: 0xC9C4B8, post: 0xA39E94, floorA: 0x4A4C53, floorB: 0x3C3E44, under: 0x2A2B30, plinth: 0x1F1E22, path: 0x3A5A58)
    public let atmosphere = Atmosphere(
        background: 0x05090A, vignette: 0x020607, vignetteAlpha: 0.92,
        sunColor: 0xC8DCFF, sunIntensity: 1.1, sunDirection: SIMD3(-0.5, 1.4, -0.3),
        skyColor: 0x8FB8C0, groundColor: 0x0A1414, hemisphereIntensity: 1.0,
    )

    static let styx: BiomeKit.Pit = {
        var pit = BiomeKit.Pit(level: FY - 7)
        pit.rock = 0x1A191D
        pit.slope = 1.6
        pit.lip = { _, x, z in VoxelColor.jit(0x3C3E44, 0.06, VoxelNoise.hash(x, 1, z)) }
        pit.liquid = { ctx, x, z, _ in
            let f = VoxelNoise.fbm(Double(x) * 1.3, Double(z), 6, ctx.seed + 3)
            if f > 0.74, VoxelNoise.hash(x, 2, z) < 0.4 {
                return SpillVoxel(0x4FF0D8, .bright)
            }
            return SpillVoxel(VoxelColor.jit(f > 0.5 ? 0x0F5E58 : 0x0A3E3C, 0.05, VoxelNoise.hash(x, 1, z)), .soft)
        }
        return pit
    }()

    public init() {}

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed
        ctx.forMargin { x, z, _, _ in
            let f = fbm(x, z, 12, seed), river = abs(f - 0.5) < 0.035
            if river {
                ctx.fill(x, z, 0, FY - 8, 0x101012)
                let hot = hash(x, 1, z) < 0.04
                ctx.vol.set(x, FY - 7, z, hot ? 0x4FF0D8 : jit(0x0F5E58, 0.08, hash(x, 2, z)), hot ? .bright : .soft, channel: .ripple)
                return
            }
            let top = FY - 4 + jsRound(vnoise(x, z, 6, seed + 1) * 2)
            ctx.fill(x, z, 0, top) { y in jit(y == top ? 0x26252A : 0x1A191D, 0.12, hash(x >> 1, y, z >> 1, seed)) }
        }
    }

    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone _: Bool) {
        Self.styx.column(ctx, x, z, d)
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        for t in tiles {
            ctx.addLight(x: Double(t.x + 8), y: Double(FY - 3), z: Double(t.z + 8), color: 0x2FE0C8, intensity: 10, distance: 40)
        }
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 6, 0x26252A)
        ctx.vol.fitBox(cx - 1, FY + 1, cz - 1, 2, 5, 2, 0x1A191D)
        Props.fireBowl(&ctx.vol, cx, cz, FY + 6, w: 8, fire: [0xD8FFF8, 0x4FF0D8, 0x0F9A8A], bowl: 0x2E3036)
        ctx.addLight(x: Double(cx), y: Double(FY + 11), z: Double(cz), color: 0x4FF0D8, intensity: 26, distance: 80)
    }

    public func decorate(_ ctx: BuildContext) {
        ctx.decorate(step: 20, distance: 13, sides: [.north]) { x, z, _, i, g in
            if i % 2 != 0 {
                Props.stalagmite(&ctx.vol, x, z, g, h: 12 + (i % 3) * 4, r: 3)
            } else {
                Props.shard(&ctx.vol, x, z, g, h: 11, w: 3, tilt: [0.15, 0], col: 0x101014, edge: 0x2FE0C8, em: .bright, emEdgeOnly: true)
            }
        }
        ctx.decorate(step: 24, distance: 12, sides: [.west, .east]) { x, z, _, i, g in
            if i % 2 != 0 {
                Props.stalagmite(&ctx.vol, x, z, g, h: 7 + (i % 3) * 2)
            } else {
                Props.shard(&ctx.vol, x, z, g, h: 8, w: 3, tilt: [-0.15, 0.1], col: 0x101014, edge: 0x2FE0C8, em: .bright, emEdgeOnly: true)
            }
        }
        ctx.decorate(step: 22, distance: 8, sides: [.south]) { x, z, _, _, g in
            Props.stalagmite(&ctx.vol, x, z, g, h: 4, r: 2)
        }
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = vnoise(x, z, 3, ctx.seed + 4)
        return n > 0.62 + Double(d) * 0.05 ? SpillVoxel(jit(0x1A191D, 0.12, hash(x, 4, z))) : nil
    }
}
