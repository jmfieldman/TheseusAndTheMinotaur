//
//  LandscapePlan.swift
//  Copyright © 2026 Theseus.
//

/// What a map frame's ground may hold, on the levels' own tile grid (one
/// cell per tile, aligned with every board, so the landscape reads as the
/// same world as the levels; `docs/design/landscape-generator.md#Layers`),
/// and the regions the free ground is split into. Built after terrain and paths, before the levels'
/// own passes; a biome's ``Biome/landscape(_:plan:)`` fills it.
public final class LandscapePlan {
    /// Voxels per cell: one tile, so cells line up with the boards' tiles.
    public static let cell = VoxelScale.tile

    public enum Use: UInt8, Sendable {
        /// Open ground for the landscape.
        case free
        /// A level's plinth and a margin round it.
        case board
        /// A path tile (``PathTiles``), planned before the landscape.
        case path
        /// Not this landscape's: rows the zone above saves, or band tiles
        /// the other biome owns (``MapLayout/blendOwns(_:_:)``).
        case band

        /// Cells that belong to the landscape: open ground, and the path
        /// tiles its structure grows around.
        public var isGround: Bool {
            self == .free || self == .path
        }
    }

    public let columns: Int
    public let rows: Int
    public private(set) var use: [Use]
    /// Nothing tall here: it would hide a board from the camera.
    public private(set) var low: [Bool]
    /// Where this frame meets a neighbor's (``MapLayout/isSeam(_:)``): plain
    /// ground, no structure, so the two landscapes join.
    public private(set) var seam: [Bool]
    /// A path cell's arms (north 1, east 2, south 4, west 8), else 0.
    public private(set) var arms: [UInt8]
    /// Region per cell (free and path cells), else -1.
    public private(set) var region: [Int]
    /// Each region's cells.
    public private(set) var regions: [[Int]] = []
    /// Each region's bounding rectangle in cells (``partitionRooms(maxSide:minSide:seed:)``).
    public private(set) var rects: [(col: Int, row: Int, w: Int, d: Int)] = []

    /// Which biome's landscape a plan is for: the map's own, or the zone
    /// below's in the band (``MapLayout/Blend``).
    enum Part {
        case main
        case blend
    }

    init(_ ctx: BuildContext, layout: MapLayout, part: Part) {
        let c = Self.cell, t = VoxelScale.tile
        self.columns = (ctx.sizeX + c - 1) / c
        self.rows = (ctx.sizeZ + c - 1) / c
        let count = columns * rows
        self.use = [Use](repeating: .free, count: count)
        self.low = [Bool](repeating: false, count: count)
        self.arms = [UInt8](repeating: 0, count: count)
        self.seam = [Bool](repeating: false, count: count)
        self.region = [Int](repeating: -1, count: count)

        precondition(c == t, "plan cells are tiles")
        for r in 0 ..< rows {
            for col in 0 ..< columns {
                let i = r * columns + col
                let x0 = col * c, z0 = r * c
                // Rows the zone above saves; band tiles the other part owns.
                if r < layout.cropTop || layout.blendOwns(col, r) != (part == .blend) {
                    use[i] = .band
                    continue
                }
                seam[i] = layout.isSeam(r)
                // The board's own tiles (the plinth's lip spills 4 voxels
                // into the next cell, which the board's passes cover).
                if ctx.mapPlinths.contains(where: { $0.contains(x0 + c / 2, z0 + c / 2) }) {
                    use[i] = .board
                    continue
                }

                if let a = ctx.mapPaths[SIMD2(col, r)] {
                    use[i] = .path
                    arms[i] = a
                }
            }
        }

        // Low: the row of tiles just south of a board, where tall things
        // would hide it.
        for p in ctx.mapPlinths {
            for r in 0 ..< rows {
                for col in 0 ..< columns {
                    let x = col * c + c / 2, z = r * c + c / 2
                    if x >= p.x0 - c, x < p.x1 + c, z >= p.z1, z < p.z1 + c {
                        low[r * columns + col] = true
                    }
                }
            }
        }
    }

    public func index(_ col: Int, _ row: Int) -> Int? {
        col >= 0 && row >= 0 && col < columns && row < rows ? row * columns + col : nil
    }

    /// The cell holding voxel (x, z).
    public func cellAt(_ x: Int, _ z: Int) -> Int? {
        x < 0 || z < 0 ? nil : index(x / Self.cell, z / Self.cell)
    }

    /// Splits the ground cells into regions of about `size` cells: seeds on
    /// a jittered grid grow over free, path and door cells (cheapest first, with noise, so
    /// borders wander); regions under `minimum` cells join a neighbor.
    public func partition(size: Int, minimum: Int, seed: Int) {
        let spacing = max(2, Int(Double(size).squareRoot().rounded()))
        var random = VoxelRandom(seed: seed &* 13 &+ 5)
        var seeds: [Int] = []
        for r in stride(from: 0, to: rows, by: spacing) {
            for col in stride(from: 0, to: columns, by: spacing) {
                let pc = col + Int(random.next() * Double(spacing)), pr = r + Int(random.next() * Double(spacing))
                if let i = index(pc, pr), use[i] == .free {
                    seeds.append(i)
                }
            }
        }
        region = [Int](repeating: -1, count: use.count)
        var cost = [Double](repeating: .infinity, count: use.count)
        var frontier: [(Double, Int)] = []
        for (k, s) in seeds.enumerated() {
            region[s] = k
            cost[s] = 0
            frontier.append((0, s))
        }
        // Small grids: a sorted frontier is plenty.
        while !frontier.isEmpty {
            frontier.sort { $0.0 > $1.0 }
            let (d, i) = frontier.removeLast()
            guard d <= cost[i] else {
                continue
            }

            let col = i % columns, r = i / columns
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                guard let n = index(col + dc, r + dr), use[n].isGround else {
                    continue
                }

                let step = 1 + VoxelNoise.hash(col + dc, 17, r + dr, seed) * 1.6
                if d + step < cost[n] {
                    cost[n] = d + step
                    region[n] = region[i]
                    frontier.append((d + step, n))
                }
            }
        }

        // Merge small regions into their most bordering neighbor.
        var groups = [[Int]](repeating: [], count: seeds.count)
        for i in region.indices where region[i] >= 0 {
            groups[region[i]].append(i)
        }
        for k in groups.indices where !groups[k].isEmpty && groups[k].count < minimum {
            var touches: [Int: Int] = [:]
            for i in groups[k] {
                let col = i % columns, r = i / columns
                for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    if let n = index(col + dc, r + dr), region[n] >= 0, region[n] != k {
                        touches[region[n], default: 0] += 1
                    }
                }
            }
            if let target = touches.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) })?.key {
                for i in groups[k] {
                    region[i] = target
                }
                groups[target] += groups[k]
                groups[k] = []
            }
        }
        // Renumber densely.
        var renumber: [Int: Int] = [:]
        regions = []
        for k in groups.indices where !groups[k].isEmpty {
            renumber[k] = regions.count
            regions.append(groups[k].sorted())
        }
        for i in region.indices where region[i] >= 0 {
            region[i] = renumber[region[i]] ?? -1
        }
    }

    /// Splits the free cells into rectangular rooms on the tile grid: the
    /// frame is cut in two, again and again (each cut at a random tile, at
    /// least `minSide` from either end), until no side is longer than
    /// `maxSide`; each piece's free cells, split where paths and boards cut
    /// them, become regions. Path cells belong to no room.
    public func partitionRooms(maxSide: Int, minSide: Int, seed: Int) {
        var random = VoxelRandom(seed: seed &* 17 &+ 3)
        var pending = [(col: 0, row: 0, w: columns, d: rows)]
        var pieces: [(col: Int, row: Int, w: Int, d: Int)] = []
        while let r = pending.popLast() {
            let splitW = r.w > maxSide && (r.w >= r.d || r.d <= maxSide)
            let splitD = !splitW && r.d > maxSide
            if splitW {
                let cut = minSide + Int(random.next() * Double(r.w - 2 * minSide + 1))
                pending += [(r.col, r.row, cut, r.d), (r.col + cut, r.row, r.w - cut, r.d)]
            } else if splitD {
                let cut = minSide + Int(random.next() * Double(r.d - 2 * minSide + 1))
                pending += [(r.col, r.row, r.w, cut), (r.col, r.row + cut, r.w, r.d - cut)]
            } else {
                pieces.append(r)
            }
        }
        region = [Int](repeating: -1, count: use.count)
        regions = []
        rects = []
        for piece in pieces.sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }) {
            for r in piece.row ..< piece.row + piece.d {
                for c in piece.col ..< piece.col + piece.w {
                    guard let start = index(c, r), use[start] == .free, region[start] < 0 else {
                        continue
                    }

                    // Flood the piece's free cells joined to this one.
                    let k = regions.count
                    var cells: [Int] = [], stack = [start]
                    region[start] = k
                    while let i = stack.popLast() {
                        cells.append(i)
                        let ic = i % columns, ir = i / columns
                        for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                            let nc = ic + dc, nr = ir + dr
                            guard nc >= piece.col, nc < piece.col + piece.w, nr >= piece.row, nr < piece.row + piece.d,
                                  let n = index(nc, nr), use[n] == .free, region[n] < 0
                            else {
                                continue
                            }

                            region[n] = k
                            stack.append(n)
                        }
                    }
                    let cs = cells.map { $0 % columns }, rs = cells.map { $0 / columns }
                    regions.append(cells.sorted())
                    rects.append((cs.min()!, rs.min()!, cs.max()! - cs.min()! + 1, rs.max()! - rs.min()! + 1))
                }
            }
        }
    }
}
