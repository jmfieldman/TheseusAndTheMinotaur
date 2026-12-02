//
//  LandscapeKit.swift
//  Copyright © 2026 Theseus.
//

/// Helpers every biome's landscape uses
/// (`docs/design/landscape-generator.md`).
enum LandscapeKit {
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
                    guard let i = plan.index(c, r), plan.region[i] == k, plan.use[i] == .free, !plan.seam[i], !occupied.contains(i), !(tall && plan.low[i]) else {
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

    /// A cell's kind for a region, ranked by size: `first` for the biggest
    /// regions in order, then a weighted pick from `mix`. A kind in `rare`
    /// is allowed once, on a region of at most `rareSize` cells; else the
    /// pick falls back to `fallback`.
    static func kinds<K: Equatable>(_ plan: LandscapePlan, seed: Int, first: [K], mix: [(K, Double)], rare: K? = nil, rareSize: Int = 8, fallback: K) -> [K] {
        var kinds = [K](repeating: fallback, count: plan.regions.count)
        let order = plan.regions.indices.sorted { (plan.regions[$0].count, -$0) > (plan.regions[$1].count, -$1) }
        var random = VoxelRandom(seed: seed &* 3 &+ 11)
        let total = mix.reduce(0) { $0 + $1.1 }
        var rares = 0
        for (rank, k) in order.enumerated() {
            var roll = random.next() * total
            var kind = mix.last!.0
            for (candidate, weight) in mix {
                roll -= weight
                if roll <= 0 {
                    kind = candidate
                    break
                }
            }
            if rank < first.count {
                kind = first[rank]
            }
            if let rare, kind == rare {
                rares += 1
                if rares > 1 || plan.regions[k].count > rareSize {
                    kind = fallback
                }
            }
            kinds[k] = kind
        }
        return kinds
    }

    /// A gentle checker by tile, like the levels' floor: 1 or `dark`.
    static func tileTint(_ x: Int, _ z: Int, dark: Double = 0.96) -> Double {
        (x / VoxelScale.tile + z / VoxelScale.tile) % 2 == 0 ? 1 : dark
    }

    /// Calls `body(col, row, horizontal)` for every wall edge once: each
    /// cell's east edge (vertical, at x = (col + 1) tiles) and south edge
    /// (horizontal, at z = (row + 1) tiles).
    static func wallEdges(_ plan: LandscapePlan, _ walls: [UInt8], _ body: (Int, Int, Bool) -> Void) {
        for (i, w) in walls.enumerated() where w & 6 != 0 {
            let c = i % plan.columns, r = i / plan.columns
            if w & 2 != 0 {
                body(c, r, false)
            }
            if w & 4 != 0 {
                body(c, r, true)
            }
        }
    }
}
