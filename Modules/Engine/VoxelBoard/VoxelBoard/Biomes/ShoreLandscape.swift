//
//  ShoreLandscape.swift
//  Copyright © 2026 Theseus.
//

import Foundation

private let FY = VoxelScale.floorY

/// Shipwreck Shore's climb ground (`docs/design/landscape-generator.md`), on
/// the levels' tile grid: sand beaches, raised dunes with palms and dune
/// fences, tide shallows (whole tiles of water, foam at the edge), and
/// stranded wreck decks with rails; a wreck, a boat and a bonfire as set
/// pieces; boardwalks for paths.
extension ShipwreckShore {
    enum Ground: Equatable {
        case beach
        case dunes
        case shallows
        case deck
    }

    static let sandTop = FY - 4
    static let deckTop = FY - 2
    static let waterTop = FY - 7
    static let drift = 0x8A6A48
    static let driftDark = 0x5E4630
    static let warm = 0xFFB347

    public func landscape(_ ctx: BuildContext, plan: LandscapePlan) {
        plan.partition(size: 10, minimum: 3, seed: ctx.seed &+ 5)
        let kinds = LandscapeKit.kinds(plan, seed: ctx.seed &+ 2, first: [.beach, .shallows, .deck], mix: [(.beach, 35), (.dunes, 30), (.shallows, 20), (.deck, 15)], fallback: Ground.beach)
        var occupied = Set<Int>()
        Self.ground(ctx, plan: plan, kinds: kinds)
        Self.rails(ctx, plan: plan, kinds: kinds, occupied: &occupied)
        Self.setPieces(ctx, plan: plan, kinds: kinds, occupied: &occupied)
        Self.dress(ctx, plan: plan, kinds: kinds, occupied: occupied)
    }

    /// The kind of ground at a cell (nil: not landscape); plain beach where
    /// frames meet.
    static func kind(_ plan: LandscapePlan, _ kinds: [Ground], _ cell: Int?) -> Ground? {
        guard let cell, plan.use[cell].isGround, plan.region[cell] >= 0 else {
            return nil
        }

        return plan.seam[cell] ? .beach : kinds[plan.region[cell]]
    }

    // MARK: Ground

    static func ground(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground]) {
        let sx = ctx.sizeX, sz = ctx.sizeZ
        var water = [Bool](repeating: false, count: sx * sz)
        var deck = [Bool](repeating: false, count: sx * sz)
        var dune = [Bool](repeating: false, count: sx * sz)
        for z in 0 ..< sz {
            for x in 0 ..< sx {
                let cell = plan.cellAt(x, z)
                guard let cell, plan.use[cell] == .free else {
                    continue
                }

                let k = kind(plan, kinds, cell)
                water[z * sx + x] = k == .shallows
                deck[z * sx + x] = k == .deck
                dune[z * sx + x] = k == .dunes
            }
        }
        let depth = LandscapeKit.distances(water, sx, sz)
        let shore = LandscapeKit.distances(water.map { !$0 }, sx, sz)
        let hull = LandscapeKit.distances(deck, sx, sz)
        let crest = LandscapeKit.distances(dune, sx, sz)

        for z in 0 ..< sz {
            for x in 0 ..< sx {
                let i = z * sx + x
                guard let k = kind(plan, kinds, plan.cellAt(x, z)), !ctx.reserved.contains(i) else {
                    continue
                }

                ctx.vol.clearBox(x, 1, z, 1, 20, 1)
                switch k {
                case .shallows where water[i]: shallowsColumn(ctx, x, z, Double(depth[i]))
                case .deck where deck[i]: deckColumn(ctx, x, z, Double(hull[i]))
                case .dunes where dune[i]: duneColumn(ctx, x, z, Double(crest[i]))
                default: beachColumn(ctx, x, z, wet: Double(shore[i]))
                }
            }
        }
    }

    static func beachColumn(_ ctx: BuildContext, _ x: Int, _ z: Int, wet: Double) {
        let top = sandTop + (VoxelNoise.fbm(x, z, 7, ctx.seed + 1) > 0.7 ? 1 : 0)
        ctx.fill(x, z, 0, top - 1, 0xC8AE78)
        let tint = LandscapeKit.tileTint(x, z)
        var c: Int
        if wet < 5 {
            c = VoxelColor.jit(wet < 2 ? 0xA88C5C : 0xB89C6A, 0.04, VoxelNoise.hash(x, 1, z))
            if wet < 1.5, VoxelNoise.hash(x, 2, z, ctx.seed) < 0.5 {
                c = 0xEAF2EE
            }
        } else {
            // Wind ripples.
            let ripple = sin((Double(z) + VoxelNoise.vnoise(x, z, 8, ctx.seed + 2) * 5) * 0.8) > 0.8
            c = VoxelColor.jit(VoxelColor.pick([0xE2CC98, 0xD9C28C, 0xE8D4A4], VoxelNoise.hash(x, 2, z, ctx.seed)), 0.03, VoxelNoise.hash(x, 4, z))
            if ripple {
                c = VoxelColor.shade(c, 0.96)
            }
            if VoxelNoise.hash(x, 5, z, ctx.seed) > 0.994 {
                c = VoxelColor.pick([0xF4E9E0, 0xE8A6A0, 0xF0C98A], VoxelNoise.hash(x, 6, z))
            }
        }
        ctx.vol.set(x, top, z, VoxelColor.shade(c, tint))
    }

    static func duneColumn(_ ctx: BuildContext, _ x: Int, _ z: Int, _ d: Double) {
        let swell = 1 + jsRound(VoxelNoise.vnoise(x, z, 10, ctx.seed + 3) * 3)
        let top = sandTop + min(swell, jsRound(d * 0.5))
        ctx.fill(x, z, 0, top - 1, 0xC8AE78)
        let c = VoxelColor.jit(0xE8D6A8, 0.03, VoxelNoise.hash(x, 4, z))
        ctx.vol.set(x, top, z, VoxelColor.shade(c, LandscapeKit.tileTint(x, z, dark: 0.97)))
        // Marram grass, swaying.
        if d > 2, VoxelNoise.vnoise(x, z, 4, ctx.seed + 9) > 0.62, VoxelNoise.hash(x, 7, z, ctx.seed) < 0.55 {
            let h = 1 + Int(VoxelNoise.hash(x, 8, z) * 3)
            for y in top + 1 ... top + h {
                ctx.vol.set(x, y, z, VoxelColor.jit(y == top + h ? 0xB8B060 : 0x8A9A4A, 0.1, VoxelNoise.hash(x, y, z)), channel: .sway)
            }
        }
    }

    static func shallowsColumn(_ ctx: BuildContext, _ x: Int, _ z: Int, _ d: Double) {
        // A lip of wet sand, then the bed shelves down under the water.
        let bed = d < 1.5 ? sandTop - 1 : max(waterTop - 4, sandTop - 2 - jsRound((d - 1.5) * 1.1))
        ctx.fill(x, z, 0, bed) { y in
            y == bed ? VoxelColor.jit(VoxelColor.mix(0xB89C6A, 0x6A7A6A, min(1, d / 10)), 0.05, VoxelNoise.hash(x, y, z)) : 0xA88C5C
        }
        if bed < waterTop {
            let w = BiomeKit.water(ctx, x, z, distance: d, palette: sea, foamAt: 3.5)
            ctx.vol.set(x, waterTop, z, w.color, channel: .ripple)
        }
    }

    static func deckColumn(_ ctx: BuildContext, _ x: Int, _ z: Int, _ d: Double) {
        ctx.fill(x, z, 0, sandTop, 0xC8AE78)
        if d < 2 {
            // The hull's side, tarred.
            for y in sandTop + 1 ... deckTop {
                ctx.vol.set(x, y, z, VoxelColor.jit(y == deckTop ? 0x6E5236 : 0x3E2E20, 0.06, VoxelNoise.hash(x, y, z)))
            }
            return
        }
        // A hole stove in.
        if VoxelNoise.vnoise(x, z, 4, ctx.seed + 11) > 0.86, VoxelNoise.hash(x / 3, 12, z / 3, ctx.seed) < 0.6 {
            ctx.vol.set(x, sandTop + 1, z, 0x4A3826)
            return
        }
        for y in sandTop + 1 ..< deckTop {
            ctx.vol.set(x, y, z, 0x3E2E20)
        }
        // Planks along x, 3 wide, butts staggered.
        let row = z / 3, butt = (x + (row % 4) * 5) % 14 == 0
        let plank = VoxelColor.jit(0xA07A50, 0.08, VoxelNoise.hash((x + (row % 4) * 5) / 14, row, 3, ctx.seed))
        let c = z % 3 == 0 || butt ? VoxelColor.shade(plank, 0.7) : VoxelColor.jit(plank, 0.03, VoxelNoise.hash(x, 9, z))
        ctx.vol.set(x, deckTop, z, VoxelColor.shade(c, LandscapeKit.tileTint(x, z, dark: 0.95)))
    }

    // MARK: Rails and fences (wave function collapse)

    /// Ship's rails round decks, dune fences along dunes: on the tile lines,
    /// grown round the boardwalks.
    static func rails(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground], occupied: inout Set<Int>) {
        let cell = LandscapePlan.cell
        let walls = TileStructure.walls(plan: plan, seed: ctx.seed &+ 43) { i, side in
            let step = PathRouter.steps[side]
            guard let n = plan.index(i % plan.columns + step.x, i / plan.columns + step.y) else {
                return false
            }

            let both = [i, n].map { kind(plan, kinds, $0) }
            return ![i, n].contains { plan.low[$0] } && !both.contains(.shallows) && (both.contains(.deck) || both.contains(.dunes))
        } weight: { walls, path in
            let n = walls.nonzeroBitCount
            if path {
                return [4, 1.5, 0.8, 0.1, 0][n]
            }
            return [7, 1.3, 0.9, 0.2, 0.02][n]
        }
        for (i, w) in walls.enumerated() where w != 0 {
            occupied.insert(i)
        }

        LandscapeKit.wallEdges(plan, walls) { c, r, horizontal in
            let i = r * plan.columns + c
            let step = horizontal ? SIMD2(0, 1) : SIMD2(1, 0)
            let other = plan.index(c + step.x, r + step.y)
            let rail = kind(plan, kinds, i) == .deck || kind(plan, kinds, other) == .deck
            let vx = horizontal ? c * cell : (c + 1) * cell, vz = horizontal ? (r + 1) * cell : r * cell
            for a in 0 ..< cell {
                for k in -1 ..< 1 {
                    let x = horizontal ? vx + a : vx + k, z = horizontal ? vz + k : vz + a
                    let base = max(ctx.vol.top(x, z), sandTop)
                    if rail {
                        // Posts, a bottom board and a top rail; gaps where
                        // it has rotted.
                        let post = (a + 2) % 5 == 0
                        let rotted = VoxelNoise.vnoise(x, z, 4, ctx.seed + 15) > 0.7
                        for y in base + 1 ... base + 5 where post || y <= base + 1 || (y == base + 5 && !rotted) {
                            ctx.vol.set(x, y, z, VoxelColor.jit(y == base + 5 ? drift : driftDark, 0.08, VoxelNoise.hash(x, y, z)))
                        }
                    } else {
                        // Leaning posts strung with rope.
                        let post = a % 4 == 1
                        let gone = VoxelNoise.hash(x / 4, 1, z / 4, ctx.seed) < 0.2
                        guard !gone else {
                            continue
                        }

                        for y in base + 1 ... base + 4 where post || (y == base + 3 && k == 0) {
                            ctx.vol.set(x, y, z, post ? VoxelColor.jit(0x9A8E78, 0.08, VoxelNoise.hash(x, y, z)) : 0xC8B890)
                        }
                    }
                }
            }
        }
    }

    // MARK: Set pieces

    static func setPieces(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground], occupied: inout Set<Int>) {
        let cell = LandscapePlan.cell
        let beaches = plan.regions.indices.filter { kinds[$0] == .beach }.sorted { plan.regions[$0].count > plan.regions[$1].count }
        func take(_ col: Int, _ row: Int, _ w: Int, _ d: Int) {
            for r in row ..< row + d {
                for c in col ..< col + w {
                    if let i = plan.index(c, r) {
                        occupied.insert(i)
                    }
                }
            }
        }
        let wishes: [(w: Int, d: Int, tall: Bool, build: (BuildContext, Int, Int, Int) -> Void)] = [
            (3, 2, true, wreck),
            (2, 1, false, rowboat),
            (1, 1, false, bonfire),
        ]
        var used = Set<Int>()
        for k in beaches {
            for (n, wish) in wishes.enumerated() where !used.contains(n) {
                if let at = LandscapeKit.spot(plan, region: k, w: wish.w, d: wish.d, tall: wish.tall, occupied: occupied) {
                    wish.build(ctx, at.col * cell, at.row * cell, ctx.seed &+ k)
                    take(at.col, at.row, wish.w, wish.d)
                    used.insert(n)
                    break
                }
            }
        }
        // A mast standing out of the biggest shallows.
        if let k = plan.regions.indices.filter({ kinds[$0] == .shallows }).max(by: { plan.regions[$0].count < plan.regions[$1].count }),
           let at = LandscapeKit.spot(plan, region: k, w: 1, d: 1, tall: true, occupied: occupied)
        {
            Props.mast(&ctx.vol, at.col * cell + cell / 2, at.row * cell + cell / 2, waterTop - 2)
            take(at.col, at.row, 1, 1)
        }
    }

    /// A wrecked hull's ribs, its mast down beside it, cargo spilled, a
    /// lantern (48 × 32 voxels).
    static func wreck(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        let g = sandTop
        // A trench of dark wet sand under the hull.
        for z in z0 + 4 ..< z0 + 28 {
            for x in x0 + 6 ..< x0 + 30 where VoxelNoise.hash(x, 3, z, seed) < 0.8 {
                ctx.vol.set(x, g, z, VoxelColor.jit(0xA88C5C, 0.05, VoxelNoise.hash(x, 4, z)))
            }
        }
        Props.hullRibs(&ctx.vol, x0 + 18, z0 + 6, g - 1, n: 7, seed: seed, col: 0x6E5236)
        Props.mast(&ctx.vol, x0 + 38, z0 + 10, g)
        Props.crate(&ctx.vol, x0 + 34, z0 + 20, g, s: 7)
        Props.crate(&ctx.vol, x0 + 41, z0 + 23, g, s: 5, col: 0xB07A3A)
        Props.barrel(&ctx.vol, x0 + 4, z0 + 26, g)
        Props.barrel(&ctx.vol, x0 + 9, z0 + 28, g, h: 5)
        Props.anchor(&ctx.vol, x0 + 44, z0 + 4, g)
        // A lantern hung on a post.
        let lx = x0 + 32, lz = z0 + 28
        ctx.vol.box(lx, g + 1, lz, 2, 10, 2, driftDark)
        Props.lanternHead(&ctx.vol, lx - 1, g + 7, lz - 2, 4, frame: 0x2E2A26, glow: warm)
        ctx.addLight(x: Double(lx), y: Double(g + 9), z: Double(lz), color: warm, intensity: 24, distance: 70)
    }

    /// A beached rowboat with its oar, nets drying (32 × 16 voxels).
    static func rowboat(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        Props.boat(&ctx.vol, x0 + 12, z0 + 8, sandTop, L: 9, W: 4, broken: VoxelNoise.hash(seed, 1, 2) < 0.5, oar: true)
        Props.netPost(&ctx.vol, x0 + 27, z0 + 6, sandTop)
    }

    /// A ring of stones round a driftwood fire (16 × 16 voxels).
    static func bonfire(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        let cx = x0 + 8, cz = z0 + 8, g = sandTop
        Props.disc(5) { dx, dz, d in
            if d > 3.6 {
                ctx.vol.set(cx + dx, g + 1, cz + dz, VoxelColor.jit(0x6A665E, 0.1, VoxelNoise.hash(dx, 3, dz)))
            } else {
                ctx.vol.set(cx + dx, g, cz + dz, 0x3A3028)
            }
        }
        for k in -2 ... 2 {
            ctx.vol.set(cx + k, g + 1, cz + k, drift)
            ctx.vol.set(cx + k, g + 1, cz - k, driftDark)
        }
        ctx.vol.set(cx, g + 2, cz, 0xFFD27A, .bright, channel: .flicker)
        ctx.vol.set(cx, g + 3, cz, 0xFF8A2A, .bright, channel: .flicker)
        ctx.vol.set(cx + 1, g + 2, cz, 0xFF8A2A, .bright, channel: .flicker)
        ctx.addLight(x: Double(cx), y: Double(g + 6), z: Double(cz), color: warm, intensity: 30, distance: 80)
        Props.log(&ctx.vol, cx, cz + 6, g, L: 8)
    }

    // MARK: Dressing

    static func dress(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground], occupied: Set<Int>) {
        let cell = LandscapePlan.cell
        for i in plan.use.indices where !occupied.contains(i) && plan.use[i] == .free {
            guard let k = kind(plan, kinds, i) else {
                continue
            }

            let col = i % plan.columns, row = i / plan.columns
            let h = VoxelNoise.hash(col, row, 23, ctx.seed)
            let x = col * cell + 4 + Int(VoxelNoise.hash(col, row, 24, ctx.seed) * 8)
            let z = row * cell + 4 + Int(VoxelNoise.hash(col, row, 25, ctx.seed) * 8)
            let g = ctx.ground(x, z)
            switch k {
            case .beach:
                if h < 0.12 {
                    Props.shells(&ctx.vol, x, z, g)
                } else if h < 0.2 {
                    Props.log(&ctx.vol, x, z, g, L: 7 + Int(h * 30))
                } else if h < 0.27 {
                    Props.boulder(&ctx.vol, x, z, g, R: 2.6, col: 0x8A8478, seed: i)
                }

            case .dunes:
                if h < 0.4, !plan.low[i] {
                    Props.palm(&ctx.vol, x, z, g, h: 12 + Int(h * 10), seed: i, lean: [h < 0.2 ? 1 : -1, -0.6])
                } else if h < 0.55 {
                    Props.reeds(&ctx.vol, x, z, g, seed: i, n: 7, R: 3, col: 0x9AA04A)
                }

            case .shallows:
                if h < 0.22, g <= waterTop {
                    Props.boulder(&ctx.vol, x, z, waterTop - 2, R: 3, col: 0x6A665E, top: 0x8A8478, seed: i)
                }

            case .deck:
                if h < 0.2 {
                    Props.barrel(&ctx.vol, x, z, g)
                } else if h < 0.34 {
                    Props.crate(&ctx.vol, x - 3, z - 3, g, s: 6)
                }
            }
        }
    }

    // MARK: Paths

    /// A boardwalk across the sand: a 10-voxel lane of planks laid across
    /// the way it runs, darker beams along its sides.
    public func pathTile(_ ctx: BuildContext, x0: Int, z0: Int, arms: UInt8) {
        let t = VoxelScale.tile, lo = 3, hi = 13, sand = Self.sandTop, walk = sand + 1
        for lz in 0 ..< t {
            for lx in 0 ..< t {
                let x = x0 + lx, z = z0 + lz
                guard x >= 0, z >= 0, x < ctx.sizeX, z < ctx.sizeZ, !ctx.inPlinth(x, z) else {
                    continue
                }

                ctx.reserved.insert(z * ctx.sizeX + x)
                ctx.vol.clearBox(x, sand - 2, z, 1, 14, 1)
                ctx.fill(x, z, 0, sand, 0xC8AE78)
                ctx.vol.set(x, sand, z, VoxelColor.jit(VoxelColor.pick([0xE2CC98, 0xD9C28C], VoxelNoise.hash(x, 2, z, ctx.seed)), 0.03, VoxelNoise.hash(x, 4, z)))
                guard PathTiles.inLane(lx, lz, arms: arms, lo: lo, hi: hi) else {
                    continue
                }

                let beam = [(lx - 1, lz), (lx + 1, lz), (lx, lz - 1), (lx, lz + 1)].contains {
                    $0.0 >= 0 && $0.1 >= 0 && $0.0 < t && $0.1 < t && !PathTiles.inLane($0.0, $0.1, arms: arms, lo: lo, hi: hi)
                }
                // Planks cross the way: north-south runs have planks along x.
                let northSouth = (lx >= lo && lx < hi && (lz < lo || lz >= hi)) || (lx >= lo && lx < hi && lz >= lo && lz < hi && arms & 5 != 0)
                let across = northSouth ? z : x
                let plank = VoxelColor.jit(0xB08A5C, 0.08, VoxelNoise.hash(across / 2, 5, northSouth ? x0 : z0, ctx.seed))
                let c = beam ? 0x6E5236 : across % 2 == 0 ? VoxelColor.shade(plank, 0.82) : plank
                ctx.vol.set(x, walk, z, VoxelColor.jit(c, 0.03, VoxelNoise.hash(x, 6, z)))
            }
        }
    }
}
