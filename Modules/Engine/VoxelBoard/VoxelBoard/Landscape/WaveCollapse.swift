//
//  WaveCollapse.swift
//  Copyright © 2026 Theseus.
//

/// A small wave function collapse solver on a 2D grid
/// (`docs/design/landscape-generator.md`): every cell starts able to be any
/// tile it's allowed; the cell with the fewest options left is collapsed to
/// one (picked by weight), and its neighbors lose every tile whose edge no
/// longer matches, until all cells are decided.
///
/// Tiles meet by edge sockets: two neighbors fit when the sockets on their
/// shared edge are equal, or either is ``any``. Cells can be restricted
/// beforehand (`allowed`; a cell allowed one tile is pinned), and the
/// grid's border can be pinned to a socket. On a contradiction (a cell with
/// no options), the solver restarts with the next seed, up to a limit, then
/// fills what's left with each cell's first allowed tile.
///
/// Options are bit sets and propagation goes by socket, so a few hundred
/// tiles on a few thousand cells stay fast.
public struct WaveCollapse: Sendable {
    /// A socket that fits every other.
    public static let any = -1

    public struct Tile: Sendable {
        /// Sockets on the north, east, south and west edges.
        public var sockets: [Int]
        public var weight: Double

        public init(north: Int, east: Int, south: Int, west: Int, weight: Double) {
            self.sockets = [north, east, south, west]
            self.weight = weight
        }
    }

    public var tiles: [Tile]
    public var columns: Int
    public var rows: Int
    /// The socket every edge facing outside the grid must have (nil: any).
    public var border: Int?

    public init(tiles: [Tile], columns: Int, rows: Int, border: Int? = nil) {
        self.tiles = tiles
        self.columns = columns
        self.rows = rows
        self.border = border
    }

    /// A tile index per cell (row-major). `allowed(cell, tile)` restricts
    /// cells before solving.
    public func solve(seed: Int, attempts: Int = 8, allowed: (Int, Int) -> Bool = { _, _ in true }) -> [Int] {
        let count = columns * rows
        guard count > 0, !tiles.isEmpty else {
            return []
        }

        let words = (tiles.count + 63) / 64
        // Socket values, densely numbered; `fits[side][value]` = tiles whose
        // socket on `side` fits that value.
        let values = Array(Set(tiles.flatMap(\.sockets)).subtracting([Self.any])).sorted()
        let number = Dictionary(uniqueKeysWithValues: values.enumerated().map { ($1, $0) })
        var fits = [[[UInt64]]](repeating: [[UInt64]](repeating: [UInt64](repeating: 0, count: words), count: values.count), count: 4)
        var socket = [[Int]](repeating: [Int](repeating: 0, count: tiles.count), count: 4)
        for (t, tile) in tiles.enumerated() {
            for side in 0 ..< 4 {
                let s = tile.sockets[side]
                socket[side][t] = s == Self.any ? -1 : number[s]!
                for v in values.indices where s == Self.any || number[s] == v {
                    fits[side][v][t >> 6] |= 1 << UInt64(t & 63)
                }
            }
        }

        var start = [UInt64](repeating: 0, count: count * words)
        for cell in 0 ..< count {
            let (c, r) = (cell % columns, cell / columns)
            for t in tiles.indices where allowed(cell, t) {
                if let border {
                    let s = tiles[t].sockets
                    let outside = [r == 0, c == columns - 1, r == rows - 1, c == 0]
                    if (0 ..< 4).contains(where: { outside[$0] && s[$0] != border && s[$0] != Self.any }) {
                        continue
                    }
                }
                start[cell * words + t >> 6] |= 1 << UInt64(t & 63)
            }
        }

        let solver = Solver(tiles: tiles, columns: columns, rows: rows, words: words, values: values.count, fits: fits, socket: socket)
        for attempt in 0 ..< attempts {
            var random = VoxelRandom(seed: seed &* 31 &+ attempt &* 7919 &+ 1)
            var options = start
            if solver.run(&options, random: &random) {
                return solver.result(options)
            }
        }
        // Give up gracefully: each cell's first allowed tile.
        return solver.result(start)
    }
}

private struct Solver {
    let tiles: [WaveCollapse.Tile]
    let columns: Int
    let rows: Int
    let words: Int
    let values: Int
    let fits: [[[UInt64]]]
    let socket: [[Int]]

    func count(_ options: [UInt64], _ cell: Int) -> Int {
        var n = 0
        for w in 0 ..< words {
            n += options[cell * words + w].nonzeroBitCount
        }
        return n
    }

    func has(_ options: [UInt64], _ cell: Int, _ t: Int) -> Bool {
        options[cell * words + t >> 6] & (1 << UInt64(t & 63)) != 0
    }

    func result(_ options: [UInt64]) -> [Int] {
        (0 ..< columns * rows).map { cell in
            tiles.indices.first { has(options, cell, $0) } ?? 0
        }
    }

    func run(_ options: inout [UInt64], random: inout VoxelRandom) -> Bool {
        let count = columns * rows
        var stack = Array(0 ..< count)
        guard propagate(&options, stack: &stack) else {
            return false
        }

        while true {
            // The undecided cell with the fewest options (noise breaks ties).
            var best = -1
            var bestScore = Double.infinity
            for cell in 0 ..< count {
                let n = self.count(options, cell)
                if n == 0 {
                    return false
                }
                if n > 1 {
                    let score = Double(n) + random.next() * 0.5
                    if score < bestScore {
                        bestScore = score
                        best = cell
                    }
                }
            }
            if best < 0 {
                return true
            }

            let total = tiles.indices.reduce(0.0) { $0 + (has(options, best, $1) ? tiles[$1].weight : 0) }
            var pick = random.next() * total
            var chosen = tiles.indices.first { has(options, best, $0) }!
            for t in tiles.indices where has(options, best, t) {
                pick -= tiles[t].weight
                if pick <= 0 {
                    chosen = t
                    break
                }
            }
            for w in 0 ..< words {
                options[best * words + w] = 0
            }
            options[best * words + chosen >> 6] = 1 << UInt64(chosen & 63)
            stack = [best]
            guard propagate(&options, stack: &stack) else {
                return false
            }
        }
    }

    /// Narrows the neighbors of the cells on `stack` to tiles that fit some
    /// option of the cell; false on a contradiction.
    func propagate(_ options: inout [UInt64], stack: inout [Int]) -> Bool {
        var keep = [UInt64](repeating: 0, count: words)
        while let cell = stack.popLast() {
            let (c, r) = (cell % columns, cell / columns)
            for side in 0 ..< 4 {
                let (nc, nr) =
                    switch side {
                    case 0: (c, r - 1)
                    case 1: (c + 1, r)
                    case 2: (c, r + 1)
                    default: (c - 1, r)
                    }
                guard nc >= 0, nr >= 0, nc < columns, nr < rows else {
                    continue
                }

                // The sockets this cell can still show on `side`.
                var shown = [Bool](repeating: false, count: values)
                var wild = false
                for t in tiles.indices where has(options, cell, t) {
                    let s = socket[side][t]
                    if s < 0 {
                        wild = true
                        break
                    }
                    shown[s] = true
                }
                if wild {
                    continue
                }

                let opposite = (side + 2) % 4
                for w in 0 ..< words {
                    keep[w] = 0
                }
                for v in 0 ..< values where shown[v] {
                    for w in 0 ..< words {
                        keep[w] |= fits[opposite][v][w]
                    }
                }
                let neighbor = nr * columns + nc
                var changed = false, empty = true
                for w in 0 ..< words {
                    let old = options[neighbor * words + w], new = old & keep[w]
                    if new != old {
                        options[neighbor * words + w] = new
                        changed = true
                    }
                    if new != 0 {
                        empty = false
                    }
                }
                if empty {
                    return false
                }
                if changed {
                    stack.append(neighbor)
                }
            }
        }
        return true
    }
}
