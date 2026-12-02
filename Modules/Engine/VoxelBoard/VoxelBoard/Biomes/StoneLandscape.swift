//
//  StoneLandscape.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// The Stone Labyrinth's climb ground (`docs/design/landscape-generator.md`):
/// raised halls of ruined walls on the tile lines, like the levels' own
/// (laid out by wave function collapse), paved courts holding set pieces (a
/// statue shrine, a fountain, a mosaic, a colonnade), rubble fields and the
/// odd small chasm; warm braziers and torches light them. Everything sits
/// on the levels' tile grid.
extension StoneLabyrinth {
    enum Ground: Equatable {
        case hall
        case court
        case chasm
        case rubble
    }

    /// Heights (top voxel) of each kind of ground.
    static let baseTop = FY - 5
    static let hallTop = FY - 2

    static let warm = 0xFFA347
    static let wallStone = 0x968D7A
    static let capStone = 0xC9C0A9
    static let moss = 0x5E7A3A

    public func landscape(_ ctx: BuildContext, plan: LandscapePlan) {
        plan.partition(size: 10, minimum: 3, seed: ctx.seed)
        let kinds = Self.kinds(plan, seed: ctx.seed)
        var occupied = Set<Int>()

        Self.ground(ctx, plan: plan, kinds: kinds)
        Self.walls(ctx, plan: plan, kinds: kinds, occupied: &occupied)
        Self.setPieces(ctx, plan: plan, kinds: kinds, occupied: &occupied)
        Self.dress(ctx, plan: plan, kinds: kinds, occupied: occupied)
    }

    // MARK: Regions

    /// A kind for every region: the biggest is a court (room for set
    /// pieces), the next a hall, the rest a weighted mix, mostly halls; at
    /// most one small region is a chasm, so the ground stays full.
    static func kinds(_ plan: LandscapePlan, seed: Int) -> [Ground] {
        var kinds = [Ground](repeating: .hall, count: plan.regions.count)
        let order = plan.regions.indices.sorted { (plan.regions[$0].count, -$0) > (plan.regions[$1].count, -$1) }
        var random = VoxelRandom(seed: seed &* 3 &+ 11)
        var chasms = 0
        for (rank, k) in order.enumerated() {
            let roll = random.next()
            kinds[k] =
                switch rank {
                case 0: .court
                case 1: .hall
                default: roll < 0.5 ? .hall : roll < 0.75 ? .court : roll < 0.92 ? .rubble : .chasm
                }
            if kinds[k] == .chasm {
                chasms += 1
                if chasms > 1 || plan.regions[k].count > 8 {
                    kinds[k] = .hall
                }
            }
        }
        return kinds
    }

    /// The kind of ground at a cell (nil: not landscape).
    static func kind(_ plan: LandscapePlan, _ kinds: [Ground], _ cell: Int?) -> Ground? {
        guard let cell, plan.use[cell].isGround, plan.region[cell] >= 0 else {
            return nil
        }

        return kinds[plan.region[cell]]
    }

    /// Free ground of `kind` at a cell: room for structure.
    static func open(_ plan: LandscapePlan, _ kinds: [Ground], _ cell: Int?, _ kind: Ground? = nil) -> Bool {
        guard let cell, plan.use[cell] == .free, let k = Self.kind(plan, kinds, cell) else {
            return false
        }

        return kind == nil || k == kind
    }

    // MARK: Ground

    static func ground(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground]) {
        let sx = ctx.sizeX, sz = ctx.sizeZ
        // Chasm voxels: the chasm's cells, their border wandering a little.
        var chasm = [Bool](repeating: false, count: sx * sz)
        for z in 0 ..< sz {
            for x in 0 ..< sx {
                guard kind(plan, kinds, plan.cellAt(x, z)) != nil else {
                    continue
                }

                let jx = Int((VoxelNoise.vnoise(x, z, 9, ctx.seed + 21) - 0.5) * 10)
                let jz = Int((VoxelNoise.vnoise(x, z, 9, ctx.seed + 22) - 0.5) * 10)
                chasm[z * sx + x] = kind(plan, kinds, plan.cellAt(x + jx, z + jz)) == .chasm && open(plan, kinds, plan.cellAt(x, z))
            }
        }
        let depth = distances(chasm, sx, sz)

        for z in 0 ..< sz {
            for x in 0 ..< sx {
                guard let k = kind(plan, kinds, plan.cellAt(x, z)), !ctx.reserved.contains(z * sx + x) else {
                    continue
                }

                if chasm[z * sx + x] {
                    chasmColumn(ctx, x, z, Double(depth[z * sx + x]))
                    continue
                }
                switch k {
                case .hall: hallColumn(ctx, plan, kinds, x, z)
                case .court: courtColumn(ctx, plan, kinds, x, z)
                case .rubble: rubbleColumn(ctx, x, z)
                case .chasm: rubbleColumn(ctx, x, z)
                }
            }
        }

        // A faint cool glow at the bottom of each chasm.
        for (k, cells) in plan.regions.enumerated() where kinds[k] == .chasm && cells.count > 8 {
            let c = cells[cells.count / 2], cell = LandscapePlan.cell
            ctx.addLight(x: Double((c % plan.columns) * cell + cell / 2), y: 3, z: Double((c / plan.columns) * cell + cell / 2), color: 0x3FC9C9, intensity: 16, distance: 90)
        }
    }

    /// Voxel distance (chamfer, 1 and 1.4) from each true cell to the
    /// nearest false one.
    static func distances(_ mask: [Bool], _ sx: Int, _ sz: Int) -> [Float] {
        var d = mask.map { $0 ? Float(1E6) : 0 }
        for z in 0 ..< sz {
            for x in 0 ..< sx where mask[z * sx + x] {
                var v = d[z * sx + x]
                if x > 0 {
                    v = min(v, d[z * sx + x - 1] + 1)
                }
                if z > 0 {
                    v = min(v, d[(z - 1) * sx + x] + 1)
                }
                if x > 0, z > 0 {
                    v = min(v, d[(z - 1) * sx + x - 1] + 1.4)
                }
                if x < sx - 1, z > 0 {
                    v = min(v, d[(z - 1) * sx + x + 1] + 1.4)
                }
                d[z * sx + x] = v
            }
        }
        for z in stride(from: sz - 1, through: 0, by: -1) {
            for x in stride(from: sx - 1, through: 0, by: -1) where mask[z * sx + x] {
                var v = d[z * sx + x]
                if x < sx - 1 {
                    v = min(v, d[z * sx + x + 1] + 1)
                }
                if z < sz - 1 {
                    v = min(v, d[(z + 1) * sx + x] + 1)
                }
                if x < sx - 1, z < sz - 1 {
                    v = min(v, d[(z + 1) * sx + x + 1] + 1.4)
                }
                if x > 0, z < sz - 1 {
                    v = min(v, d[(z + 1) * sx + x - 1] + 1.4)
                }
                d[z * sx + x] = v
            }
        }
        return d
    }

    /// Cut stone: courses every 3 voxels, joints staggered every 6.
    static func block(_ color: Int, _ x: Int, _ y: Int, _ z: Int, seed: Int) -> Int {
        let course = y / 3
        let joint = (x + z + (course % 2) * 3) % 6 == 0
        var c = VoxelColor.jit(color, 0.07, VoxelNoise.hash(x / 6, course, z / 6, seed))
        if y % 3 == 0 || joint {
            c = VoxelColor.shade(c, 0.8)
        }
        return VoxelColor.jit(c, 0.03, VoxelNoise.hash(x, y, z, seed))
    }

    static func chasmColumn(_ ctx: BuildContext, _ x: Int, _ z: Int, _ d: Double) {
        let n = VoxelNoise.vnoise(x, z, 3, ctx.seed + 7)
        let top: Int =
            if d < 1.5 {
                baseTop
            } else if d < 8 {
                max(1, baseTop - jsRound((d - 1.5) * 1.3 + n * 2))
            } else {
                0
            }
        ctx.vol.clearBox(x, top + 1, z, 1, baseTop + 4 - top, 1)
        ctx.fill(x, z, 0, top) { y in
            if top == 0 {
                // The bottom: near black, a few voxels glowing like mist.
                return VoxelNoise.hash(x / 2, 1, z / 2, ctx.seed) > 0.994 ? 0x2E8C8C : VoxelColor.mix(0x0A0B0D, 0x10302F, VoxelNoise.vnoise(x, z, 14, ctx.seed + 5) * 0.8)
            }
            let lit = 0.18 + 0.82 * Foundation.pow(Double(y) / Double(baseTop), 1.6)
            return VoxelColor.shade(block(0x6D685F, x, y, z, seed: ctx.seed), lit)
        }
        if top == 0, VoxelNoise.hash(x / 2, 1, z / 2, ctx.seed) > 0.994 {
            ctx.vol.set(x, 0, z, 0x3FB8B8, .soft)
        }
    }

    static func hallColumn(_ ctx: BuildContext, _ plan: LandscapePlan, _ kinds: [Ground], _ x: Int, _ z: Int) {
        // An edge where any neighbor is lower ground.
        var edge = false
        for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] where kind(plan, kinds, plan.cellAt(x + dx, z + dz)) != .hall {
            edge = true
        }
        let top = hallTop
        ctx.fill(x, z, 0, top) { y in
            if y == top {
                if edge {
                    return VoxelNoise.hash(x, 4, z, ctx.seed) < 0.22 ? VoxelColor.jit(moss, 0.12, VoxelNoise.hash(x, 5, z)) : VoxelColor.jit(capStone, 0.05, VoxelNoise.hash(x, y, z))
                }
                // The levels' checker, a shade darker and worn: one slab
                // per tile, grout on the tile lines.
                let (c, r) = (x / VoxelScale.tile, z / VoxelScale.tile)
                let slab = VoxelColor.shade((c + r) % 2 == 0 ? ctx.palette.floorA : ctx.palette.floorB, 0.8 + (VoxelNoise.hash(c, r, 2, ctx.seed) - 0.5) * 0.08)
                let blot = VoxelNoise.vnoise(x, z, 5, ctx.seed + 3) * 0.1 - 0.05
                var color = VoxelColor.jit(VoxelColor.shade(slab, 1 + blot), 0.035, VoxelNoise.hash(x, 3, z))
                if x % VoxelScale.tile == 0 || z % VoxelScale.tile == 0 {
                    color = VoxelColor.shade(color, 0.84)
                } else if VoxelNoise.vnoise(x, z, 4, ctx.seed + 19) > 0.8 {
                    color = VoxelColor.jit(moss, 0.14, VoxelNoise.hash(x, 6, z))
                }
                return color
            }
            return block(0x7F786B, x, y, z, seed: ctx.seed)
        }
    }

    static func courtColumn(_ ctx: BuildContext, _ plan: LandscapePlan, _ kinds: [Ground], _ x: Int, _ z: Int) {
        var border = false
        for (dx, dz) in [(4, 0), (-4, 0), (0, 4), (0, -4)] where kind(plan, kinds, plan.cellAt(x + dx, z + dz)) != .court {
            border = true
        }
        let top = baseTop
        ctx.vol.clearBox(x, top + 1, z, 1, 4, 1)
        ctx.fill(x, z, 0, top) { y in
            guard y == top else {
                return 0x4F4A42
            }

            if border {
                return VoxelColor.jit(0x6B655A, 0.05, VoxelNoise.hash(x, 6, z))
            }
            // Paving, warm and lighter than the labyrinth: four slabs per
            // tile, deep grout on the tile lines.
            let stone = VoxelColor.pick([0x9C9383, 0x948B7B, 0xA39A89], VoxelNoise.hash(x / 8, z / 8, 1, ctx.seed))
            let shade = x % VoxelScale.tile == 0 || z % VoxelScale.tile == 0 ? 0.8 : x % 8 == 0 || z % 8 == 0 ? 0.92 : 1
            return VoxelColor.jit(VoxelColor.shade(stone, shade), 0.05, VoxelNoise.hash(x, 7, z))
        }
    }

    static func rubbleColumn(_ ctx: BuildContext, _ x: Int, _ z: Int) {
        let n = VoxelNoise.fbm(x, z, 7, ctx.seed + 31)
        let top = baseTop - 1 + jsRound(n * 2.4)
        ctx.vol.clearBox(x, top + 1, z, 1, 5, 1)
        ctx.fill(x, z, 0, top) { y in
            guard y == top else {
                return 0x45413A
            }

            let h = VoxelNoise.hash(x, 8, z, ctx.seed)
            if VoxelNoise.vnoise(x, z, 5, ctx.seed + 3) > 0.62 {
                return VoxelColor.jit(h < 0.5 ? moss : 0x4F6B32, 0.12, h)
            }
            return VoxelColor.jit(h < 0.3 ? 0x4A4338 : 0x5F5A52, 0.1, h)
        }
    }

    // MARK: Walls (wave function collapse)

    /// Wall stone: the levels' brick (2-high courses of 4-wide bricks),
    /// weathered darker.
    static func wallColor(_ ctx: BuildContext, _ x: Int, _ y: Int, _ z: Int, along: Int, top: Bool) -> Int {
        if top {
            return VoxelNoise.vnoise(x, z, 3, ctx.seed + 29) > 0.78 ? VoxelColor.jit(moss, 0.12, VoxelNoise.hash(x, 1, z)) : VoxelColor.jit(VoxelColor.shade(ctx.palette.cap, 0.86), 0.04, VoxelNoise.hash(x, y, z))
        }
        let course = y / 2, brick = (along + (course % 2) * 2) / 4
        var c = VoxelColor.jit(VoxelColor.shade(ctx.palette.wall, 0.74), 0.08, VoxelNoise.hash(brick, course, x + z, ctx.seed))
        if y % 2 == 0 {
            c = VoxelColor.shade(c, 0.9)
        }
        // Grime toward the foot.
        c = VoxelColor.shade(c, 0.82 + 0.18 * min(1, Double(y - baseTop) / 8))
        return VoxelColor.jit(c, 0.025, VoxelNoise.hash(x, y, z))
    }

    /// Ruined walls on the tile lines (``TileStructure``): along edges with
    /// a hall on one side, never across a path; paths through halls become
    /// walled lanes.
    static func walls(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground], occupied: inout Set<Int>) {
        let cell = LandscapePlan.cell
        let walls = TileStructure.walls(plan: plan, seed: ctx.seed &+ 41) { i, side in
            let step = PathRouter.steps[side]
            guard let n = plan.index(i % plan.columns + step.x, i / plan.columns + step.y) else {
                return false
            }

            let both = [i, n]
            return both.allSatisfy { !plan.low[$0] && kind(plan, kinds, $0) != .chasm } && both.contains { kind(plan, kinds, $0) == .hall }
        } weight: { walls, path in
            let n = walls.nonzeroBitCount
            if path {
                return [3, 1.6, 0.9, 0.2, 0][n]
            }
            let corner = n == 2 && walls != 5 && walls != 10
            return [10, 1.4, corner ? 0.9 : 0.8, 0.2, 0.02][n]
        }

        // Posts where walls end, turn or meet (a straight run goes through
        // its corners); runs between them.
        var joins: [SIMD2<Int>: UInt8] = [:]
        for (i, w) in walls.enumerated() where w != 0 {
            let c = i % plan.columns, r = i / plan.columns
            if w & 2 != 0 {
                joins[SIMD2(c + 1, r), default: 0] |= 4
                joins[SIMD2(c + 1, r + 1), default: 0] |= 1
            }
            if w & 4 != 0 {
                joins[SIMD2(c, r + 1), default: 0] |= 2
                joins[SIMD2(c + 1, r + 1), default: 0] |= 8
            }
            occupied.insert(i)
        }
        let posts = joins.filter { $0.value != 5 && $0.value != 10 }.keys
        for p in posts.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            let vx = p.x * cell, vz = p.y * cell
            let postTop = baseTop + 10 + Int(VoxelNoise.hash(p.x, p.y, 9, ctx.seed) * 6)
            for z in vz - 3 ..< vz + 3 {
                for x in vx - 3 ..< vx + 3 {
                    for y in baseTop + 1 ... postTop {
                        ctx.vol.set(x, y, z, wallColor(ctx, x, y, z, along: x + z, top: y == postTop))
                    }
                }
            }
        }

        var torches = 0
        for (i, w) in walls.enumerated() where w & 6 != 0 {
            let c = i % plan.columns, r = i / plan.columns
            // Each cell draws its east and south edges.
            for side in [1, 2] where w & (1 << UInt8(side)) != 0 {
                let horizontal = side == 2
                let vx = horizontal ? c * cell : (c + 1) * cell, vz = horizontal ? (r + 1) * cell : r * cell
                let height = 7 + Int(VoxelNoise.hash(c * 2 + side, r, 11, ctx.seed) * 6)
                let arch = horizontal && height >= 10 && VoxelNoise.hash(c, r, 5, ctx.seed) < 0.25
                for a in 0 ..< cell {
                    for k in -2 ..< 2 {
                        let x = horizontal ? vx + a : vx + k, z = horizontal ? vz + k : vz + a
                        let crumble = jsRound(VoxelNoise.fbm(x, z, 6, ctx.seed + 13) * 6) - 2
                        let top = baseTop + max(2, height - max(0, crumble))
                        for y in baseTop + 1 ... top {
                            let m = Double(a) - Double(cell - 1) / 2
                            if arch, y <= hallTop + 5 + (abs(m) < 1.5 ? 1 : 0), abs(m) < 3 {
                                continue
                            }

                            var color = wallColor(ctx, x, y, z, along: a, top: y == top)
                            if horizontal, k == 1, y < top, VoxelNoise.vnoise(x, y * 3, 4, ctx.seed + 17) > 0.8 {
                                // Ivy down the south face.
                                color = VoxelColor.jit(0x4C6E2E, 0.14, VoxelNoise.hash(x, y, z))
                            }
                            ctx.vol.set(x, y, z, color)
                        }
                    }
                }
                // A torch on some south faces.
                if horizontal, !arch, VoxelNoise.hash(c, r, 7, ctx.seed) < 0.3, torches < 14 {
                    torches += 1
                    let x = vx + cell / 2, z = vz + 2, y = hallTop + 5
                    ctx.vol.set(x, y, z, 0x3A2A1E)
                    ctx.vol.set(x, y + 1, z, 0x3A2A1E)
                    ctx.vol.set(x, y + 2, z, 0xFFD27A, .bright, channel: .flicker)
                    ctx.vol.set(x, y + 3, z, 0xFF8A2A, .bright, channel: .flicker)
                    ctx.addLight(x: Double(x), y: Double(y + 3), z: Double(z + 2), color: warm, intensity: 22, distance: 60)
                }
            }
        }
    }

    // MARK: Paths

    /// A flagstone road filling the tile: a 12-voxel lane of big warm slabs
    /// along the arms, edged dark where it doesn't continue, on cobbles.
    /// The whole tile is the path's, so the landscape keeps off it.
    public func pathTile(_ ctx: BuildContext, x0: Int, z0: Int, arms: UInt8) {
        let t = VoxelScale.tile, lo = 2, hi = 14, g = Self.baseTop
        let slab = VoxelColor.mix(palette.path ?? palette.floorB, palette.floorA, 0.3)
        for lz in 0 ..< t {
            for lx in 0 ..< t {
                let x = x0 + lx, z = z0 + lz
                guard x >= 0, z >= 0, x < ctx.sizeX, z < ctx.sizeZ, !ctx.inPlinth(x, z) else {
                    continue
                }

                ctx.reserved.insert(z * ctx.sizeX + x)
                ctx.vol.clearBox(x, g + 1, z, 1, 8, 1)
                let lane = PathTiles.inLane(lx, lz, arms: arms, lo: lo, hi: hi)
                let kerb = lane && [(lx - 1, lz), (lx + 1, lz), (lx, lz - 1), (lx, lz + 1)].contains {
                    $0.0 >= 0 && $0.1 >= 0 && $0.0 < t && $0.1 < t && !PathTiles.inLane($0.0, $0.1, arms: arms, lo: lo, hi: hi)
                }
                ctx.fill(x, z, 0, g) { y in
                    guard y == g else {
                        return 0x4A453D
                    }

                    if lane {
                        if kerb {
                            return VoxelColor.jit(VoxelColor.shade(slab, 0.62), 0.05, VoxelNoise.hash(x, 18, z))
                        }
                        // Slabs 6 voxels square, from the lane's edge.
                        let sx = (lx - lo + 12) / 6, sz = (lz - lo + 12) / 6
                        let joint = (lx - lo + 12) % 6 == 0 || (lz - lo + 12) % 6 == 0
                        let stone = VoxelColor.jit(slab, 0.07, VoxelNoise.hash(x0 / t * 4 + sx, z0 / t * 4 + sz, 13, ctx.seed))
                        return VoxelColor.jit(joint ? VoxelColor.shade(stone, 0.84) : stone, 0.03, VoxelNoise.hash(x, 14, z))
                    }
                    // Cobbles, a few weeds.
                    let h = VoxelNoise.hash(x >> 1, 15, z >> 1, ctx.seed)
                    if VoxelNoise.hash(x, 16, z, ctx.seed) < 0.05 {
                        return VoxelColor.jit(0x4F6B32, 0.15, h)
                    }
                    return VoxelColor.jit(h < 0.5 ? 0x5A554D : 0x4F4A42, 0.08, VoxelNoise.hash(x, 17, z))
                }
            }
        }
    }

    // MARK: Set pieces

    /// The cells of a `w` × `d` rectangle of region `k` nearest its middle,
    /// all free and unoccupied (and not low when `tall`).
    static func spot(_ plan: LandscapePlan, region k: Int, w: Int, d: Int, tall: Bool, occupied: Set<Int>) -> (col: Int, row: Int)? {
        let cells = plan.regions[k]
        let cx = Double(cells.reduce(0) { $0 + $1 % plan.columns }) / Double(cells.count)
        let cz = Double(cells.reduce(0) { $0 + $1 / plan.columns }) / Double(cells.count)
        var best: (Double, Int, Int)?
        for start in cells {
            let col = start % plan.columns, row = start / plan.columns
            var fits = true
            for r in row ..< row + d where fits {
                for c in col ..< col + w {
                    guard let i = plan.index(c, r), plan.region[i] == k, plan.use[i] == .free, !occupied.contains(i), !(tall && plan.low[i]) else {
                        fits = false
                        break
                    }
                }
            }
            if fits {
                let score = abs(Double(col) + Double(w) / 2 - cx) + abs(Double(row) + Double(d) / 2 - cz)
                if best == nil || score < best!.0 {
                    best = (score, col, row)
                }
            }
        }
        return best.map { ($0.1, $0.2) }
    }

    static func setPieces(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground], occupied: inout Set<Int>) {
        let courts = plan.regions.indices.filter { kinds[$0] == .court }.sorted { plan.regions[$0].count > plan.regions[$1].count }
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
        // Each court gets the first piece that fits, in this order of wish;
        // each piece once per map.
        let wishes: [(w: Int, d: Int, tall: Bool, build: (BuildContext, Int, Int, Int) -> Void)] = [
            (3, 2, true, shrine),
            (2, 2, true, fountain),
            (2, 2, false, medallion),
        ]
        var used = Set<Int>()
        for k in courts {
            for (n, wish) in wishes.enumerated() where !used.contains(n) {
                if let at = spot(plan, region: k, w: wish.w, d: wish.d, tall: wish.tall, occupied: occupied) {
                    wish.build(ctx, at.col * cell, at.row * cell, ctx.seed &+ k)
                    take(at.col, at.row, wish.w, wish.d)
                    used.insert(n)
                    break
                }
            }
            // A colonnade along the court's north edge.
            colonnade(ctx, plan: plan, region: k, occupied: &occupied)
        }
    }

    /// A statue in an alcove of a back wall, banners either side, braziers
    /// on a dais with steps (48 × 32 voxels).
    static func shrine(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        let g = baseTop, w = 48, d = 32
        let mid = x0 + w / 2
        // Dais and two steps down to the south.
        ctx.vol.box(x0 + 4, g + 1, z0 + 6, w - 8, 2, d - 12) { x, y, z in block(0xA89E88, x, y, z, seed: seed) }
        ctx.vol.box(x0 + 8, g + 1, z0 + d - 6, w - 16, 1, 3) { x, y, z in block(0x9C927D, x, y, z, seed: seed) }
        // The back wall, with a round-topped alcove.
        for z in z0 ..< z0 + 6 {
            for x in x0 + 2 ..< x0 + w - 2 {
                let top = g + 28 - (abs(x - mid) > 18 ? 6 : 0)
                for y in g + 1 ... top {
                    let dx = Double(x - mid) + 0.5
                    let alcove = z >= z0 + 2 && abs(dx) < 6.5 && y >= g + 3 && Double(y) < Double(g + 13) + (36 - min(36, dx * dx)).squareRoot()
                    if alcove {
                        if z == z0 + 2 {
                            ctx.vol.set(x, y, z, VoxelColor.jit(0x3E3A34, 0.05, VoxelNoise.hash(x, y, z)))
                        }
                        continue
                    }

                    let c = y == top ? VoxelColor.jit(capStone, 0.04, VoxelNoise.hash(x, y, z)) : block(0xB3A68C, x, y, z, seed: seed)
                    ctx.vol.set(x, y, z, c)
                }
            }
        }
        statue(ctx, mid, z0 + 4, g + 3)
        // Banners on the wall's face either side of the alcove.
        for bx in [mid - 13, mid + 12] {
            Props.banner(&ctx.vol, bx, z0 + 5, g + 2, h: 22, col: 0x8E2A26, trim: 0xD8A84A, emblem: 0xE8C060)
        }
        // Braziers at the dais' front corners.
        for bx in [x0 + 8, x0 + w - 9] {
            brazier(ctx, bx, z0 + d - 10, g + 2, seed: seed)
        }
        // Urns against the wall.
        Props.amphora(&ctx.vol, x0 + 6, z0 + 8, g + 2, col: 0xB8643A)
        Props.amphora(&ctx.vol, x0 + w - 7, z0 + 8, g + 2, col: 0xA8583A)
    }

    /// A robed figure on a plinth, about 18 voxels tall.
    static func statue(_ ctx: BuildContext, _ cx: Int, _ cz: Int, _ g: Int) {
        let marble = 0xD9D2C2
        func put(_ x: Int, _ y: Int, _ z: Int) {
            ctx.vol.set(x, y, z, VoxelColor.jit(marble, 0.04, VoxelNoise.hash(x, y, z)))
        }
        ctx.vol.box(cx - 3, g, cz - 2, 6, 2, 4, 0xA89E88)
        // Robe, narrowing upward.
        for y in 0 ..< 9 {
            let half = y < 4 ? 2 : 1
            for dx in -half ... half {
                for dz in -1 ... 0 {
                    put(cx + dx, g + 2 + y, cz + dz)
                }
            }
        }
        // Shoulders, arms, head and a crest.
        for dx in -2 ... 2 {
            put(cx + dx, g + 11, cz - 1)
            put(cx + dx, g + 11, cz)
        }
        for s in [-2, 2] {
            for y in 6 ..< 11 {
                put(cx + s, g + y, cz)
            }
        }
        for y in 12 ..< 15 {
            for dx in -1 ... 1 {
                for dz in -1 ... 0 {
                    put(cx + dx, g + y, cz + dz)
                }
            }
        }
        for dz in -2 ... 1 {
            put(cx, g + 15, cz + dz)
        }
    }

    /// A fire bowl on a short pedestal, with its light.
    static func brazier(_ ctx: BuildContext, _ cx: Int, _ cz: Int, _ g: Int, seed: Int) {
        ctx.vol.box(cx - 1, g, cz - 1, 3, 5, 3) { x, y, z in block(0x6E675B, x, y, z, seed: seed) }
        Props.fireBowl(&ctx.vol, cx, cz, g + 5, w: 6, seed: seed)
        ctx.addLight(x: Double(cx), y: Double(g + 9), z: Double(cz), color: warm, intensity: 32, distance: 84)
    }

    /// A square basin with a tiered spout (32 × 32 voxels).
    static func fountain(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        let g = baseTop, s = 28, bx = x0 + 2, bz = z0 + 2
        for z in bz ..< bz + s {
            for x in bx ..< bx + s {
                let rim = x < bx + 2 || x >= bx + s - 2 || z < bz + 2 || z >= bz + s - 2
                if rim {
                    for y in g + 1 ... g + 3 {
                        ctx.vol.set(x, y, z, y == g + 3 ? VoxelColor.jit(capStone, 0.04, VoxelNoise.hash(x, y, z)) : block(0xB3A68C, x, y, z, seed: seed))
                    }
                } else {
                    ctx.vol.set(x, g + 1, z, 0x3C4A4E)
                    ctx.vol.set(x, g + 2, z, VoxelColor.jit(0x3E8FB0, 0.06, VoxelNoise.hash(x, 2, z)), channel: .ripple)
                }
            }
        }
        let cx = bx + s / 2, cz = bz + s / 2
        Props.column(&ctx.vol, cx, cz, g + 2, w: 4, h: 8, col: 0xC9C0A9, seed: seed)
        Props.disc(4.6) { dx, dz, d in
            ctx.vol.set(cx + dx, g + 10, cz + dz, d > 3.6 ? capStone : VoxelColor.jit(0x5AA8C8, 0.05, VoxelNoise.hash(dx, dz, 3)), channel: d > 3.6 ? nil : .ripple)
        }
        Props.column(&ctx.vol, cx, cz, g + 10, w: 2, h: 4, col: 0xC9C0A9, seed: seed)
        ctx.vol.set(cx, g + 15, cz, 0x9AD8EE, channel: .ripple)
        // Corner posts with lamps of warm light.
        for (px, pz) in [(bx, bz), (bx + s - 2, bz), (bx, bz + s - 2), (bx + s - 2, bz + s - 2)] {
            ctx.vol.box(px, g + 4, pz, 2, 3, 2, capStone)
        }
        brazier(ctx, bx + 1, bz + 1, g + 4, seed: seed)
        brazier(ctx, bx + s - 2, bz + 1, g + 4, seed: seed &+ 1)
    }

    /// A compass medallion set into the paving (flat, 32 × 32 voxels).
    static func medallion(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        let cx = Double(x0) + 15.5, cz = Double(z0) + 15.5
        for z in z0 ..< z0 + 32 {
            for x in x0 ..< x0 + 32 {
                let dx = Double(x) - cx, dz = Double(z) - cz
                let r = (dx * dx + dz * dz).squareRoot()
                guard r < 15.5 else {
                    continue
                }

                let a = atan2(dz, dx)
                let star = 4 + 9 * Foundation.pow(abs(cos(a * 4)), 6) + 3 * Foundation.pow(abs(cos(a * 4 + .pi / 4)), 8)
                let c: Int =
                    if r > 14.2 {
                        0x5A544A
                    } else if r > 13 {
                        0xB89A5E
                    } else if r < 2.2 {
                        0xB89A5E
                    } else if r < star {
                        abs(cos(a * 4)) > 0.5 ? 0xC9B07A : 0x8E7448
                    } else {
                        (Int(r) + Int((a + .pi) * 4)) % 2 == 0 ? 0x6E675B : 0x7C7466
                    }
                ctx.vol.set(x, baseTop, z, VoxelColor.jit(c, 0.03, VoxelNoise.hash(x, 9, z, seed)))
            }
        }
    }

    /// Columns along a court's north edge, one per tile, some broken.
    static func colonnade(_ ctx: BuildContext, plan: LandscapePlan, region k: Int, occupied: inout Set<Int>) {
        let cell = LandscapePlan.cell
        var placed = 0
        for i in plan.regions[k] where placed < 5 {
            let col = i % plan.columns, row = i / plan.columns
            guard plan.use[i] == .free, !occupied.contains(i), !plan.low[i],
                  let north = plan.index(col, row - 1), plan.region[north] != k
            else {
                continue
            }

            let broken = VoxelNoise.hash(col, row, 4, ctx.seed) < 0.35
            Props.column(&ctx.vol, col * cell + cell / 2, row * cell + 4, baseTop, w: 5, h: broken ? 7 + col % 4 : 15, broken: broken, col: 0xC9C0A9, fluted: true, moss: true, seed: i)
            occupied.insert(i)
            placed += 1
        }
    }

    // MARK: Dressing

    static func dress(_ ctx: BuildContext, plan: LandscapePlan, kinds: [Ground], occupied: Set<Int>) {
        let cell = LandscapePlan.cell
        for i in plan.use.indices where !occupied.contains(i) && plan.use[i] == .free {
            guard let k = kind(plan, kinds, i) else {
                continue
            }

            let col = i % plan.columns, row = i / plan.columns
            let x = col * cell + cell / 2, z = row * cell + cell / 2
            let h = VoxelNoise.hash(col, row, 23, ctx.seed)
            switch k {
            case .rubble:
                if h < 0.3 {
                    Props.rubble(&ctx.vol, x, z, n: 5, R: 4, seed: i)
                } else if h < 0.4, !plan.low[i] {
                    Props.column(&ctx.vol, x, z, ctx.ground(x, z), w: 5, h: 5 + Int(h * 20), broken: true, col: 0xA9A08C, moss: true, seed: i)
                } else if h < 0.46 {
                    Props.drum(&ctx.vol, x - 5, z, ctx.ground(x, z), r: 2, len: 10, col: 0xA9A08C, moss: true, seed: i)
                }

            case .hall:
                // Rubble at the foot of walls.
                if h < 0.16 {
                    Props.rubble(&ctx.vol, x, z, n: 3, R: 3, max: 2, seed: i)
                }

            case .court:
                if h < 0.06, !plan.low[i] {
                    Props.urns(&ctx.vol, x, z, baseTop)
                } else if h < 0.14 {
                    // Weeds in the joints.
                    for k in 0 ..< 5 {
                        let wx = x - 3 + Int(VoxelNoise.hash(i, k, 1) * 7), wz = z - 3 + Int(VoxelNoise.hash(i, k, 2) * 7)
                        ctx.vol.set(wx, baseTop + 1, wz, VoxelColor.jit(0x4F6B32, 0.15, VoxelNoise.hash(wx, k, wz)))
                    }
                }

            case .chasm:
                break
            }
        }
    }
}
