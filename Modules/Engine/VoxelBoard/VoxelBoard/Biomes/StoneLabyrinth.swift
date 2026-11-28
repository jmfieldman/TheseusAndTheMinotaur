//
//  StoneLabyrinth.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// The classic maze: pale walls, dusty flagstones, broken columns. Groups
/// of blocked tiles fall away into a chasm; a lone one becomes a dais with
/// a broken column (`research/voxel-art/site/p3-biomes.js:118-178`).
public struct StoneLabyrinth: Biome {
    public let id = "stone"
    public let name = "Stone Labyrinth"
    public let palette = BiomePalette(wall: 0xD6CBAD, cap: 0xEBE3CB, post: 0xC4B99B, floorA: 0xA39B8B, floorB: 0x857E71, under: 0x5A554D, plinth: 0x46423C, path: 0x8A7A55)
    public let atmosphere = Atmosphere(
        background: 0x0D0D10, vignette: 0x060609, vignetteAlpha: 0.9,
        sunColor: 0xFFF0D8, sunIntensity: 1.7, sunDirection: SIMD3(-0.55, 1.35, -0.25),
        skyColor: 0xC3CBDB, groundColor: 0x2A2622, hemisphereIntensity: 1.25,
    )

    static let FY = VoxelScale.floorY

    static let chasm: BiomeKit.Pit = {
        var pit = BiomeKit.Pit(level: 1)
        pit.slope = 2.4
        pit.wall = { ctx, x, y, z in
            VoxelColor.jit(VoxelColor.shade(0x6D685F, 0.18 + 0.82 * Foundation.pow(Double(y) / Double(FY), 1.6)), 0.08, VoxelNoise.hash(x >> 1, y / 2, z >> 1, ctx.seed))
        }
        pit.island = { ctx, x, z, d in
            VoxelNoise.fbm(x, z, 5, ctx.seed + 9) > 0.7 ? jsRound(Double(FY - 6) - (d - 4.5) * 0.4) : nil
        }
        pit.liquid = { _, _, _, _ in SpillVoxel(0x0A0A0C) }
        pit.liquidChannel = .still
        return pit
    }()

    public init() {}

    public func terrain(_ ctx: BuildContext) {
        ctx.forMargin { x, z, _, _ in
            let stagger = ((z / 8) % 2) * 4
            let sx = (x + stagger) / 8, sz = z / 8, hs = VoxelNoise.hash(sx, 3, sz, ctx.seed)
            let top = Self.FY - 5 + (hs > 0.72 ? 1 : 0) - (hs < 0.08 ? 1 : 0)
            let edge = (x + stagger) % 8 == 0 || z % 8 == 0
            ctx.fill(x, z, 0, top) { y in
                edge && y == top ? 0x1F1F23 : VoxelColor.jit(VoxelColor.jit(0x36373D, 0.14, hs), 0.05, VoxelNoise.hash(x, y, z, ctx.seed))
            }
            if VoxelNoise.hash(x, 9, z, ctx.seed) > 0.994 {
                ctx.vol.box(x, top + 1, z, 2, 1, 2, VoxelColor.jit(0x6A665E, 0.1, VoxelNoise.hash(x, 2, z)))
            }
        }
    }

    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone: Bool) {
        if alone {
            let top = d < 2.5 ? Self.FY - 1 : Self.FY
            ctx.fill(x, z, 0, top) { y in
                y == top ? VoxelColor.jit(d < 2.5 ? 0xB9AE96 : 0xCFC4AB, 0.04, VoxelNoise.hash(x, y, z)) : 0x6A655C
            }
            return
        }
        Self.chasm.column(ctx, x, z, d)
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        for t in tiles {
            if t.alone {
                Props.column(&ctx.vol, t.x + 8, t.z + 8, Self.FY, w: 6, h: 12, broken: true, col: 0xCFC6B2, seed: t.r)
            } else {
                // A few blocks caught on the ledges.
                for k in 0 ..< 3 {
                    let x = t.x + 3 + Int(VoxelNoise.hash(t.r, t.c, k) * 10), z = t.z + 3 + Int(VoxelNoise.hash(t.c, t.r, k) * 10)
                    if ctx.distAt(x, z) > 3, ctx.distAt(x, z) < 6 {
                        ctx.vol.box(x, ctx.vol.top(x, z) + 1, z, 3, 2, 3, VoxelColor.jit(palette.wall, 0.06, VoxelNoise.hash(x, k, z)))
                    }
                }
            }
        }
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 6, 0x5D5952)
        ctx.vol.box(cx - 1, Self.FY + 1, cz - 1, 2, 9, 2, 0x2F3238)
        Props.lanternHead(&ctx.vol, cx - 3, Self.FY + 10, cz - 3, 6, frame: 0x2A2D33, glow: 0x6FE3EF)
        ctx.vol.box(cx - 2, Self.FY + 16, cz - 2, 4, 1, 4, 0x2A2D33)
        ctx.addLight(x: Double(cx), y: Double(Self.FY + 13), z: Double(cz), color: 0x6FE3EF, intensity: 22, distance: 75)
    }

    public func decorate(_ ctx: BuildContext) {
        ctx.decorate(step: 30, distance: 12, sides: [.north]) { x, z, _, i, g in
            Props.column(&ctx.vol, x, z, g, w: 6, h: 10 + Int(VoxelNoise.hash(i, 1, 2) * 10), broken: true, col: 0x8A8478, seed: i)
        }
        ctx.decorate(step: 26, distance: 12, sides: [.west, .east]) { x, z, _, i, g in
            switch i % 3 {
            case 0: Props.amphora(&ctx.vol, x, z, g)
            case 1: Props.column(&ctx.vol, x, z, g, w: 6, h: 6 + i % 5, broken: true, col: 0x8A8478, seed: i)
            default: Props.rubble(&ctx.vol, x, z, seed: i)
            }
        }
        ctx.decorate(step: 24, distance: 9, sides: [.south]) { x, z, _, i, _ in
            Props.rubble(&ctx.vol, x, z, n: 4, R: 3, max: 3, seed: i)
        }
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = VoxelNoise.vnoise(x, z, 3, ctx.seed + 4)
        guard n > 0.64 + Double(d) * 0.05, VoxelNoise.hash(x, 0, z, ctx.seed) > 0.45 else {
            return nil
        }

        return SpillVoxel(VoxelColor.jit(0x5D5952, 0.15, VoxelNoise.hash(x, 4, z)))
    }
}
