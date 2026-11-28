//
//  BronzeWorkshop.swift
//  Copyright © 2026 Theseus.
//

private let FY = VoxelScale.floorY

/// Riveted plates and bronze trim. Blocked tiles open onto the gears below
/// (`research/voxel-art/site/p3-biomes.js:410-459`). The gears in the pit
/// and the standing gears turn (``AmbientEffect`` "spin").
public struct BronzeWorkshop: Biome {
    public let id = "workshop"
    public let name = "Bronze Workshop"
    public let palette = BiomePalette(wall: 0xD2C7B0, cap: 0xC9A35A, post: 0xBFB398, floorA: 0x6F665A, floorB: 0x5E564B, under: 0x3D3832, plinth: 0x3B3632, path: 0x7A6A50)
    public let atmosphere = Atmosphere(
        background: 0x120E0A, vignette: 0x0E0A06, vignetteAlpha: 0.9,
        sunColor: 0xFFEED8, sunIntensity: 1.55, sunDirection: SIMD3(-0.5, 1.35, -0.3),
        skyColor: 0xE8DCC8, groundColor: 0x2A2218, hemisphereIntensity: 1.2,
    )

    /// The big pit gear's speed, radians a second; meshing gears turn the
    /// other way at the tooth ratio.
    static let gearSpeed: Float = 0.35

    static let gearPit: BiomeKit.Pit = {
        var pit = BiomeKit.Pit(level: FY - 10)
        pit.rock = 0x3B3632
        pit.slope = 2.2
        pit.wall = { _, x, y, z in
            (x + z) % 6 == 0 && y % 4 == 0 ? 0xC9A35A : VoxelColor.jit(0x3B3632, 0.08, VoxelNoise.hash(x >> 2, y >> 2, z >> 2))
        }
        pit.lip = { _, x, z in VoxelColor.jit(0x5E564B, 0.05, VoxelNoise.hash(x, 1, z)) }
        pit.liquid = { ctx, x, z, _ in
            if (x & 3) == 0 || (z & 3) == 0 {
                return SpillVoxel(0x1A1714)
            }
            let hot = VoxelNoise.fbm(x, z, 5, ctx.seed) > 0.62
            return SpillVoxel(hot ? 0xFF8A2A : 0x2A2420, hot ? .bright : .off)
        }
        // The pit floor is a grate with embers, not a liquid.
        pit.liquidChannel = .still
        return pit
    }()

    public init() {}

    public func floorDetail(_: BuildContext, x _: Int, z _: Int, lx: Int, lz: Int, color: Int) -> Int {
        (lx == 2 || lx == 13) && (lz == 2 || lz == 13) ? 0xB08A3E : color
    }

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed
        ctx.forMargin { x, z, _, _ in
            let top = FY - 4, plate = hash(x >> 3, 1, z >> 3, seed) > 0.7, lx = x & 7, lz = z & 7
            ctx.fill(x, z, 0, top) { y in
                if y < top {
                    return 0x2A2622
                }
                if plate {
                    return (lx == 1 || lx == 6) && (lz == 1 || lz == 6) ? 0xC9A35A : jit(0x6A5A40, 0.05, hash(x, y, z))
                }
                return lx == 0 || lz == 0 ? 0x24201C : jit(0x3A3530, 0.08, hash(x >> 3, y, z >> 3))
            }
        }
    }

    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone _: Bool) {
        Self.gearPit.column(ctx, x, z, d)
    }

    public func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile]) {
        guard let minX = tiles.map(\.x).min(), let maxX = tiles.map(\.x).max(),
              let minZ = tiles.map(\.z).min(), let maxZ = tiles.map(\.z).max()
        else {
            return
        }

        let cx = jsRound(Double(minX + maxX + 16) / 2), cz = jsRound(Double(minZ + maxZ + 16) / 2)
        let speed = Self.gearSpeed
        ctx.spinningGear(cx - 3, FY - 6, cz - 2, R: 9, teeth: 16, thick: 2, col: 0xB08A3E, speed: speed)
        for t in tiles {
            let sign: Float = (t.r + t.c) % 2 == 0 ? -1 : 1
            ctx.spinningGear(t.x + 8 + (t.c % 2 != 0 ? 2 : -2), FY - 8 + t.r % 2, t.z + 8, R: 4, teeth: 8, thick: 2, col: 0x9A7432, rot: Double(t.r), speed: sign * speed * 2)
        }
        ctx.spinningGear(cx + 9, FY - 4, cz + 7, R: 5, teeth: 10, thick: 2, col: 0xC9A35A, speed: -speed * 1.6)
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        Props.lampPedestal(ctx, cx, cz, 6, 0x4A423A)
        Props.gear(&ctx.vol, cx, FY + 1, cz, R: 3, teeth: 8, thick: 1, col: 0xB08A3E)
        // A bronze tripod.
        for (dx, dz) in [(-2, -2), (1, -2), (-1, 1)] {
            for k in 0 ..< 8 {
                let ox = jsRound(Double(dx < 0 ? 1 : -1) * Double(k) / 5), oz = jsRound(Double(dz < 0 ? 1 : -1) * Double(k) / 5)
                ctx.vol.set(cx + dx + ox, FY + 2 + k, cz + dz + oz, 0x9A7432)
            }
        }
        Props.fireBowl(&ctx.vol, cx, cz, FY + 10, w: 6, fire: [0xFFF6C8, 0xFFD060, 0xFF9A2A], bowl: 0xB08A3E)
        ctx.addLight(x: Double(cx), y: Double(FY + 14), z: Double(cz), color: 0xFFCF6A, intensity: 22, distance: 75)
    }

    public func decorate(_ ctx: BuildContext) {
        ctx.decorate(step: 34, distance: 13, sides: [.north]) { x, z, _, i, g in
            if i % 2 != 0 {
                // A standing gear, turning.
                ctx.spinningGear(x, g + 10, z, R: 8, teeth: 14, thick: 2, col: 0xB08A3E, axis: "z", speed: Self.gearSpeed * (i % 4 == 1 ? 1 : -1))
            } else {
                Props.crate(&ctx.vol, x - 4, z - 4, g, s: 8)
                Props.crate(&ctx.vol, x - 3, z - 3, g + 8, s: 6)
            }
        }
        ctx.decorate(step: 28, distance: 12, sides: [.west, .east]) { x, z, _, i, g in
            switch i % 3 {
            case 0: Props.barrel(&ctx.vol, x, z, g, col: 0x7A5A3A)
            case 1: Props.anvil(&ctx.vol, x, z, g)
            default: Props.pipes(&ctx.vol, x - 6, z, g, L: 8)
            }
        }
        ctx.decorate(step: 22, distance: 8, sides: [.south]) { x, z, _, i, g in
            if i % 2 != 0 {
                Props.gear(&ctx.vol, x, g + 1, z, R: 3, teeth: 8, thick: 1, col: 0x9A7432)
            } else {
                Props.crate(&ctx.vol, x - 2, z - 2, g, s: 5)
            }
        }
    }

    public func spill(_ ctx: BuildContext, x: Int, z: Int, distance d: Int) -> SpillVoxel? {
        let n = vnoise(x, z, 3, ctx.seed + 4)
        guard n > 0.66 + Double(d) * 0.05 else {
            return nil
        }

        return SpillVoxel(hash(x, 3, z) < 0.3 ? 0xB08A3E : jit(0x2A2622, 0.1, hash(x, 4, z)))
    }
}
