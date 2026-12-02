//
//  PathRouter.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// Routes a map's paths between levels on the levels' tile grid
/// (`docs/design/landscape-generator.md#Paths`): A* over tiles, four
/// directions, with a heavy cost on every turn so paths run in long
/// straight lines with right-angle turns, and a little noise per tile so
/// they don't all hug the same line.
///
/// The result depends only on the inputs' positions relative to each
/// other, so two maps drawing the same path in frames shifted by whole
/// tiles (a link across a zone band) draw the same tiles.
enum PathRouter {
    /// A tile rectangle (x east, y south), end exclusive.
    struct Rect {
        var x0, y0, x1, y1: Int

        func contains(_ p: SIMD2<Int>) -> Bool {
            p.x >= x0 && p.x < x1 && p.y >= y0 && p.y < y1
        }
    }

    /// Steps by direction: north, east, south, west (the arm bits 1, 2, 4,
    /// 8 of ``PathTiles``).
    static let steps = [SIMD2(0, -1), SIMD2(1, 0), SIMD2(0, 1), SIMD2(-1, 0)]

    /// Cost of a step, of a turn, and of stepping onto a tile another path
    /// already uses (cheaper, so paths merge rather than run side by side).
    static let stepCost: Int32 = 10
    static let turnCost: Int32 = 60
    static let sharedCost: Int32 = 5

    /// Tiles from `start` (leaving in direction `out`) to `end` (arriving
    /// in direction `into`), within columns `0 ..< width`, never on a
    /// `blocked` tile. `shared` tiles cost less. Nil if there is no route.
    static func route(from start: SIMD2<Int>, out: Int, to end: SIMD2<Int>, into: Int, width: Int, seed: Int, blocked: (SIMD2<Int>) -> Bool, shared: (SIMD2<Int>) -> Bool = { _ in false }) -> [SIMD2<Int>]? {
        // The grid: both ends with room round them, rows relative to the
        // start (so the search moves with the inputs).
        let pad = 10
        let minY = min(start.y, end.y) - pad, maxY = max(start.y, end.y) + pad
        let columns = width, rows = maxY - minY + 1
        guard columns > 0, rows > 0, start.x >= 0, start.x < width, end.x >= 0, end.x < width else {
            return nil
        }

        func index(_ p: SIMD2<Int>) -> Int? {
            p.x >= 0 && p.x < columns && p.y >= minY && p.y <= maxY ? (p.y - minY) * columns + p.x : nil
        }
        func point(_ i: Int) -> SIMD2<Int> {
            SIMD2(i % columns, i / columns + minY)
        }

        var open = [Bool](repeating: true, count: columns * rows)
        var extra = [Int32](repeating: 0, count: columns * rows)
        for i in open.indices {
            let p = point(i)
            open[i] = !blocked(p)
            // Noise in blocks of two tiles, relative to the start.
            let g = p &- start
            extra[i] = shared(p) ? sharedCost - stepCost : Int32(VoxelNoise.hash(g.x >> 1, 7, g.y >> 1, seed) * 6 + VoxelNoise.hash(g.x, 9, g.y, seed) * 3)
        }
        guard let from = index(start), let to = index(end) else {
            return nil
        }

        open[from] = true
        open[to] = true

        func heuristic(_ i: Int) -> Int32 {
            let p = point(i)
            return Int32(abs(p.x - end.x) + abs(p.y - end.y)) * sharedCost
        }
        // State: tile * 4 + the direction moved into it.
        var cost = [Int32](repeating: .max, count: columns * rows * 4)
        var parent = [Int32](repeating: -1, count: columns * rows * 4)
        var heap = MinHeap()
        cost[from * 4 + out] = 0
        heap.push(heuristic(from), from * 4 + out)
        var best: (Int32, Int)?
        while let (priority, state) = heap.pop() {
            if let best, priority >= best.0 {
                break
            }

            let i = state / 4, came = state % 4
            if i == to {
                // Arriving: one more turn if it doesn't face the door.
                let total = cost[state] + (came == into ? 0 : turnCost)
                if best == nil || total < best!.0 {
                    best = (total, state)
                }
                continue
            }

            for d in 0 ..< 4 where d != (came + 2) % 4 {
                guard let next = index(point(i) &+ steps[d]), open[next] else {
                    continue
                }

                let total = cost[state] + stepCost + extra[next] + (d == came ? 0 : turnCost)
                let nextState = next * 4 + d
                if total < cost[nextState] {
                    cost[nextState] = total
                    parent[nextState] = Int32(state)
                    heap.push(total + heuristic(next), nextState)
                }
            }
        }
        guard var state = best?.1 else {
            return nil
        }

        var tiles: [SIMD2<Int>] = []
        while true {
            tiles.append(point(state / 4))
            let p = parent[state]
            if p < 0 {
                break
            }
            state = Int(p)
        }
        return tiles.reversed()
    }
}

/// A map's path tiles: for each tile a path uses, the directions it leaves
/// in (north 1, east 2, south 4, west 8).
public struct PathTiles: Sendable {
    public private(set) var arms: [SIMD2<Int>: UInt8] = [:]

    public init() {}

    public static func bit(_ direction: Int) -> UInt8 {
        1 << UInt8(direction)
    }

    /// Joins a run of adjacent tiles.
    mutating func add(_ tiles: [SIMD2<Int>]) {
        for tile in tiles where arms[tile] == nil {
            arms[tile] = 0
        }
        for (a, b) in zip(tiles, tiles.dropFirst()) {
            guard let d = PathRouter.steps.firstIndex(of: b &- a) else {
                continue
            }

            arms[a, default: 0] |= Self.bit(d)
            arms[b, default: 0] |= Self.bit((d + 2) % 4)
        }
    }

    /// Adds an arm from `tile` in `direction` (toward a door).
    mutating func open(_ tile: SIMD2<Int>, toward direction: Int) {
        arms[tile, default: 0] |= Self.bit(direction)
    }

    public subscript(_ tile: SIMD2<Int>) -> UInt8? {
        arms[tile]
    }

    /// Whether (lx, lz) of a tile is in the lane (a `lo ..< hi` band from
    /// the middle out along each arm).
    public static func inLane(_ lx: Int, _ lz: Int, arms: UInt8, lo: Int, hi: Int) -> Bool {
        let across = lx >= lo && lx < hi, down = lz >= lo && lz < hi
        return (across && down) || (across && lz < lo && arms & 1 != 0) || (down && lx >= hi && arms & 2 != 0)
            || (across && lz >= hi && arms & 4 != 0) || (down && lx < lo && arms & 8 != 0)
    }

    /// Whether (lx, lz) is just outside the lane.
    public static func near(_ lx: Int, _ lz: Int, arms: UInt8, lo: Int, hi: Int) -> Bool {
        inLane(lx - 1, lz, arms: arms, lo: lo, hi: hi) || inLane(lx + 1, lz, arms: arms, lo: lo, hi: hi)
            || inLane(lx, lz - 1, arms: arms, lo: lo, hi: hi) || inLane(lx, lz + 1, arms: arms, lo: lo, hi: hi)
    }
}

/// A binary min-heap of (priority, value).
private struct MinHeap {
    private var items: [(Int32, Int)] = []

    mutating func push(_ priority: Int32, _ value: Int) {
        items.append((priority, value))
        var i = items.count - 1
        while i > 0 {
            let parent = (i - 1) / 2
            guard items[i].0 < items[parent].0 else {
                break
            }

            items.swapAt(i, parent)
            i = parent
        }
    }

    mutating func pop() -> (Int32, Int)? {
        guard !items.isEmpty else {
            return nil
        }

        let top = items[0]
        let last = items.removeLast()
        if !items.isEmpty {
            items[0] = last
            var i = 0
            while true {
                let l = 2 * i + 1, r = l + 1
                var smallest = i
                if l < items.count, items[l].0 < items[smallest].0 {
                    smallest = l
                }
                if r < items.count, items[r].0 < items[smallest].0 {
                    smallest = r
                }
                guard smallest != i else {
                    break
                }

                items.swapAt(i, smallest)
                i = smallest
            }
        }
        return top
    }
}
