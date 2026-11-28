//
//  MinotaursSanctum.swift
//  Copyright © 2026 Theseus.
//

import Foundation

private let FY = VoxelScale.floorY

/// The final remix: a black altar of a maze on a thin ledge over an abyss.
/// Far below is a sea of blood-red magma with black spires; spike fences,
/// rune obelisks and cages stand on the ledge
/// (`research/voxel-art/site/p3-biomes.js:628-689`).
public struct MinotaursSanctum: Biome {
    public let id = "sanctum"
    public let name = "Minotaur's Sanctum"
    public let palette = BiomePalette(wall: 0xBFB2A0, cap: 0xE2D8C6, post: 0xB0A290, floorA: 0x4E3E3C, floorB: 0x3E302E, under: 0x221818, plinth: 0x1C1414, path: 0x3A2A2A, doorGlow: 0xFF3A1A)
    public let atmosphere = Atmosphere(
        background: 0x060101, vignette: 0x0A0000, vignetteAlpha: 0.95,
        sunColor: 0xD8C8E0, sunIntensity: 1.25, sunDirection: SIMD3(-0.5, 1.4, -0.3),
        skyColor: 0xA86058, groundColor: 0x200404, hemisphereIntensity: 1.0,
    )

    /// The magma sea (`SANCTUM_MAGMA`).
    static func magma(_ x: Int, _ z: Int, seed: Int) -> SpillVoxel {
        let f = VoxelNoise.fbm(Double(x) * 1.2, Double(z), 9, seed + 3)
        if f > 0.7, VoxelNoise.hash(x, 2, z) < 0.55 {
            return SpillVoxel(0xFF2A10, .bright)
        }
        return SpillVoxel(VoxelColor.jit(f > 0.5 ? 0x7A0C06 : 0x4A0604, 0.08, VoxelNoise.hash(x, 1, z)), .soft)
    }

    static let abyss: BiomeKit.Pit = {
        var pit = BiomeKit.Pit(level: 0)
        pit.slope = 2.8
        pit.wall = { ctx, x, y, z in
            VoxelColor.jit(VoxelColor.shade(0x3A2020, 0.2 + 0.8 * Foundation.pow(Double(y) / Double(FY), 1.5)), 0.1, VoxelNoise.hash(x >> 1, y >> 1, z >> 1, ctx.seed))
        }
        pit.lip = { _, x, z in VoxelColor.jit(0x3A2E2E, 0.06, VoxelNoise.hash(x, 1, z)) }
        pit.liquid = { ctx, x, z, _ in magma(x, z, seed: ctx.seed) }
        pit.liquidChannel = .churn
        return pit
    }()

    public init() {}

    public func floorDetail(_ ctx: BuildContext, x: Int, z: Int, lx _: Int, lz _: Int, color: Int) -> Int {
        abs(fbm(x, z, 7, ctx.seed + 5) - 0.5) < 0.018 ? 0x8A1A10 : color
    }

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed
        ctx.forMargin { x, z, d, _ in
            let ledge = Double(d) < 4 + vnoise(x, z, 5, seed) * 6
            if ledge {
                let top = FY - 3 + jsRound(vnoise(x, z, 4, seed + 2) * 1.5)
                for y in 0 ... top {
                    ctx.vol.set(x, y, z, jit(y == top ? 0x2A1E1E : shade(0x1C1414, 0.5 + Double(y) / Double(FY * 2)), 0.12, hash(x >> 1, y, z >> 1, seed)))
                }
                if hash(x, 5, z, seed) < 0.02 {
                    ctx.vol.set(x, top, z, 0xD8301A, .bright)
                }
                return
            }
            let sea = Self.magma(x, z, seed: seed)
            ctx.vol.set(x, 0, z, sea.color, sea.glow, channel: .churn)
            let sp = fbm(x, z, 6, seed + 9)
            if sp > 0.7 {
                let h = jsRound((sp - 0.7) * 40)
                if h >= 1 {
                    for y in 1 ... h {
                        ctx.vol.set(x, y, z, jit(0x141010, 0.15, hash(x, y, z)))
                    }
                }
            }
        }
    }

    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone _: Bool) {
        Self.abyss.column(ctx, x, z, d)
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        for t in tiles {
            ctx.addLight(x: Double(t.x + 8), y: 3, z: Double(t.z + 8), color: 0xFF2A10, intensity: 14, distance: 40)
            if t.alone {
                for (ox, oz) in [(4, 4), (11, 4), (4, 11), (11, 11)] {
                    Props.shard(&ctx.vol, t.x + ox, t.z + oz, 1, h: 9, w: 2, col: 0x141010, edge: 0x3A2A2A)
                }
            }
        }
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 6, 0x1C1414)
        // A spiked iron tripod.
        for (dx, dz) in [(-2, -2), (1, -2), (-1, 1)] {
            for k in 0 ..< 10 {
                let ox = jsRound(Double(dx < 0 ? 1 : -1) * Double(k) / 6), oz = jsRound(Double(dz < 0 ? 1 : -1) * Double(k) / 6)
                ctx.vol.set(cx + dx + ox, FY + 1 + k, cz + dz + oz, 0x2A2A30)
            }
        }
        for (dx, dz) in [(-4, -4), (3, -4), (-4, 3), (3, 3)] {
            ctx.vol.fitBox(cx + dx, FY + 1, cz + dz, 1, 3, 1, 0x8A8F98)
        }
        Props.fireBowl(&ctx.vol, cx, cz, FY + 11, w: 6, fire: [0xFFD8B8, 0xFF3A1A, 0x8A0A04], bowl: 0x1A1A1E)
        ctx.addLight(x: Double(cx), y: Double(FY + 15), z: Double(cz), color: 0xFF3A1A, intensity: 26, distance: 80)
    }

    public func decorate(_ ctx: BuildContext) {
        func onLedge(_ x: Int, _ z: Int) -> Bool {
            ctx.ground(x, z) >= FY - 4
        }
        ctx.decorate(step: 22, distance: 7, sides: [.north]) { x, z, _, i, g in
            guard onLedge(x, z) else {
                return
            }

            switch i % 3 {
            case 0: Props.obelisk(&ctx.vol, x, z, g, h: 16, col: 0x1E1818, rune: 0xFF2A10)
            case 1: Props.cage(&ctx.vol, x, z, g)
            default: Props.hornTotem(&ctx.vol, x, z, g)
            }
        }
        ctx.decorate(step: 20, distance: 7, sides: [.west, .east]) { x, z, _, i, g in
            guard onLedge(x, z) else {
                return
            }

            if i % 2 != 0 {
                Props.spikeFence(&ctx.vol, x, z, g, L: 10)
            } else {
                Props.chainPost(&ctx.vol, x, z, g)
            }
        }
        ctx.decorate(step: 18, distance: 6, sides: [.south]) { x, z, _, _, g in
            if onLedge(x, z) {
                Props.spikeFence(&ctx.vol, x, z, g, L: 12)
            }
        }
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = vnoise(x, z, 3, ctx.seed + 4)
        guard n > 0.64 + Double(d) * 0.05 else {
            return nil
        }

        return SpillVoxel(hash(x, 3, z) < 0.1 ? 0x8A1A10 : jit(0x1C1414, 0.12, hash(x, 4, z)))
    }
}
