//
//  DarkForest.swift
//  Copyright © 2026 Theseus.
//

private let FY = VoxelScale.floorY

/// Mossy flagstones under a canopy, lit by glowing mushrooms. Blocked tiles
/// sink into a grove with one tree per tile
/// (`research/voxel-art/site/p3-biomes.js:180-246`).
public struct DarkForest: Biome {
    public let id = "forest"
    public let name = "Dark Forest"
    public let palette = BiomePalette(wall: 0xCFC6AD, cap: 0xE2DAC4, post: 0xBCB399, floorA: 0x76855B, floorB: 0x5F6D49, under: 0x4A4A3A, plinth: 0x47473A, path: 0x8A7A55)
    public let atmosphere = Atmosphere(
        background: 0x0B140D, vignette: 0x050C06, vignetteAlpha: 0.92,
        sunColor: 0xFFF3D2, sunIntensity: 1.45, sunDirection: SIMD3(-0.5, 1.4, -0.3),
        skyColor: 0xD2ECC8, groundColor: 0x1F2C18, hemisphereIntensity: 1.15,
    )

    public init() {}

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed, greens = [0x3E6A2C, 0x4D7C33, 0x2F5624, 0x5A8A3A]
        ctx.forMargin { x, z, d, south in
            let g = FY - 3 + jsRound(vnoise(x, z, 9, seed) * 2)
            ctx.fill(x, z, 0, g - 1) { y in jit(0x4B3826, 0.1, hash(x, y, z)) }
            ctx.vol.set(x, g, z, jit(pick(greens, hash(x, 1, z, seed)), 0.06, hash(x, 2, z)))
            let n = fbm(x, z, 7, seed + 5) + Double(min(d, 14)) * 0.008
            if n > 0.6 {
                // Undergrowth sways.
                let h = min(jsRound((n - 0.6) * 22), south ? 2 : d < 5 ? 2 : 5)
                if h >= 1 {
                    for y in g + 1 ... g + h {
                        ctx.vol.set(x, y, z, jit(y == g + h ? 0x5F9A3E : pick(greens, hash(x, y, z, seed)), 0.1, hash(x, y, z, 2)), channel: .sway)
                    }
                }
            } else if hash(x, 3, z, seed) > 0.988 {
                ctx.vol.set(x, g + 1, z, pick([0xE8D44A, 0xD94B6A, 0xB98BE0], hash(x, 4, z)), channel: .sway)
            }
        }
    }

    /// A grove sunk into the floor: soil and undergrowth.
    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone _: Bool) {
        let seed = ctx.seed, n = vnoise(Double(x), Double(z), 2.5, seed + 7)
        if d < 1.5, n > 0.32 {
            ctx.fill(x, z, 0, FY - 2, 0x4B3826)
            ctx.vol.set(x, FY - 1, z, jit(shade(0x6F7A58, 0.85), 0.08, hash(x, 1, z)))
            return
        }
        let soil = FY - 2
        ctx.fill(x, z, 0, soil - 1) { y in jit(0x4B3826, 0.1, hash(x, y, z)) }
        let h = hash(x, 5, z, seed)
        ctx.vol.set(x, soil, z, h < 0.12 ? pick([0x8A5A2A, 0xA86A2C, 0x7A4A22], hash(x, 6, z)) : jit(pick([0x3E6A2C, 0x4D7C33, 0x557F34], hash(x, 7, z)), 0.06, hash(x, 8, z)))
        let u = fbm(x, z, 4, seed + 13)
        if u > 0.56, d > 1.5 {
            let uh = min(3, 1 + jsRound((u - 0.56) * 14))
            for y in soil + 1 ... soil + uh {
                ctx.vol.set(x, y, z, jit(y == soil + uh ? 0x6AA043 : 0x3F7A2E, 0.1, hash(x, y, z, 3)), channel: .sway)
            }
        }
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        for t in tiles {
            let jx = jsRound((hash(t.r, t.c, 1, ctx.seed) - 0.5) * 3), jz = jsRound((hash(t.r, t.c, 2, ctx.seed) - 0.5) * 3)
            Props.tree(&ctx.vol, t.x + 8 + jx, t.z + 8 + jz, FY - 2, trunkH: 7, trunkW: t.alone ? 3 : 2, seed: t.r * 9 + t.c, R: t.alone ? 6.5 : 6)
            if hash(t.r, t.c, 4) > 0.4 {
                Props.mushroom(&ctx.vol, t.x + 3, t.z + 12, FY - 2, stemH: 2, R: 2)
            }
        }
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 4, 0x4A4A3A)
        Props.mushroom(&ctx.vol, cx, cz, FY, stemH: 9, R: 5, cap: 0x1F4A55, spot: 0x8FF6FF, glow: true, glowCol: 0x6FE3EF, stemW: 2, stem: 0xD8E6DC)
        Props.mushroom(&ctx.vol, cx + 4, cz + 2, FY, stemH: 3, R: 2.2, cap: 0x1F4A55, spot: 0x8FF6FF, glow: true, glowCol: 0x6FE3EF, stem: 0xD8E6DC)
        ctx.addLight(x: Double(cx), y: Double(FY + 12), z: Double(cz), color: 0x6FE3EF, intensity: 22, distance: 75)
    }

    public func decorate(_ ctx: BuildContext) {
        ctx.decorate(step: 24, distance: 13, sides: [.north]) { x, z, _, i, g in
            if i % 2 != 0 {
                Props.pine(&ctx.vol, x, z, g, tiers: 5, R: 6, seed: i)
            } else {
                Props.tree(&ctx.vol, x, z, g, trunkH: 9, seed: i, R: 7)
            }
        }
        ctx.decorate(step: 26, distance: 13, sides: [.west, .east]) { x, z, _, i, g in
            switch i % 3 {
            case 0: Props.tree(&ctx.vol, x, z, g, trunkH: 6, seed: i + 30, R: 6)
            case 1: Props.stump(&ctx.vol, x, z, g)
            default: Props.mushroom(&ctx.vol, x, z, g, stemH: 3, R: 3)
            }
        }
        ctx.decorate(step: 18, distance: 8, sides: [.south]) { x, z, _, i, g in
            if i % 2 != 0 {
                Props.fern(&ctx.vol, x, z, g)
            } else {
                Props.mushroom(&ctx.vol, x, z, g, stemH: 2, R: 2)
            }
        }
    }

    public func wallTint(_ ctx: BuildContext, x: Int, y: Int, z: Int, top: Bool, color: Int) -> Int {
        let n = vnoise(Double(x) + Double(y) * 0.5, Double(z), 4, ctx.seed + 8)
        if top, n > 0.57 {
            return jit(0x5F8F3A, 0.12, hash(x, y, z))
        }
        if y == FY, n > 0.62 {
            return jit(0x557F34, 0.12, hash(x, y, z))
        }
        return color
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = vnoise(x, z, 4, ctx.seed + 4)
        return n > 0.5 + Double(d) * 0.045 ? SpillVoxel(jit(pick([0x4D7C33, 0x5C8C3A, 0x3E6A2C], hash(x, 1, z)), 0.08, hash(x, 2, z))) : nil
    }
}
