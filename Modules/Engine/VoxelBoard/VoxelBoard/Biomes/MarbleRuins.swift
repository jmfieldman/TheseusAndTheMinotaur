//
//  MarbleRuins.swift
//  Copyright © 2026 Theseus.
//

private let FY = VoxelScale.floorY

/// White marble in a meadow. Blocked tiles are overgrown garden beds with
/// olive trees and fallen drums (`research/voxel-art/site/p3-biomes.js:461-517`).
public struct MarbleRuins: Biome {
    public let id = "marble"
    public let name = "Marble Ruins"
    public let palette = BiomePalette(wall: 0xF0ECE4, cap: 0xFBF9F4, post: 0xE2DDD2, floorA: 0xBDB39F, floorB: 0xA79D8A, under: 0x8A8272, plinth: 0x9A9284, path: 0xC9BFA8)
    public let atmosphere = Atmosphere(
        background: 0x101810, vignette: 0x0A120A, vignetteAlpha: 0.85,
        sunColor: 0xFFF6E2, sunIntensity: 1.75, sunDirection: SIMD3(-0.5, 1.4, -0.3),
        skyColor: 0xE2ECF5, groundColor: 0x404A30, hemisphereIntensity: 1.25,
    )

    static let grass = [0x5F8A3E, 0x6F9A48, 0x557F34]

    public init() {}

    public func floorDetail(_ ctx: BuildContext, x: Int, z: Int, lx _: Int, lz _: Int, color: Int) -> Int {
        abs(vnoise(x, z, 6, ctx.seed + 2) - 0.5) < 0.025 ? shade(color, 0.88) : color
    }

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed
        ctx.forMargin { x, z, _, _ in
            let g = FY - 3 + jsRound(vnoise(x, z, 10, seed) * 1.5)
            ctx.fill(x, z, 0, g - 1, 0x5A4A36)
            let paving = fbm(x, z, 9, seed + 4) > 0.64
            let top =
                if paving {
                    jit(((x >> 2) + (z >> 2)) % 2 != 0 ? 0xE6E0D4 : 0xD2CBBC, 0.04, hash(x >> 2, 1, z >> 2))
                } else {
                    jit(pick(Self.grass, hash(x, 1, z, seed)), 0.06, hash(x, 2, z))
                }
            ctx.vol.set(x, g, z, top)
            if !paving, hash(x, 3, z, seed) > 0.975 {
                ctx.vol.set(x, g + 1, z, pick([0xD8342C, 0xF2EFE6, 0x9A6AD0, 0xE8C840], hash(x, 4, z)), channel: .sway)
            }
        }
    }

    /// An overgrown garden bed sunk into the floor: grass and poppies.
    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone _: Bool) {
        let seed = ctx.seed, n = vnoise(Double(x), Double(z), 2.5, seed + 7)
        if d < 1.5, n > 0.3 {
            ctx.fill(x, z, 0, FY - 2, 0x5A4A36)
            ctx.vol.set(x, FY - 1, z, jit(0xD9D2C4, 0.05, hash(x, 1, z)))
            return
        }
        ctx.fill(x, z, 0, FY - 3, 0x5A4A36)
        ctx.vol.set(x, FY - 2, z, jit(pick(Self.grass, hash(x, 1, z, seed)), 0.06, hash(x, 2, z)))
        let f = fbm(x, z, 4, seed + 21)
        if f > 0.58, hash(x, 3, z, seed) > 0.35 {
            ctx.vol.set(x, FY - 1, z, pick([0xD8342C, 0xD8342C, 0xF2EFE6, 0x9A6AD0], hash(x, 4, z, seed)), channel: .sway)
        } else if hash(x, 5, z, seed) > 0.8 {
            ctx.vol.set(x, FY - 1, z, 0x6F9A48, channel: .sway)
        }
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        for (i, t) in tiles.enumerated() {
            if t.alone || i % 2 == 0 {
                Props.olive(&ctx.vol, t.x + 8, t.z + 8, FY - 2, seed: t.r * 5 + t.c)
            } else {
                Props.column(&ctx.vol, t.x + 8, t.z + 8, FY - 2, w: 6, h: 10, broken: true, col: 0xF0ECE4, fluted: true, seed: i)
            }
        }
        if tiles.count > 1, !tiles[0].alone {
            let t = tiles[0]
            Props.drum(&ctx.vol, t.x + 1, t.z + 13, FY - 2, r: 2, len: 13, col: 0xF0ECE4, fluted: true, moss: true)
        }
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 6, 0xC9C2B4)
        Props.column(&ctx.vol, cx, cz, FY, w: 4, h: 9, col: 0xF0ECE4, fluted: true)
        Props.fireBowl(&ctx.vol, cx, cz, FY + 10, w: 6, fire: [0xFFF8D8, 0xFFD87A, 0xFFA84A], bowl: 0xD8B04A)
        ctx.addLight(x: Double(cx), y: Double(FY + 14), z: Double(cz), color: 0xFFD87A, intensity: 20, distance: 70)
    }

    public func decorate(_ ctx: BuildContext) {
        ctx.decorate(step: 22, distance: 13, sides: [.north]) { x, z, _, i, g in
            if i % 3 == 2 {
                Props.cypress(&ctx.vol, x, z, g, h: 18 + (i % 2) * 4)
            } else {
                Props.column(&ctx.vol, x, z, g, w: 6, h: 12 + (i % 3) * 5, broken: i % 2 == 0, col: 0xF0ECE4, fluted: true, seed: i)
            }
        }
        ctx.decorate(step: 28, distance: 13, sides: [.west, .east]) { x, z, _, i, g in
            switch i % 3 {
            case 0: Props.olive(&ctx.vol, x, z, g, seed: i)
            case 1: Props.drum(&ctx.vol, x - 5, z, g, r: 3, len: 10, col: 0xF0ECE4, fluted: true)
            default: Props.amphora(&ctx.vol, x, z, g, col: 0xC9784A)
            }
        }
        ctx.decorate(step: 20, distance: 8, sides: [.south]) { x, z, _, i, g in
            Props.flowers(&ctx.vol, x, z, g, seed: i, R: 3)
        }
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = vnoise(x, z, 4, ctx.seed + 4)
        guard n > 0.55 + Double(d) * 0.045 else {
            return nil
        }

        return SpillVoxel(hash(x, 9, z) < 0.12 ? 0xD8342C : jit(0x6F9A48, 0.08, hash(x, 2, z)))
    }
}
