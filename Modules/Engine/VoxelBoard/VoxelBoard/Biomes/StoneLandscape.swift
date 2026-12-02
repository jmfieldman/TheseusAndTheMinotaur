//
//  StoneLandscape.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// The Stone Labyrinth's climb ground (`docs/design/landscape-generator.md`,
/// tuned against the mockups with `make look`, `docs/design/look-scorecard.md`):
/// rectangular rooms on the levels' tile grid, each with one deliberate
/// theme (a torchlit hall, a shrine, an open court with a fountain or a
/// mosaic, a storeroom, a ruin), walled on the tile lines by wave function
/// collapse that may only build on room boundaries. Floors are mortared
/// blocks, walls thick brick with bright caps, and fire makes warm pools of
/// light against dark stone.
extension StoneLabyrinth {
    enum Room: Equatable {
        /// Walled, dark cobbles, torches on its walls.
        case hall
        /// Walled, a statue alcove with banners and braziers.
        case shrine
        /// Open, light paving, a fountain or a mosaic, columns.
        case court
        /// Walled, crates, urns and sacks against its walls.
        case store
        /// Broken walls, rubble, moss.
        case ruin
        /// Open, a room too small for anything: cobbles.
        case yard

        var walled: Bool {
            self == .hall || self == .shrine || self == .store || self == .ruin
        }
    }

    /// Heights (top voxel) of the ground.
    static let baseTop = FY - 5
    static let hallTop = FY - 5

    static let warm = 0xFFA347
    static let capStone = 0xC4BDAE
    static let moss = 0x5E7A3A
    static let mortar = 0x2C2D30

    public func landscape(_ ctx: BuildContext, plan: LandscapePlan) {
        plan.partitionRooms(maxSide: 6, minSide: 3, seed: ctx.seed)
        let rooms = Self.rooms(plan, seed: ctx.seed)
        var occupied = Set<Int>()
        var lights = 0
        let walls = Self.wallMasks(ctx, plan: plan, rooms: rooms)
        Self.ground(ctx, plan: plan, rooms: rooms, walls: walls)
        Self.walls(ctx, plan: plan, rooms: rooms, walls: walls, occupied: &occupied)
        Self.torches(ctx, plan: plan, rooms: rooms, walls: walls, lights: &lights)
        Self.setPieces(ctx, plan: plan, rooms: rooms, occupied: &occupied, lights: &lights)
        Self.dress(ctx, plan: plan, rooms: rooms, walls: walls, occupied: occupied)
    }

    // MARK: Rooms

    /// A theme per room. Big rooms first: courts and shrines (the set
    /// pieces) about one each per 16 rows, then halls, ruins, stores; tiny
    /// rooms are yards.
    static func rooms(_ plan: LandscapePlan, seed: Int) -> [Room] {
        var rooms = [Room](repeating: .yard, count: plan.regions.count)
        // Beside a board counts extra: set pieces frame the levels.
        func besideBoard(_ k: Int) -> Bool {
            plan.regions[k].contains { i in
                [(1, 0), (-1, 0), (0, 1), (0, -1)].contains { d in plan.index(i % plan.columns + d.0, i / plan.columns + d.1).map { plan.use[$0] == .board } ?? false }
            }
        }
        let weight = plan.regions.indices.map { plan.regions[$0].count + (besideBoard($0) ? 6 : 0) }
        let order = plan.regions.indices.sorted { (weight[$0], -$0) > (weight[$1], -$1) }
        let quota = min(2, max(1, plan.rows / 18))
        var courts = 0, shrines = 0
        var random = VoxelRandom(seed: seed &* 3 &+ 11)
        for k in order {
            let cells = plan.regions[k].count, rect = plan.rects[k]
            let roll = random.next()
            if cells < 3 {
                rooms[k] = .yard
            } else if rect.w >= 3, rect.d >= 2, cells >= 6, shrines < quota, shrines <= courts {
                rooms[k] = .shrine
                shrines += 1
            } else if rect.w >= 2, rect.d >= 2, cells >= 4, courts < quota {
                rooms[k] = .court
                courts += 1
            } else {
                rooms[k] = roll < 0.35 ? .hall : roll < 0.6 ? .ruin : roll < 0.75 ? .store : .yard
            }
        }
        return rooms
    }

    /// The room theme at a cell (nil: not a room: a path, a board, another
    /// biome's tile); plain court paving where frames meet.
    static func room(_ plan: LandscapePlan, _ rooms: [Room], _ cell: Int?) -> Room? {
        guard let cell, plan.use[cell] == .free, plan.region[cell] >= 0 else {
            return nil
        }

        return plan.seam[cell] ? .yard : rooms[plan.region[cell]]
    }

    // MARK: Ground

    /// Voxels a room's floor is raised: half the halls stand on a dais.
    static func lift(_ plan: LandscapePlan, _ rooms: [Room], _ cell: Int?, seed: Int) -> Int {
        guard let cell, room(plan, rooms, cell) == .hall, !plan.seam[cell], VoxelNoise.hash(plan.region[cell], 31, 7, seed) < 0.5 else {
            return 0
        }

        // Big halls are terraces, high enough to cast a shadow.
        let rect = plan.rects[plan.region[cell]]
        return rect.w >= 3 && rect.d >= 2 ? 6 : 3
    }

    /// Floors. A raised hall steps down wherever an open edge (no wall)
    /// meets lower ground: a stair flight in the middle of the edge, a lit
    /// ledge either side.
    static func ground(_ ctx: BuildContext, plan: LandscapePlan, rooms: [Room], walls: [UInt8]) {
        let cell = LandscapePlan.cell
        for z in 0 ..< ctx.sizeZ {
            for x in 0 ..< ctx.sizeX {
                let i = plan.cellAt(x, z)
                guard let r = room(plan, rooms, i), let i, !ctx.reserved.contains(z * ctx.sizeX + x) else {
                    continue
                }

                ctx.vol.clearBox(x, 1, z, 1, 24, 1)
                let up = lift(plan, rooms, i, seed: ctx.seed)
                var top = baseTop + up
                var stair = false, lip = false
                if up > 0 {
                    let lx = x % cell, lz = z % cell, c = i % plan.columns, row = i / plan.columns
                    // (distance to the edge, position along it) per side.
                    let sides = [(lz, lx), (cell - 1 - lx, lz), (cell - 1 - lz, lx), (lx, lz)]
                    for side in 0 ..< 4 where walls[i] & (1 << UInt8(side)) == 0 {
                        let step = PathRouter.steps[side]
                        let n = plan.index(c + step.x, row + step.y)
                        guard plan.region[n ?? i] != plan.region[i] || n == nil, lift(plan, rooms, n, seed: ctx.seed) < up else {
                            continue
                        }

                        let (d, along) = sides[side]
                        if along >= 4, along < 12, d < 2 * up {
                            top = min(top, baseTop + d / 2)
                            stair = true
                        } else if d == 0 {
                            lip = true
                        }
                    }
                }
                let color: Int =
                    switch r {
                    case _ where stair: VoxelColor.jit(top % 2 == 0 ? 0x8A867D : 0x7E7A72, 0.04, VoxelNoise.hash(x, 9, z))
                    case _ where lip: VoxelColor.jit(0x9E998E, 0.04, VoxelNoise.hash(x, 10, z))
                    case .court: paving(ctx, x, z)
                    case .ruin: VoxelNoise.vnoise(x, z, 5, ctx.seed + 3) > 0.7 ? VoxelColor.jit(0x4A4640, 0.1, VoxelNoise.hash(x, 8, z)) : cobble(ctx, x, z)
                    default: cobble(ctx, x, z)
                    }
                ctx.fill(x, z, 0, top) { y in y == top ? color : y > baseTop ? brick(ctx, x, y, z, along: x + z, top: false) : 0x3A3A3C }
            }
        }
    }

    /// Dark flagstones: 6 × 4 blocks in running bond, dark mortar.
    static func cobble(_ ctx: BuildContext, _ x: Int, _ z: Int) -> Int {
        let row = z >> 2, shift = (row & 1) * 3
        if z & 3 == 0 || (x + shift) % 6 == 0 {
            return VoxelColor.jit(mortar, 0.08, VoxelNoise.hash(x, 1, z))
        }
        let h = VoxelNoise.hash((x + shift) / 6, row, 2, ctx.seed)
        let stone = VoxelColor.pick([0x56575A, 0x5D5D5F, 0x636260, 0x525356], h)
        return VoxelColor.jit(stone, 0.03, VoxelNoise.hash(x, 3, z))
    }

    /// Court paving: 8 × 8 slabs, staggered, lighter, a darker border.
    static func paving(_ ctx: BuildContext, _ x: Int, _ z: Int) -> Int {
        let row = z >> 3, shift = (row & 1) * 4
        if z & 7 == 0 || (x + shift) & 7 == 0 {
            return VoxelColor.jit(0x3E3B36, 0.06, VoxelNoise.hash(x, 4, z))
        }
        let h = VoxelNoise.hash((x + shift) >> 3, row, 5, ctx.seed)
        let stone = VoxelColor.pick([0x8C877C, 0x948F83, 0x857F74], h)
        return VoxelColor.jit(stone, 0.025, VoxelNoise.hash(x, 6, z))
    }

    // MARK: Walls (wave function collapse on room boundaries)

    /// Wall brick: 3-high courses of 6-long bricks, dark mortar; a bright
    /// cap.
    static func brick(_ ctx: BuildContext, _ x: Int, _ y: Int, _ z: Int, along: Int, top: Bool) -> Int {
        if top {
            return VoxelColor.jit(capStone, 0.035, VoxelNoise.hash(x, y, z))
        }
        let course = y / 3, joint = (along + (course & 1) * 3) % 6 == 0
        if y % 3 == 0 || joint {
            return VoxelColor.jit(0x33302C, 0.06, VoxelNoise.hash(x, y, z))
        }
        let h = VoxelNoise.hash((along + (course & 1) * 3) / 6, course, x ^ z, ctx.seed)
        return VoxelColor.jit(VoxelColor.pick([0x6E6D69, 0x666562, 0x76746F], h), 0.03, VoxelNoise.hash(x, y, z))
    }

    /// Walls only where a walled room meets something else (another room,
    /// a court, a path), never inside a room; whole walls are favored, so
    /// gaps are few: doorways and breaches.
    static func wallMasks(_ ctx: BuildContext, plan: LandscapePlan, rooms: [Room]) -> [UInt8] {
        TileStructure.walls(plan: plan, seed: ctx.seed &+ 41) { i, side in
            let step = PathRouter.steps[side]
            guard let n = plan.index(i % plan.columns + step.x, i / plan.columns + step.y), !plan.low[i], !plan.low[n] else {
                return false
            }

            let a = room(plan, rooms, i), b = room(plan, rooms, n)
            guard a?.walled == true || b?.walled == true else {
                return false
            }

            // Not inside one room.
            return a == nil || b == nil || plan.region[i] != plan.region[n]
        } weight: { walls, _ in
            // Each wall edge triples the weight: boundaries close up.
            Foundation.pow(3, Double(walls.nonzeroBitCount))
        }
    }

    static func walls(_ ctx: BuildContext, plan: LandscapePlan, rooms: [Room], walls: [UInt8], occupied: inout Set<Int>) {
        let cell = LandscapePlan.cell
        for (i, w) in walls.enumerated() where w != 0 {
            occupied.insert(i)
        }

        func ruined(_ c: Int, _ r: Int, _ horizontal: Bool) -> Bool {
            let i = plan.index(c, r), n = horizontal ? plan.index(c, r + 1) : plan.index(c + 1, r)
            return room(plan, rooms, i) == .ruin || room(plan, rooms, n) == .ruin
        }

        // Runs along the tile lines.
        LandscapeKit.wallEdges(plan, walls) { c, r, horizontal in
            let vx = horizontal ? c * cell : (c + 1) * cell, vz = horizontal ? (r + 1) * cell : r * cell
            let ruin = ruined(c, r, horizontal)
            let height = ruin ? 5 + Int(VoxelNoise.hash(c, r, 11, ctx.seed) * 6) : 13 + Int(VoxelNoise.hash(c, r, 11, ctx.seed) * 3)
            for a in 0 ..< cell {
                for k in -4 ..< 4 {
                    let x = horizontal ? vx + a : vx + k, z = horizontal ? vz + k : vz + a
                    guard x >= 0, z >= 0, x < ctx.sizeX, z < ctx.sizeZ else {
                        continue
                    }

                    let crumble = ruin ? max(0, jsRound(VoxelNoise.fbm(x, z, 5, ctx.seed + 13) * 8) - 2) : 0
                    let top = baseTop + max(1, height - crumble)
                    for y in baseTop + 1 ... top {
                        var color = brick(ctx, x, y, z, along: horizontal ? x : z, top: y == top && (k == -4 || k == 3))
                        if y == top, k > -4, k < 3 {
                            // The top between its lit rims: weathered, mid.
                            color = VoxelColor.jit(0x8E897F, 0.05, VoxelNoise.hash(x, y, z))
                        }
                        // Moss only in clumps at the foot.
                        if y <= baseTop + 2, VoxelNoise.vnoise(x, z, 3, ctx.seed + 29) > 0.8 {
                            color = VoxelColor.jit(moss, 0.12, VoxelNoise.hash(x, y, z))
                        }
                        ctx.vol.set(x, y, z, color)
                    }
                }
            }
        }

        // Piers where walls end, turn or meet: wider, taller, capped.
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
        }
        for (p, arms) in joins.sorted(by: { ($0.key.y, $0.key.x) < ($1.key.y, $1.key.x) }) where arms != 5 && arms != 10 {
            let vx = p.x * cell, vz = p.y * cell
            let ruin = ruined(p.x, p.y, true) || ruined(p.x - 1, p.y - 1, false)
            let top = baseTop + (ruin ? 7 : 17) + Int(VoxelNoise.hash(p.x, p.y, 9, ctx.seed) * 2)
            for z in vz - 5 ..< vz + 5 {
                for x in vx - 5 ..< vx + 5 where x >= 0 && z >= 0 && x < ctx.sizeX && z < ctx.sizeZ {
                    for y in baseTop + 1 ... top {
                        ctx.vol.set(x, y, z, brick(ctx, x, y, z, along: x + z, top: y >= top - 1))
                    }
                }
            }
        }
    }

    /// Torches on the south faces of walled rooms' north walls (the faces
    /// the camera sees), evenly spaced; each a warm pool of light.
    static func torches(_ ctx: BuildContext, plan: LandscapePlan, rooms: [Room], walls: [UInt8], lights: inout Int) {
        let cell = LandscapePlan.cell
        for (k, cells) in plan.regions.enumerated() where rooms[k] == .hall || rooms[k] == .store {
            // North-wall cells of the room, west to east.
            let north = cells.filter { walls[$0] & 1 != 0 }.sorted()
            guard !north.isEmpty else {
                continue
            }

            let rect = plan.rects[k]
            // A hall whose top row has three or more walled cells in a row:
            // an arcade along it.
            if rooms[k] == .hall {
                let top = north.filter { $0 / plan.columns == rect.row }.map { $0 % plan.columns }.sorted()
                var best = (start: 0, count: 0), run = (start: 0, count: 0)
                for (n, c) in top.enumerated() {
                    run = n > 0 && c == top[n - 1] + 1 ? (run.start, run.count + 1) : (c, 1)
                    if run.count > best.count {
                        best = run
                    }
                }
                if best.count >= 3, let first = plan.index(best.start, rect.row), !plan.low[first] {
                    arcade(ctx, best.start * cell, rect.row * cell, bays: best.count, floor: baseTop + lift(plan, rooms, first, seed: ctx.seed), lights: &lights)
                    continue
                }
            }
            // Every other hall: a lit arched alcove in the middle of its
            // north wall (and no torches); the rest a brazier.
            if rooms[k] == .hall, k % 2 == 0, north.count >= 2, lights < 28 {
                let i = north[north.count / 2]
                if !plan.low[i] {
                    let odd = north.count % 2 == 1
                    alcove(ctx, (i % plan.columns) * cell + (odd ? cell / 2 : 0), (i / plan.columns) * cell, floor: baseTop + lift(plan, rooms, i, seed: ctx.seed), seed: k)
                    lights += 1
                    continue
                }
            }
            if rooms[k] == .hall, rect.w >= 2, rect.d >= 2, lights < 28 {
                let c = rect.col + rect.w / 2, r = rect.row + rect.d / 2
                if let i = plan.index(c, r), plan.region[i] == k, !plan.low[i] {
                    let g = baseTop + lift(plan, rooms, i, seed: ctx.seed)
                    let bx = c * cell + (rect.w % 2 == 0 ? 0 : cell / 2), bz = r * cell + (rect.d % 2 == 0 ? 0 : cell / 2)
                    brazier(ctx, bx, bz, g + 1, seed: k)
                    // Columns either side, in a wide enough hall.
                    if rect.w >= 3 {
                        for cx in [bx - 18, bx + 18] {
                            Props.column(&ctx.vol, cx, bz, g, w: 5, h: 15, col: 0xCFC8B8, fluted: true, seed: cx)
                        }
                    }
                    lights += 1
                }
            }
            let picks = north.count <= 2 ? [north[north.count / 2]] : [north[north.count / 4], north[north.count * 3 / 4]]
            for i in picks where lights < 28 {
                let x = (i % plan.columns) * cell + cell / 2, z = (i / plan.columns) * cell + 3, y = baseTop + 8
                torch(ctx, x, y, z)
                lights += 1
            }
        }
    }

    /// A tall block on a wall line at `wallZ`, centered on `cx`, with an
    /// arched recess facing south, a fire inside and banners either side
    /// (the mockups' torchlit alcove).
    static func alcove(_ ctx: BuildContext, _ cx: Int, _ wallZ: Int, floor: Int, seed: Int) {
        let g = baseTop, top = g + 22
        for z in wallZ - 5 ..< wallZ + 8 {
            for x in cx - 13 ..< cx + 13 where x >= 0 && x < ctx.sizeX && z >= 0 && z < ctx.sizeZ {
                let dx = Double(x - cx) + 0.5
                for y in g + 1 ... top {
                    // The arch: 10 wide, round-topped, 9 deep.
                    let opening = abs(dx) < 5.5 && z >= wallZ - 1 && Double(y) < Double(g + 11) + (30.25 - min(30.25, dx * dx)).squareRoot()
                    if opening {
                        if z == wallZ - 1 {
                            ctx.vol.set(x, y, z, VoxelColor.jit(0x1C1A18, 0.05, VoxelNoise.hash(x, y, z)))
                        }
                        continue
                    }
                    ctx.vol.set(x, y, z, brick(ctx, x, y, z, along: x, top: y == top))
                }
            }
        }
        // The arch's rim, lighter stone.
        for x in cx - 7 ..< cx + 7 {
            let dx = Double(x - cx) + 0.5
            let y = g + 11 + Int(max(0, 42.25 - dx * dx).squareRoot())
            ctx.vol.set(x, y, wallZ + 7, VoxelColor.jit(capStone, 0.04, VoxelNoise.hash(x, y, 1)))
        }
        Props.fireBowl(&ctx.vol, cx, wallZ + 3, floor + 1, w: 6, seed: seed)
        ctx.addLight(x: Double(cx), y: Double(g + 7), z: Double(wallZ + 8), color: warm, intensity: 100, distance: 120)
        for bx in [cx - 17, cx + 16] {
            Props.banner(&ctx.vol, bx, wallZ + 4, g + 3, h: 15, col: 0x8E2A26, trim: 0xD8A84A, emblem: 0xE8C060)
        }
    }

    /// A run of round arches in front of a north wall at `wallZ`, one bay a
    /// tile, from `x0`: piers and a capped top 18 high, dark bays, a torch
    /// in every other bay.
    static func arcade(_ ctx: BuildContext, _ x0: Int, _ wallZ: Int, bays: Int, floor g: Int, lights: inout Int) {
        let cell = LandscapePlan.cell, top = g + 18
        for x in x0 ..< x0 + bays * cell where x >= 0 && x < ctx.sizeX {
            let lx = x - x0 - ((x - x0) / cell) * cell
            let dx = Double(lx) - 7.5
            for z in wallZ + 4 ..< wallZ + 11 {
                for y in g + 1 ... top {
                    let opening = abs(dx) < 5 && Double(y) < Double(g + 10) + (25 - min(25, dx * dx)).squareRoot()
                    if opening {
                        if z == wallZ + 4 {
                            ctx.vol.set(x, y, z, VoxelColor.jit(0x1C1A18, 0.05, VoxelNoise.hash(x, y, z)))
                        }
                        continue
                    }
                    ctx.vol.set(x, y, z, brick(ctx, x, y, z, along: x, top: y == top))
                }
            }
            // The arch's rim on the face.
            if abs(dx) < 6 {
                let y = g + 10 + Int(max(0, 36 - dx * dx).squareRoot())
                ctx.vol.set(x, y, wallZ + 10, VoxelColor.jit(capStone, 0.04, VoxelNoise.hash(x, y, 2)))
            }
        }
        for bay in stride(from: 0, to: bays, by: 2) where lights < 30 {
            torch(ctx, x0 + bay * cell + cell / 2, g + 4, wallZ + 6)
            lights += 1
        }
    }

    /// The great shrine (64 × 48 voxels): a dais six high with a broad stair
    /// flight to the south, a back wall 34 high with an arched niche, a
    /// statue twice life size in it, tall banners, braziers on the dais and
    /// columns at its front corners.
    static func grandShrine(_ ctx: BuildContext, _ x0: Int, _ z0: Int, _ seed: Int) {
        let g = baseTop, dais = g + 6, mid = x0 + 32
        func stone(_ x: Int, _ y: Int, _ z: Int, top: Bool) -> Int {
            top ? VoxelColor.jit(0x9E998E, 0.04, VoxelNoise.hash(x, y, z)) : brick(ctx, x, y, z, along: x + z, top: false)
        }
        // The dais.
        for z in z0 + 8 ..< z0 + 40 {
            for x in x0 + 3 ..< x0 + 61 {
                for y in g + 1 ... dais {
                    ctx.vol.set(x, y, z, stone(x, y, z, top: y == dais))
                }
            }
        }
        // The stair flight: five steps down to the south.
        for k in 0 ..< 5 {
            for x in x0 + 18 ..< x0 + 46 {
                for y in g + 1 ... dais - k - 1 {
                    ctx.vol.set(x, y, z0 + 40 + k, stone(x, y, k, top: y == dais - k - 1))
                }
            }
        }
        // The back wall with its niche.
        for z in z0 + 1 ..< z0 + 8 {
            for x in x0 + 1 ..< x0 + 63 {
                let dx = Double(x - mid) + 0.5
                let height = g + 34 - (abs(dx) > 24 ? 8 : 0)
                for y in g + 1 ... height {
                    let niche = z >= z0 + 3 && abs(dx) < 9.5 && y > dais && Double(y) < Double(dais + 20) + (90.25 - min(90.25, dx * dx)).squareRoot()
                    if niche {
                        if z == z0 + 3 {
                            ctx.vol.set(x, y, z, VoxelColor.jit(0x22201D, 0.05, VoxelNoise.hash(x, y, z)))
                        }
                        continue
                    }
                    ctx.vol.set(x, y, z, brick(ctx, x, y, z, along: x, top: y == height))
                }
            }
        }
        // The niche's floor at the dais, its rim lighter.
        ctx.vol.box(mid - 9, g + 1, z0 + 3, 18, dais - g, 5) { x, y, z in stone(x, y, z, top: y == dais) }
        for x in mid - 10 ..< mid + 10 {
            let dx = Double(x - mid) + 0.5
            let y = dais + 20 + Int(max(0, 110.25 - dx * dx).squareRoot())
            ctx.vol.set(x, y, z0 + 7, VoxelColor.jit(capStone, 0.04, VoxelNoise.hash(x, y, 3)))
        }
        bigStatue(ctx, mid, z0 + 6, dais)
        ctx.addLight(x: Double(mid), y: Double(dais + 14), z: Double(z0 + 14), color: warm, intensity: 70, distance: 110)
        for bx in [mid - 17, mid + 16] {
            Props.banner(&ctx.vol, bx, z0 + 8, dais + 2, h: 26, col: 0x8E2A26, trim: 0xD8A84A, emblem: 0xE8C060)
        }
        for bx in [x0 + 10, x0 + 53] {
            brazier(ctx, bx, z0 + 16, dais + 1, seed: seed)
        }
        for cx in [x0 + 7, x0 + 56] {
            Props.column(&ctx.vol, cx, z0 + 35, dais, w: 6, h: 20, col: 0xCFC8B8, fluted: true, seed: cx)
        }
        Props.amphora(&ctx.vol, x0 + 22, z0 + 12, dais, col: 0xB8643A)
        Props.amphora(&ctx.vol, x0 + 42, z0 + 12, dais, col: 0xA8583A)
    }

    /// The robed statue at twice the size (``statue(_:_:_:_:)``'s shape).
    static func bigStatue(_ ctx: BuildContext, _ cx: Int, _ cz: Int, _ g: Int) {
        let marble = 0xD9D2C2
        func put(_ dx: Int, _ y: Int, _ dz: Int) {
            for a in 0 ..< 2 {
                for b in 0 ..< 2 {
                    for c in 0 ..< 2 {
                        let x = cx + dx * 2 + a, yy = g + y * 2 + b, z = cz + dz * 2 + c
                        ctx.vol.set(x, yy, z, VoxelColor.jit(marble, 0.04, VoxelNoise.hash(x, yy, z)))
                    }
                }
            }
        }
        ctx.vol.box(cx - 6, g + 1, cz - 4, 12, 2, 6, 0xA89E88)
        for y in 1 ..< 10 {
            let half = y < 5 ? 2 : 1
            for dx in -half ... half {
                for dz in -1 ... 0 {
                    put(dx, y, dz)
                }
            }
        }
        for dx in -2 ... 2 {
            put(dx, 10, -1)
            put(dx, 10, 0)
        }
        for s in [-2, 2] {
            for y in 5 ..< 10 {
                put(s, y, 0)
            }
        }
        for y in 11 ..< 14 {
            for dx in -1 ... 1 {
                for dz in -1 ... 0 {
                    put(dx, y, dz)
                }
            }
        }
        for dz in -2 ... 1 {
            put(0, 14, dz)
        }
    }

    /// A wall torch: a bracket, a flame, its light.
    static func torch(_ ctx: BuildContext, _ x: Int, _ y: Int, _ z: Int) {
        ctx.vol.set(x, y, z, 0x3A2A1E)
        ctx.vol.set(x, y + 1, z, 0x3A2A1E)
        ctx.vol.set(x, y + 2, z, 0xFFD27A, .bright, channel: .flicker)
        ctx.vol.set(x, y + 3, z, 0xFF8A2A, .bright, channel: .flicker)
        ctx.vol.set(x - 1, y + 2, z, 0xFF8A2A, .bright, channel: .flicker)
        ctx.vol.set(x + 1, y + 2, z, 0xFF8A2A, .bright, channel: .flicker)
        ctx.addLight(x: Double(x), y: Double(y + 3), z: Double(z + 4), color: warm, intensity: 100, distance: 120)
    }

    // MARK: Set pieces

    /// One centered piece per set-piece room: shrines get the statue
    /// alcove, courts a fountain or a mosaic and columns.
    static func setPieces(_ ctx: BuildContext, plan: LandscapePlan, rooms: [Room], occupied: inout Set<Int>, lights: inout Int) {
        let cell = LandscapePlan.cell
        var fountains = 0
        for (k, rect) in plan.rects.enumerated() {
            let cells = Set(plan.regions[k])
            func fits(_ col: Int, _ row: Int, _ w: Int, _ d: Int, tall: Bool) -> Bool {
                for r in row ..< row + d {
                    for c in col ..< col + w {
                        guard let i = plan.index(c, r), cells.contains(i), !plan.seam[i], !(tall && plan.low[i]) else {
                            return false
                        }
                    }
                }
                return true
            }
            // Centered in the room, the nearest that fits.
            func center(_ w: Int, _ d: Int, tall: Bool) -> (Int, Int)? {
                guard rect.w >= w, rect.d >= d else {
                    return nil
                }

                let cc = rect.col + (rect.w - w) / 2, cr = rect.row + (rect.d - d) / 2
                var best: (Int, Int, Int)?
                for r in rect.row ... rect.row + rect.d - d {
                    for c in rect.col ... rect.col + rect.w - w where fits(c, r, w, d, tall: tall) {
                        let score = abs(c - cc) + abs(r - cr)
                        if best == nil || score < best!.0 {
                            best = (score, c, r)
                        }
                    }
                }
                return best.map { ($0.1, $0.2) }
            }
            switch rooms[k] {
            case .shrine:
                if let (c, r) = center(4, 3, tall: true) {
                    grandShrine(ctx, c * cell, r * cell, ctx.seed &+ k)
                    lights += 4
                } else if let (c, r) = center(3, 2, tall: true) {
                    shrine(ctx, c * cell, r * cell, ctx.seed &+ k)
                    lights += 3
                }

            case .court:
                if let (c, r) = center(2, 2, tall: false) {
                    if fountains <= k % 2 {
                        fountain(ctx, c * cell, r * cell, ctx.seed &+ k)
                        fountains += 1
                        lights += 2
                    } else {
                        medallion(ctx, c * cell, r * cell, ctx.seed &+ k)
                    }
                    // Braziers either side.
                    for bc in [c - 1, c + 2] where fits(bc, r, 1, 1, tall: true) && lights < 30 {
                        brazier(ctx, bc * cell + cell / 2, r * cell + cell / 2, baseTop + 1, seed: k)
                        lights += 1
                    }
                }
                // Columns along the court's north side.
                for c in rect.col ..< rect.col + rect.w where fits(c, rect.row, 1, 1, tall: true) {
                    Props.column(&ctx.vol, c * cell + cell / 2, rect.row * cell + 4, baseTop, w: 5, h: 15, broken: VoxelNoise.hash(c, k, 4, ctx.seed) < 0.25, col: 0xCFC8B8, fluted: true, seed: c)
                }

            default:
                break
            }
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
        ctx.addLight(x: Double(cx), y: Double(g + 9), z: Double(cz), color: warm, intensity: 90, distance: 120)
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

    // MARK: Dressing

    /// Sparse, against walls and in corners, never strewn: crates and urns
    /// in stores, rubble and broken columns in ruins, the odd urn in halls.
    static func dress(_ ctx: BuildContext, plan: LandscapePlan, rooms: [Room], walls: [UInt8], occupied: Set<Int>) {
        let cell = LandscapePlan.cell
        for i in plan.use.indices where plan.use[i] == .free {
            guard let r = room(plan, rooms, i) else {
                continue
            }

            let col = i % plan.columns, row = i / plan.columns
            let h = VoxelNoise.hash(col, row, 23, ctx.seed)
            let x0 = col * cell, z0 = row * cell
            // Hug a wall the cell has (north first), else the middle.
            let w = walls[i]
            let x = w & 8 != 0 ? x0 + 5 : w & 2 != 0 ? x0 + 11 : x0 + 8
            let z = w & 1 != 0 ? z0 + 6 : w & 4 != 0 ? z0 + 10 : z0 + 8
            switch r {
            case .store:
                if w != 0, h < 0.45 {
                    Props.crate(&ctx.vol, x - 3, z - 3, baseTop, s: 6)
                    if h < 0.2 {
                        Props.crate(&ctx.vol, x - 2, z - 2, baseTop + 6, s: 4, col: 0xB07A3A)
                    }
                } else if w != 0, h < 0.7 {
                    Props.amphora(&ctx.vol, x, z, baseTop, col: 0xB8643A)
                }

            case .ruin:
                if h < 0.35 {
                    Props.rubble(&ctx.vol, x, z, n: 5, R: 4, palette: [0x77736A, 0x6E6A62, 0x8A857A], seed: i)
                } else if h < 0.5, !plan.low[i] {
                    Props.column(&ctx.vol, x, z, baseTop, w: 5, h: 5 + Int(h * 14), broken: true, col: 0xB9B2A2, seed: i)
                }

            case .hall:
                if w != 0, h < 0.15 {
                    Props.urns(&ctx.vol, x, z, baseTop + lift(plan, rooms, i, seed: ctx.seed))
                }

            default:
                break
            }
        }
    }
}
