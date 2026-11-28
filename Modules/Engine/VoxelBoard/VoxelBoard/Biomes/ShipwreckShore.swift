//
//  ShipwreckShore.swift
//  Copyright © 2026 Theseus.
//

private let FY = VoxelScale.floorY

/// The tutorial: a wrecked deck on a beach, with sand, surf and driftwood.
/// Groups of blocked tiles flood into tide pools; a lone one holds cargo
/// (`research/voxel-art/site/p3-biomes.js:49-116`).
public struct ShipwreckShore: Biome {
    public let id = "shore"
    public let name = "Shipwreck Shore"
    public let palette = BiomePalette(wall: 0xD9CCB0, cap: 0xECE3CD, post: 0xC9BB9C, floorA: 0x9A9282, floorB: 0x857E70, under: 0x6A6356, plinth: 0x6E5A44, path: 0xC9AD7A)
    public let atmosphere = Atmosphere(
        background: 0x123446, vignette: 0x081A26, vignetteAlpha: 0.85,
        sunColor: 0xFFF4DC, sunIntensity: 1.8, sunDirection: SIMD3(-0.5, 1.4, -0.3),
        skyColor: 0xD8ECF5, groundColor: 0x6A5A40, hemisphereIntensity: 1.3,
    )

    static let sea = [0x2B7EA6, 0x3B95BB, 0x66BCD6]

    static let pool: BiomeKit.Pit = {
        var pit = BiomeKit.Pit(level: FY - 6)
        pit.rock = 0x7A6A52
        pit.slope = 1.4
        pit.lip = { _, x, z in VoxelColor.jit(0xD9C28C, 0.05, VoxelNoise.hash(x, 1, z)) }
        pit.stepTop = { _, x, y, z in VoxelColor.jit(0xB89C6A, 0.05, VoxelNoise.hash(x, y, z)) }
        pit.island = { ctx, x, z, _ in VoxelNoise.fbm(x, z, 5, ctx.seed + 3) > 0.7 ? FY - 5 : nil }
        pit.islandTop = { _, x, y, z in VoxelNoise.hash(x, y, z) < 0.2 ? 0xE8E0D0 : VoxelColor.jit(0x5A5650, 0.1, VoxelNoise.hash(x, y, z)) }
        pit.liquid = { ctx, x, z, d in BiomeKit.water(ctx, x, z, distance: d, palette: sea, foamAt: 6.5) }
        return pit
    }()

    public init() {}

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed
        ctx.forMargin { x, z, d, _ in
            let w = fbm(x, z, 14, seed) + Double(x) / Double(ctx.sizeX) * 0.3 + Double(z) / Double(ctx.sizeZ) * 0.2
            if w > 0.9, d > 3 {
                ctx.fill(x, z, 0, FY - 8, 0xB89C6A)
                let c = BiomeKit.water(ctx, x, z, distance: nil, palette: Self.sea).color
                ctx.vol.set(x, FY - 7, z, w < 0.93 && hash(x, 3, z) < 0.6 ? 0xEAF6F8 : c, channel: .ripple)
            } else {
                let top = FY - 4 + jsRound(fbm(x, z, 9, seed + 1) * 3 * min(1, max(0, 0.9 - w) * 6))
                let wet = w > 0.83
                ctx.fill(x, z, 0, top - 1, 0xC8AE78)
                var c = wet ? jit(0xB89C6A, 0.04, hash(x, 1, z)) : jit(pick([0xE2CC98, 0xD9C28C, 0xE8D4A4], hash(x, 2, z, seed)), 0.03, hash(x, 4, z))
                if hash(x, 5, z, seed) > 0.993 {
                    c = pick([0xF4E9E0, 0xE8A6A0, 0xF0C98A], hash(x, 6, z))
                }
                if wet, hash(x, 7, z, seed) > 0.95 {
                    c = 0x3A5A2A
                }
                ctx.vol.set(x, top, z, c)
            }
        }
    }

    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone: Bool) {
        if alone {
            ctx.fill(x, z, 0, FY - 2, 0xC8AE78)
            ctx.vol.set(x, FY - 1, z, jit(0xE2CC98, 0.04, hash(x, 1, z)))
            return
        }
        Self.pool.column(ctx, x, z, d)
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        for t in tiles where t.alone {
            Props.crate(&ctx.vol, t.x + 2, t.z + 3, FY - 1, s: 7)
            Props.crate(&ctx.vol, t.x + 3, t.z + 4, FY + 6, s: 5, col: 0xB07A3A)
            Props.barrel(&ctx.vol, t.x + 12, t.z + 5, FY - 1)
            Props.barrel(&ctx.vol, t.x + 11, t.z + 12, FY - 1, h: 6)
        }
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 4, 0x8A7458)
        ctx.vol.fitBox(cx - 1, FY + 1, cz - 1, 2, 12, 2) { x, y, z in jit(0x7A5C3C, 0.1, hash(x, y, z)) }
        ctx.vol.fitBox(cx - 1, FY + 12, cz - 1, 5, 1, 2, 0x6A4C30)
        ctx.vol.set(cx + 2, FY + 11, cz, 0x3A3A3A)
        Props.lanternHead(&ctx.vol, cx + 1, FY + 6, cz - 2, 4, frame: 0x2E2A26, glow: 0xFFB347)
        ctx.addLight(x: Double(cx + 3), y: Double(FY + 8), z: Double(cz), color: 0xFFB347, intensity: 20, distance: 70)
    }

    public func decorate(_ ctx: BuildContext) {
        func dry(_ x: Int, _ z: Int) -> Bool {
            ctx.ground(x, z) >= FY - 5
        }
        ctx.decorate(step: 28, distance: 13, sides: [.north, .west]) { x, z, _, i, g in
            if dry(x, z) {
                Props.palm(&ctx.vol, x, z, g, h: 12 + (i % 3) * 2, seed: i, lean: [i % 2 != 0 ? 1 : -1, -0.6])
            }
        }
        ctx.decorate(step: 44, distance: 14, sides: [.east]) { x, z, _, i, g in
            if dry(x, z) {
                Props.hullRibs(&ctx.vol, x, z - 6, g - 1, seed: i)
            }
        }
        ctx.decorate(step: 22, distance: 8, sides: [.south]) { x, z, _, i, g in
            guard dry(x, z) else {
                return
            }

            if i % 2 != 0 {
                Props.barrel(&ctx.vol, x, z, g, h: 5)
            } else {
                Props.rubble(&ctx.vol, x, z, n: 4, R: 3, palette: [0x6A665E, 0x8A8478], seed: i)
            }
        }
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = vnoise(x, z, 4, ctx.seed + 4)
        return n > 0.55 + Double(d) * 0.04 ? SpillVoxel(jit(0xE2CC98, 0.04, hash(x, 2, z))) : nil
    }
}
