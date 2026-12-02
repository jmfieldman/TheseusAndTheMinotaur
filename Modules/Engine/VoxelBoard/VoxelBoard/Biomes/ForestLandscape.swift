//
//  ForestLandscape.swift
//  Copyright © 2026 Theseus.
//

import Foundation

private let FY = VoxelScale.floorY

/// The Dark Forest's climb ground (`docs/design/landscape-generator.md`), on
/// the levels' tile grid: grassy glades, groves with one tree to a tile,
/// mossy ruins of the old flagstones, and still ponds; hedges and low ruined
/// walls on the tile lines; a great tree, a standing-stone ring and a well
/// as set pieces; glowing mushrooms for light; dirt paths with stepping
/// stones.
extension DarkForest {
    enum Ground: Equatable {
        case glade
        case grove
        case ruin
        case pond
    }

    static let soilTop = FY - 3
    static let waterTop = FY - 6
    static let greens = [0x3E6A2C, 0x4D7C33, 0x2F5624, 0x5A8A3A]
    static let glow = 0x6FE3EF

    public func landscape(_ ctx: BuildContext, plan: LandscapePlan) {
        plan.partition(size: 10, minimum: 3, seed: ctx.seed &+ 7)
        let kinds = LandscapeKit.kinds(plan, seed: ctx.seed &+ 4, first: [.glade, .grove, .ruin], mix: [(.glade, 30), (.grove, 35), (.ruin, 20), (.pond, 15)], rare: .pond, fallback: Ground.grove)
        var occupied = Set<Int>()
        var lights = 0
        Self.ground(ctx, plan: plan, kinds: kinds)
        Self.hedges(ctx, plan: plan, kinds: kinds, occupied: &occupied)
        Self.setPieces(ctx, plan: plan, kinds: kinds, occupied: &occupied, lights: &lights)
        Self.dress(ctx, plan: plan, kinds: kinds, occupied: occupied, lights: &lights)
    }

    /// The kind of ground at a cell (nil: not landscape); a plain glade
    /// where frames meet.
    static func kind(_ plan: LandscapePlan, _ kinds: [Ground], _ cell: Int?) -> Ground? {
        guard let cell, plan.use[cell].isGround, plan.region[cell] >= 0 else {
            return nil
        }

        return plan.seam[cell] ? .glade : kinds[plan.region[cell]]
    }

    // MARK: Ground

    static func ground(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground]) {
        let sx = ctx.sizeX, sz = ctx.sizeZ
        var water = [Bool](repeating: false, count: sx * sz)
        for z in 0 ..< sz {
            for x in 0 ..< sx {
                if let cell = plan.cellAt(x, z), plan.use[cell] == .free, kind(plan, kinds, cell) == .pond {
                    water[z * sx + x] = true
                }
            }
        }
        let depth = LandscapeKit.distances(water, sx, sz)

        for z in 0 ..< sz {
            for x in 0 ..< sx {
                let i = z * sx + x
                guard let k = kind(plan, kinds, plan.cellAt(x, z)), !ctx.reserved.contains(i) else {
                    continue
                }

                ctx.vol.clearBox(x, 1, z, 1, 20, 1)
                switch k {
                case .pond where water[i]: pondColumn(ctx, x, z, Double(depth[i]))
                case .ruin: ruinColumn(ctx, x, z)
                case .grove: groveColumn(ctx, x, z)
                default: gladeColumn(ctx, x, z)
                }
            }
        }
    }

    static func soil(_ ctx: BuildContext, _ x: Int, _ z: Int, _ top: Int) {
        ctx.fill(x, z, 0, top - 1) { y in VoxelColor.jit(0x4B3826, 0.1, VoxelNoise.hash(x, y, z)) }
    }

    static func gladeColumn(_ ctx: BuildContext, _ x: Int, _ z: Int) {
        let top = soilTop
        soil(ctx, x, z, top)
        let c = VoxelColor.jit(VoxelColor.pick(greens, VoxelNoise.hash(x, 1, z, ctx.seed)), 0.06, VoxelNoise.hash(x, 2, z))
        ctx.vol.set(x, top, z, VoxelColor.shade(c, 1.06 * LandscapeKit.tileTint(x, z, dark: 0.94)))
        // Tufts and the odd flower, swaying.
        let n = VoxelNoise.fbm(x, z, 6, ctx.seed + 5)
        if n > 0.64 {
            let h = min(3, jsRound((n - 0.64) * 18))
            if h >= 1 {
                for y in top + 1 ... top + h {
                    ctx.vol.set(x, y, z, VoxelColor.jit(y == top + h ? 0x6AA043 : 0x4D7C33, 0.1, VoxelNoise.hash(x, y, z, 2)), channel: .sway)
                }
            }
        } else if VoxelNoise.hash(x, 3, z, ctx.seed) > 0.985 {
            ctx.vol.set(x, top + 1, z, VoxelColor.pick([0xE8D44A, 0xD94B6A, 0xB98BE0, 0xF2EFE6], VoxelNoise.hash(x, 4, z)), channel: .sway)
        }
    }

    static func groveColumn(_ ctx: BuildContext, _ x: Int, _ z: Int) {
        let top = soilTop
        soil(ctx, x, z, top)
        // Leaf litter and moss under the canopy.
        let h = VoxelNoise.hash(x, 5, z, ctx.seed)
        let litter = VoxelNoise.vnoise(x, z, 5, ctx.seed + 13) > 0.55
        let c = litter ? VoxelColor.pick([0x6A4A26, 0x7A5A2E, 0x5A4022], h) : VoxelColor.pick([0x2F5624, 0x3E6A2C, 0x35502A], h)
        ctx.vol.set(x, top, z, VoxelColor.shade(VoxelColor.jit(c, 0.06, VoxelNoise.hash(x, 6, z)), 0.86 * LandscapeKit.tileTint(x, z)))
    }

    static func ruinColumn(_ ctx: BuildContext, _ x: Int, _ z: Int) {
        let top = soilTop + 1
        soil(ctx, x, z, top)
        // The old floor's checker, one slab a tile, grown over.
        let (c, r) = (x / VoxelScale.tile, z / VoxelScale.tile)
        let slab = VoxelColor.shade((c + r) % 2 == 0 ? 0x8A8C78 : 0x737560, 0.92 + VoxelNoise.hash(c, r, 2, ctx.seed) * 0.1)
        var color = VoxelColor.jit(slab, 0.04, VoxelNoise.hash(x, 3, z))
        if x % VoxelScale.tile == 0 || z % VoxelScale.tile == 0 {
            color = VoxelColor.shade(color, 0.8)
        }
        if VoxelNoise.vnoise(x, z, 4, ctx.seed + 19) > 0.62 {
            color = VoxelColor.jit(VoxelColor.pick([0x4D7C33, 0x5F8F3A], VoxelNoise.hash(x, 7, z)), 0.1, VoxelNoise.hash(x, 8, z))
        }
        ctx.vol.set(x, top, z, color)
    }

    static func pondColumn(_ ctx: BuildContext, _ x: Int, _ z: Int, _ d: Double) {
        let bed = d < 1.5 ? soilTop - 1 : max(waterTop - 3, soilTop - 2 - jsRound((d - 1.5) * 1.2))
        ctx.fill(x, z, 0, bed) { y in
            y == bed ? VoxelColor.jit(d < 2 ? 0x3E5A2A : 0x2A3A26, 0.06, VoxelNoise.hash(x, y, z)) : 0x3A2C20
        }
        if bed < waterTop {
            let n = VoxelNoise.fbm(Double(x) * 1.2, Double(z), 8, ctx.seed + 5)
            let c = n > 0.62 ? 0x2F6A6A : n > 0.45 ? 0x245656 : 0x1C4646
            ctx.vol.set(x, waterTop, z, VoxelColor.jit(c, 0.03, VoxelNoise.hash(x, 1, z)), channel: .ripple)
        }
    }

    // MARK: Hedges and walls (wave function collapse)

    /// Clipped hedges between glades and groves, low mossy walls round the
    /// ruins: on the tile lines, grown round the paths.
    static func hedges(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground], occupied: inout Set<Int>) {
        let cell = LandscapePlan.cell
        let walls = TileStructure.walls(plan: plan, seed: ctx.seed &+ 47) { i, side in
            let step = PathRouter.steps[side]
            guard let n = plan.index(i % plan.columns + step.x, i / plan.columns + step.y) else {
                return false
            }

            let both = [i, n].map { kind(plan, kinds, $0) }
            return ![i, n].contains { plan.low[$0] } && !both.contains(.pond) && (both.contains(.ruin) || both.contains(.glade))
        } weight: { walls, path in
            let n = walls.nonzeroBitCount
            if path {
                return [3, 1.6, 0.9, 0.2, 0][n]
            }
            let corner = n == 2 && walls != 5 && walls != 10
            return [7, 1.2, corner ? 1 : 0.8, 0.25, 0.02][n]
        }
        for (i, w) in walls.enumerated() where w != 0 {
            occupied.insert(i)
        }

        LandscapeKit.wallEdges(plan, walls) { c, r, horizontal in
            let i = r * plan.columns + c
            let step = horizontal ? SIMD2(0, 1) : SIMD2(1, 0)
            let stone = kind(plan, kinds, i) == .ruin || kind(plan, kinds, plan.index(c + step.x, r + step.y)) == .ruin
            let vx = horizontal ? c * cell : (c + 1) * cell, vz = horizontal ? (r + 1) * cell : r * cell
            let height = stone ? 4 + Int(VoxelNoise.hash(c, r, 11, ctx.seed) * 5) : 6 + Int(VoxelNoise.hash(c, r, 12, ctx.seed) * 3)
            let thick = stone ? -2 ..< 2 : -3 ..< 3
            for a in -2 ..< cell + 2 {
                for k in thick {
                    let x = horizontal ? vx + a : vx + k, z = horizontal ? vz + k : vz + a
                    guard x >= 0, z >= 0, x < ctx.sizeX, z < ctx.sizeZ, !ctx.reserved.contains(z * ctx.sizeX + x) else {
                        continue
                    }

                    let base = soilTop
                    if stone {
                        let crumble = jsRound(VoxelNoise.fbm(x, z, 5, ctx.seed + 13) * 5) - 1
                        let top = base + max(1, height - max(0, crumble))
                        for y in base + 1 ... top {
                            let course = y / 2, brick = ((horizontal ? x : z) + (course % 2) * 2) / 4
                            var col = VoxelColor.jit(0x8A8C78, 0.08, VoxelNoise.hash(brick, course, x + z, ctx.seed))
                            if y == top || VoxelNoise.vnoise(x, y * 2, 3, ctx.seed + 17) > 0.66 {
                                col = VoxelColor.jit(VoxelColor.pick([0x4D7C33, 0x5F8F3A], VoxelNoise.hash(x, y, z)), 0.1, VoxelNoise.hash(z, y, x))
                            }
                            ctx.vol.set(x, y, z, col)
                        }
                    } else {
                        // Rounded off at the ends and the top edges.
                        let end = a < 0 || a >= cell ? 1 : 0
                        let edge = k == thick.lowerBound || k == thick.upperBound - 1 ? 1 : 0
                        let top = base + height - end - edge
                        for y in base + 1 ... top {
                            let leaf = VoxelColor.jit(y >= top - 1 ? 0x4F7A34 : 0x3A6428, 0.1, VoxelNoise.hash(x, y, z))
                            ctx.vol.set(x, y, z, leaf, channel: y == top ? .sway : nil)
                        }
                        if VoxelNoise.hash(x, 9, z, ctx.seed) > 0.985 {
                            ctx.vol.set(x, top + 1, z, 0xF2EFE6)
                        }
                    }
                }
            }
        }
    }

    // MARK: Set pieces

    static func setPieces(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground], occupied: inout Set<Int>, lights: inout Int) {
        let cell = LandscapePlan.cell
        func take(_ col: Int, _ row: Int, _ w: Int, _ d: Int) {
            for r in row ..< row + d {
                for c in col ..< col + w {
                    if let i = plan.index(c, r) {
                        occupied.insert(i)
                    }
                }
            }
        }
        let glades = plan.regions.indices.filter { kinds[$0] == .glade }.sorted { plan.regions[$0].count > plan.regions[$1].count }
        let ruins = plan.regions.indices.filter { kinds[$0] == .ruin }.sorted { plan.regions[$0].count > plan.regions[$1].count }
        let wishes: [(regions: [Int], w: Int, d: Int, tall: Bool, build: (BuildContext, Int, Int, Int) -> Void)] = [
            (glades, 2, 2, true, greatTree),
            (glades + ruins, 2, 2, true, stoneRing),
            (ruins + glades, 1, 1, false, well),
        ]
        for wish in wishes {
            for k in wish.regions {
                if let at = LandscapeKit.spot(plan, region: k, w: wish.w, d: wish.d, tall: wish.tall, occupied: occupied) {
                    wish.build(ctx, at.col * cell, at.row * cell, ctx.seed &+ k)
                    take(at.col, at.row, wish.w, wish.d)
                    lights += 1
                    break
                }
            }
        }
    }

    /// An old broad oak over a bed of ferns and mushrooms (32 × 32 voxels).
    static func greatTree(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        let cx = x0 + 16, cz = z0 + 16, g = soilTop
        Props.disc(9) { dx, dz, d in
            if d < 8.5 {
                ctx.vol.set(cx + dx, g, cz + dz, VoxelColor.jit(VoxelColor.pick([0x5A4022, 0x3E6A2C], VoxelNoise.hash(dx, 1, dz, seed)), 0.08, VoxelNoise.hash(dx, 2, dz)))
            }
        }
        Props.tree(&ctx.vol, cx, cz, g, trunkH: 12, trunkW: 4, seed: seed, R: 12)
        for (dx, dz) in [(-9, 6), (8, 8), (-6, 10)] {
            Props.fern(&ctx.vol, cx + dx, cz + dz, g)
        }
        Props.mushroom(&ctx.vol, cx + 6, cz + 11, g, stemH: 3, R: 2.4, cap: 0x1F4A55, spot: 0x8FF6FF, glow: true, glowCol: glow, stem: 0xD8E6DC)
        ctx.addLight(x: Double(cx + 6), y: Double(g + 6), z: Double(cz + 11), color: glow, intensity: 16, distance: 60)
    }

    /// Four standing stones round a glowing mushroom ring (32 × 32 voxels).
    static func stoneRing(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        let cx = x0 + 16, cz = z0 + 16, g = soilTop
        for (n, (dx, dz)) in [(-10, -8), (10, -8), (-11, 7), (11, 7)].enumerated() {
            Props.obelisk(&ctx.vol, cx + dx, cz + dz, g, h: dz < 0 ? 14 : 8, col: 0x7A7C6C, rune: n % 2 == 0 ? glow : nil)
        }
        Props.fairyRing(&ctx.vol, cx, cz, g)
        Props.mushroom(&ctx.vol, cx, cz, g, stemH: 5, R: 3.4, cap: 0x1F4A55, spot: 0x8FF6FF, glow: true, glowCol: glow, stemW: 2, stem: 0xD8E6DC)
        ctx.addLight(x: Double(cx), y: Double(g + 8), z: Double(cz), color: glow, intensity: 24, distance: 80)
    }

    /// An old well, a bucket beside it (16 × 16 voxels).
    static func well(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        Props.well(&ctx.vol, x0 + 8, z0 + 8, soilTop + 1, col: 0x8A8C78)
        Props.mushroom(&ctx.vol, x0 + 13, z0 + 13, soilTop + 1, stemH: 2, R: 2, cap: 0x1F4A55, spot: 0x8FF6FF, glow: true, glowCol: glow, stem: 0xD8E6DC)
        ctx.addLight(x: Double(x0 + 13), y: Double(soilTop + 6), z: Double(z0 + 13), color: glow, intensity: 14, distance: 50)
    }

    // MARK: Dressing

    static func dress(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground], occupied: Set<Int>, lights: inout Int) {
        let cell = LandscapePlan.cell
        for i in plan.use.indices where !occupied.contains(i) && plan.use[i] == .free {
            guard let k = kind(plan, kinds, i) else {
                continue
            }

            let col = i % plan.columns, row = i / plan.columns
            let h = VoxelNoise.hash(col, row, 23, ctx.seed)
            // On the tile's middle, give or take a voxel or two.
            let x = col * cell + cell / 2 + Int((VoxelNoise.hash(col, row, 24, ctx.seed) - 0.5) * 4)
            let z = row * cell + cell / 2 + Int((VoxelNoise.hash(col, row, 25, ctx.seed) - 0.5) * 4)
            let g = ctx.ground(x, z)
            switch k {
            case .grove:
                // A tree to a tile; low ones by the boards.
                if plan.low[i] {
                    if h < 0.5 {
                        Props.fern(&ctx.vol, x, z, g)
                    } else {
                        Props.berryBush(&ctx.vol, x, z, g)
                    }
                } else if h < 0.5 {
                    Props.tree(&ctx.vol, x, z, g, trunkH: 6 + Int(h * 8), seed: i, R: 6.5)
                } else if h < 0.85 {
                    Props.pine(&ctx.vol, x, z, g, tiers: 4 + Int(h * 2), R: 6, seed: i)
                } else {
                    Props.stump(&ctx.vol, x, z, g)
                    Props.mushroom(&ctx.vol, x + 4, z + 3, g, stemH: 2, R: 2)
                }

            case .glade:
                if h < 0.1 {
                    Props.flowers(&ctx.vol, x, z, g, seed: i)
                } else if h < 0.16 {
                    Props.log(&ctx.vol, x, z, g, L: 9)
                } else if h < 0.22, lights < 10 {
                    Props.mushroom(&ctx.vol, x, z, g, stemH: 3, R: 2.4, cap: 0x1F4A55, spot: 0x8FF6FF, glow: true, glowCol: glow, stem: 0xD8E6DC)
                    ctx.addLight(x: Double(x), y: Double(g + 6), z: Double(z), color: glow, intensity: 14, distance: 50)
                    lights += 1
                } else if h < 0.3 {
                    Props.mushroom(&ctx.vol, x, z, g, stemH: 2, R: 2)
                }

            case .ruin:
                if h < 0.18, !plan.low[i] {
                    Props.column(&ctx.vol, x, z, g, w: 5, h: 5 + Int(h * 40), broken: true, col: 0x9A9C88, moss: true, seed: i)
                } else if h < 0.32 {
                    Props.rubble(&ctx.vol, x, z, n: 4, R: 4, palette: [0x8A8C78, 0x737560, 0x4D7C33], seed: i)
                }

            case .pond:
                if h < 0.3 {
                    Props.lily(&ctx.vol, x, waterTop, z, flower: h < 0.12)
                } else if h < 0.5 {
                    Props.reeds(&ctx.vol, x, z, max(g, waterTop), seed: i)
                }
            }
        }
    }

    // MARK: Paths

    /// A trodden dirt lane with flat stepping stones down its middle,
    /// grass to either side.
    public func pathTile(_ ctx: BuildContext, x0: Int, z0: Int, arms: UInt8) {
        let t = VoxelScale.tile, lo = 3, hi = 13, g = Self.soilTop
        for lz in 0 ..< t {
            for lx in 0 ..< t {
                let x = x0 + lx, z = z0 + lz
                guard x >= 0, z >= 0, x < ctx.sizeX, z < ctx.sizeZ, !ctx.inPlinth(x, z) else {
                    continue
                }

                ctx.reserved.insert(z * ctx.sizeX + x)
                ctx.vol.clearBox(x, 1, z, 1, 20, 1)
                Self.soil(ctx, x, z, g)
                let lane = PathTiles.inLane(lx, lz, arms: arms, lo: lo, hi: hi)
                let edge = lane && !PathTiles.inLane(lx, lz, arms: arms, lo: lo + 1, hi: hi - 1)
                var c: Int =
                    if !lane {
                        VoxelColor.jit(VoxelColor.pick(Self.greens, VoxelNoise.hash(x, 1, z, ctx.seed)), 0.06, VoxelNoise.hash(x, 2, z))
                    } else if edge {
                        VoxelColor.jit(0x5A4630, 0.08, VoxelNoise.hash(x, 3, z))
                    } else {
                        VoxelColor.jit(VoxelColor.pick([0x7A6040, 0x6A5236, 0x806844], VoxelNoise.hash(x >> 1, 4, z >> 1, ctx.seed)), 0.05, VoxelNoise.hash(x, 5, z))
                    }
                // Stepping stones: 4 × 4 slabs on a 6-voxel stride along the
                // lane's middle.
                let mid = lx >= 6 && lx < 10 && (lz < lo || lz >= hi || arms & 5 != 0) && (lz + 1) % 6 < 4
                    || lz >= 6 && lz < 10 && (lx < lo || lx >= hi || arms & 5 == 0) && (lx + 1) % 6 < 4
                if lane, mid {
                    c = VoxelColor.jit(0x8A978A, 0.06, VoxelNoise.hash(x >> 2, 6, z >> 2, ctx.seed))
                    ctx.vol.set(x, g, z, VoxelColor.shade(c, 0.85))
                    ctx.vol.set(x, g + 1, z, c)
                    continue
                }
                ctx.vol.set(x, g, z, c)
            }
        }
    }
}
