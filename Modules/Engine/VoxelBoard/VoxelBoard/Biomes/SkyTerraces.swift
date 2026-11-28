//
//  SkyTerraces.swift
//  Copyright © 2026 Theseus.
//

private let FY = VoxelScale.floorY

/// A marble terrace floating above the clouds. Blocked tiles drop away into
/// open sky; cloud banks carry the paths in and out
/// (`research/voxel-art/site/p3-biomes.js:560-626`). The lamp orbs bob and
/// the low clouds drift.
public struct SkyTerraces: Biome {
    public let id = "sky"
    public let name = "Sky Terraces"
    public let palette = BiomePalette(wall: 0xF4F2EE, cap: 0xE6C66A, post: 0xE6E2DA, floorA: 0xD2D8E4, floorB: 0xBCC4D4, under: 0xA8A090, plinth: 0xC8C2B4, path: 0xE6DCC0, plinthBottom: FY - 7)
    public let atmosphere = Atmosphere(
        background: 0x8FB4DE, vignette: 0x506EA0, vignetteAlpha: 0.55,
        sunColor: 0xFFF8EC, sunIntensity: 1.45, sunDirection: SIMD3(-0.5, 1.4, -0.3),
        skyColor: 0xDCE8FF, groundColor: 0x8A8AA8, hemisphereIntensity: 1.1,
    )

    /// Cloud color by depth below the cloud top.
    static func cloudColor(_ fromTop: Int) -> Int {
        fromTop == 0 ? 0xFBFBFF : fromTop == 1 ? 0xF0EEFA : fromTop < 4 ? 0xE2DCF0 : 0xCFC6E2
    }

    static let openSky: BiomeKit.Pit = {
        var pit = BiomeKit.Pit(level: -1)
        pit.floor = FY - 7
        pit.slope = 1.2
        pit.wall = { _, x, y, z in VoxelColor.jit(y > FY - 4 ? 0xC8C2B4 : 0x9A8F80, 0.06, VoxelNoise.hash(x >> 1, y, z >> 1)) }
        pit.lip = { _, x, z in VoxelColor.jit(0xE6E2DA, 0.04, VoxelNoise.hash(x, 1, z)) }
        return pit
    }()

    public init() {}

    public func terrain(_ ctx: BuildContext) {
        let seed = ctx.seed
        ctx.forMargin { x, z, _, _ in
            let c = fbm(x, z, 18, seed) * 0.7 + vnoise(x, z, 6, seed + 3) * 0.3
            if c > 0.34 {
                let h = min(7, jsRound((c - 0.34).squareRoot() * 11))
                for y in 0 ... max(0, h) {
                    ctx.vol.set(x, y, z, Self.cloudColor(h - y))
                }
            }
        }
    }

    /// The floating island under the terrace.
    public func underside(_ ctx: BuildContext) {
        for z in ctx.pz0 ..< ctx.pz1 {
            for x in ctx.px0 ..< ctx.px1 {
                let din = min(x - ctx.px0, ctx.px1 - 1 - x, z - ctx.pz0, ctx.pz1 - 1 - z)
                let hang = min(16, jsRound(Double(din) * 0.55 + fbm(x, z, 6, ctx.seed) * 5))
                var y = FY - 8
                while y > FY - 8 - hang, y >= 0 {
                    ctx.vol.set(x, y, z, jit(y > FY - 11 ? 0x9A8F80 : 0x7A6F62, 0.08, hash(x >> 1, y >> 1, z >> 1)))
                    y -= 1
                }
            }
        }
    }

    public func blocker(_ ctx: BuildContext, x: Int, z: Int, distance d: Double, edgeDistance _: Int, alone _: Bool) {
        Self.openSky.column(ctx, x, z, d)
    }

    /// A cloud bank under each path in or out, so Theseus has something to
    /// walk on.
    public func corridorBase(_ ctx: BuildContext, frame: DoorFrame, door: BoardDoor, a: Int, k: Int, s _: Int) -> Bool {
        let mid = Double(door.span0 + door.span1 - 1) / 2, dk = max(0, abs(Double(k) - mid) - 6)
        let top = jsRound(Double(FY) - 2 - dk * 1.3 + (vnoise(a, k, 3, ctx.seed) - 0.5) * 2)
        let bottom = max(0, top - 7)
        if bottom <= top {
            for y in bottom ... top {
                frame.put(&ctx.vol, a, k, y, Self.cloudColor(top - y))
            }
        }
        return true
    }

    public func lamp(_ ctx: BuildContext, x cx: Int, z cz: Int) {
        ctx.vol.fitClearBox(cx - 5, 0, cz - 5, 10, 60, 10)
        ctx.vol.fitBox(cx - 3, FY - 6, cz - 3, 6, 6, 6) { x, y, z in jit(0x9A8F80, 0.08, hash(x, y, z)) }
        ctx.vol.fitBox(cx - 3, FY, cz - 3, 6, 1, 6, 0xF4F2EE)
        Props.column(&ctx.vol, cx, cz, FY, w: 4, h: 6, col: 0xF4F2EE, cap: 0xE6C66A, fluted: true)
        // The orb floats over the column, bobbing.
        let pivot = SIMD3<Float>(Float(cx), Float(FY + 13), Float(cz))
        ctx.addMovingProp("bob", x0: cx - 3, y0: FY + 10, z0: cz - 3, w: 6, h: 6, d: 6, pivot: pivot, parameters: ["amplitude": 0.6, "period": 4]) { v in
            for dy in -3 ..< 3 {
                for dz in -3 ..< 3 {
                    for dx in -3 ..< 3 {
                        let fx = Double(dx) + 0.5, fy = Double(dy) + 0.5, fz = Double(dz) + 0.5
                        let r = (fx * fx + fy * fy + fz * fz).squareRoot()
                        if r < 2.9 {
                            v.set(cx + dx, FY + 13 + dy, cz + dz, r < 1.8 ? 0xFFFFFF : 0xCFF4FF, .bright)
                        }
                    }
                }
            }
        }
        ctx.addLight(x: Double(cx), y: Double(FY + 13), z: Double(cz), color: 0xCFF4FF, intensity: 22, distance: 75)
    }

    public func decorate(_ ctx: BuildContext) {
        // Floating terrace islets, some with a column.
        ctx.decorate(step: 34, distance: 14, sides: [.north, .west, .east]) { x, z, _, i, _ in
            ctx.vol.fitClearBox(x - 7, 0, z - 7, 14, 40, 14)
            let y0 = FY - 5 - (i % 3) * 2
            for dz in -5 ..< 5 {
                for dx in -5 ..< 5 {
                    let depth = 5 - max(abs(Double(dx) + 0.5), abs(Double(dz) + 0.5)) * 0.8
                    var k = 0
                    while Double(k) < depth {
                        ctx.vol.set(x + dx, y0 - k, z + dz, k == 0 ? 0xF4F2EE : jit(0x9A8F80, 0.08, hash(dx, k, dz)))
                        k += 1
                    }
                }
            }
            if i % 2 == 0 {
                Props.column(&ctx.vol, x, z, y0, w: 4, h: 8 + (i % 3) * 3, broken: i % 4 == 0, col: 0xF4F2EE, cap: 0xE6C66A, fluted: true, seed: i)
            }
        }
        // Low clouds on the camera side, drifting.
        ctx.decorate(step: 30, distance: 10, sides: [.south]) { x, z, _, i, _ in
            let cy = FY - 8
            let x0 = max(0, x - 11), z0 = max(0, z - 9), y0 = max(0, cy - 6)
            let w = min(ctx.sizeX, x + 12) - x0, d = min(ctx.sizeZ, z + 10) - z0, h = cy + 8 - y0
            let pivot = SIMD3<Float>(Float(x), Float(cy), Float(z))
            ctx.addMovingProp("drift", x0: x0, y0: y0, z0: z0, w: w, h: h, d: d, pivot: pivot, parameters: ["dx": i % 2 == 0 ? 0.5 : -0.5, "dz": 0, "range": 6]) { v in
                Props.cloud(&v, x, cy, z, seed: i, n: 4, R: 4)
            }
        }
    }
}
