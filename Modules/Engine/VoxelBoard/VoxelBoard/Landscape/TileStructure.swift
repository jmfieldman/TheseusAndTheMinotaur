//
//  TileStructure.swift
//  Copyright © 2026 Theseus.
//

/// The landscape's structure on the levels' tile grid, for every biome
/// (`docs/design/landscape-generator.md#Structure`): a wave function
/// collapse over the plan's cells where each tile says what lies on each of
/// its four edges: open ground, a wall (on the tile line, like the levels'
/// walls) or a path. Path cells are pinned first to the tile their arms
/// need, so walls grow around the paths and never across them; a path can
/// run between walls, like a corridor.
public enum TileStructure {
    /// Edge sockets.
    static let open = 0
    static let wall = 1
    static let path = 2

    /// Wall edges per cell (north 1, east 2, south 4, west 8). A wall edge is
    /// set in both cells that share it.
    ///
    /// - `canWall(cell, side)`: whether that edge may hold a wall (must
    ///   agree from both sides; edges facing outside the landscape never
    ///   do).
    /// - `weight(walls, path)`: how likely a cell's tile is, by its wall
    ///   edges and whether it is a path cell.
    public static func walls(plan: LandscapePlan, seed: Int, canWall: (Int, Int) -> Bool, weight: (UInt8, Bool) -> Double) -> [UInt8] {
        // Tiles: every (arms, walls) pair with no edge both; then a
        // wildcard for cells outside the landscape (boards, bands).
        var tiles: [WaveCollapse.Tile] = []
        var tileArms: [UInt8] = [], tileWalls: [UInt8] = []
        for arms in UInt8(0) ..< 16 {
            for walls in UInt8(0) ..< 16 where walls & arms == 0 {
                func socket(_ side: Int) -> Int {
                    let bit = UInt8(1) << UInt8(side)
                    return arms & bit != 0 ? path : walls & bit != 0 ? wall : open
                }
                tiles.append(WaveCollapse.Tile(north: socket(0), east: socket(1), south: socket(2), west: socket(3), weight: max(weight(walls, arms != 0), 0.0001)))
                tileArms.append(arms)
                tileWalls.append(walls)
            }
        }
        let wildcard = tiles.count
        tiles.append(WaveCollapse.Tile(north: WaveCollapse.any, east: WaveCollapse.any, south: WaveCollapse.any, west: WaveCollapse.any, weight: 1))

        func inside(_ cell: Int) -> Bool {
            plan.use[cell].isGround
        }
        // Precompute which edges may hold a wall.
        var wallable = [UInt8](repeating: 0, count: plan.use.count)
        for cell in plan.use.indices where inside(cell) {
            let c = cell % plan.columns, r = cell / plan.columns
            for side in 0 ..< 4 {
                let step = PathRouter.steps[side]
                guard let n = plan.index(c + step.x, r + step.y), inside(n), !plan.seam[cell], !plan.seam[n], canWall(cell, side) else {
                    continue
                }

                wallable[cell] |= 1 << UInt8(side)
            }
        }

        let wfc = WaveCollapse(tiles: tiles, columns: plan.columns, rows: plan.rows)
        let solved = wfc.solve(seed: seed) { cell, t in
            guard inside(cell) else {
                return t == wildcard
            }

            return t != wildcard && tileArms[t] == plan.arms[cell] && tileWalls[t] & ~wallable[cell] == 0
        }
        return solved.map { $0 == wildcard ? 0 : tileWalls[$0] }
    }
}
