//
//  SunkenTemple.swift
//  Copyright © 2026 Theseus.
//

private let FY = VoxelScale.floorY

/// A flooded sanctuary: green water, mossy columns, reeds and lilies.
/// Blocked tiles are pools (`research/voxel-art/site/p3-biomes.js:248-304`).
public struct SunkenTemple: Biome {
    public let id = "temple"
    public let name = "Sunken Temple"
    public let palette = BiomePalette(wall: 0xC4CBB8, cap: 0xDBE0CF, post: 0xB3BBA6, floorA: 0x7A8F88, floorB: 0x667A74, under: 0x4F5E58, plinth: 0x4C5A52, path: 0x8A9A80)
    public let atmosphere = Atmosphere(
        background: 0x0A1A18, vignette: 0x04100E, vignetteAlpha: 0.9,
        sunColor: 0xF4F6E6, sunIntensity: 1.5, sunDirection: SIMD3(-0.5, 1.4, -0.3),
        skyColor: 0xCFE8E0, groundColor: 0x203A30, hemisphereIntensity: 1.2,
    )

    static let water = [0x2F6E62, 0x3A8072, 0x5AA08C]

    static let pool: BiomeKit.Pit = {
        var pit = BiomeKit.Pit(level: FY - 4)
        pit.rock = 0x4C5A52
        pit.slope = 1.2
        pit.lip = { _, x, z in VoxelColor.jit(VoxelColor.shade(0x7A8F88, 0.8), 0.06, VoxelNoise.hash(x, 1, z)) }
        pit.stepTop = { _, x, y, z in
            VoxelNoise.hash(x, y, z) < 0.5 ? VoxelColor.jit(0x5F8A3E, 0.1, VoxelNoise.hash(x, y, z)) : VoxelColor.jit(0x5A665E, 0.06, VoxelNoise.hash(x, y, z))
        }
        pit.liquid = { ctx, x, z, d in BiomeKit.water(ctx, x, z, distance: d, palette: water) }
        return pit
    }()

    public init() {}

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed
        ctx.forMargin { x, z, _, _ in
            let plat = fbm(x, z, 11, seed) > 0.56
            if plat {
                let top = FY - 3 + (fbm(x, z, 11, seed) > 0.66 ? 1 : 0)
                ctx.fill(x, z, 0, top) { y in
                    guard y == top else {
                        return 0x5A665E
                    }

                    return hash(x, y, z, seed) < 0.3 ? jit(0x5F8A3E, 0.1, hash(x, 1, z)) : jit(0x8A978A, 0.06, hash(x >> 2, 1, z >> 2))
                }
            } else {
                ctx.fill(x, z, 0, FY - 7, 0x3A4A40)
                ctx.vol.set(x, FY - 6, z, BiomeKit.water(ctx, x, z, distance: nil, palette: Self.water).color, channel: .ripple)
            }
        }
    }

    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone _: Bool) {
        Self.pool.column(ctx, x, z, d)
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        for t in tiles {
            for k in 0 ..< 3 {
                let x = t.x + 4 + Int(hash(t.r, k, t.c) * 8), z = t.z + 4 + Int(hash(t.c, k, t.r) * 8)
                if ctx.distAt(x, z) > 5 {
                    // Lilies float, so they swell with the water.
                    ctx.vol.painting(.ripple) { v in
                        Props.lily(&v, x, FY - 3, z, flower: k == 0)
                    }
                }
            }
            if t.alone {
                Props.column(&ctx.vol, t.x + 8, t.z + 8, FY - 4, w: 4, h: 12, broken: true, col: 0xB8C0AA, moss: true, seed: 3)
            } else {
                Props.reeds(&ctx.vol, t.x + (hash(t.r, 1, t.c) > 0.5 ? 4 : 12), t.z + 6, FY - 4, seed: t.r + t.c, n: 7, R: 2)
            }
        }
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 6, 0x5F6E62)
        Props.column(&ctx.vol, cx, cz, FY, w: 4, h: 8, col: 0xA9B39C, moss: true, seed: cx)
        Props.fireBowl(&ctx.vol, cx, cz, FY + 9, w: 6, fire: [0xD8FFF0, 0x5FFFC0, 0x1FB88A], bowl: 0x6A7A6A)
        ctx.addLight(x: Double(cx), y: Double(FY + 13), z: Double(cz), color: 0x5FFFC0, intensity: 20, distance: 70)
    }

    public func decorate(_ ctx: BuildContext) {
        ctx.decorate(step: 26, distance: 13, sides: [.north]) { x, z, _, i, g in
            Props.column(&ctx.vol, x, z, max(g, FY - 6), w: 6, h: 12 + (i % 3) * 4, broken: i % 2 == 0, col: 0xB8C0AA, fluted: true, moss: true, seed: i)
        }
        ctx.decorate(step: 24, distance: 12, sides: [.west, .east]) { x, z, _, i, g in
            if i % 2 != 0 {
                Props.reeds(&ctx.vol, x, z, g, seed: i)
            } else {
                Props.column(&ctx.vol, x, z, max(g, FY - 6), w: 4, h: 6 + i % 4, broken: true, col: 0xB8C0AA, moss: true, seed: i)
            }
        }
        ctx.decorate(step: 16, distance: 8, sides: [.south]) { x, z, _, i, g in
            if g <= FY - 6 {
                ctx.vol.painting(.ripple) { v in
                    Props.lily(&v, x, FY - 6, z, flower: i % 3 == 0)
                }
            } else {
                Props.reeds(&ctx.vol, x, z, g, seed: i, n: 4)
            }
        }
    }

    public func wallTint(_ ctx: BuildContext, x: Int, y: Int, z: Int, top _: Bool, color: Int) -> Int {
        y <= FY + 1 && vnoise(x, z, 3, ctx.seed) > 0.45 ? jit(0x6F8A5A, 0.1, hash(x, y, z)) : color
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = vnoise(x, z, 3, ctx.seed + 4)
        return n > 0.6 + Double(d) * 0.05 ? SpillVoxel(jit(0x5F8A3E, 0.1, hash(x, 2, z))) : nil
    }
}
