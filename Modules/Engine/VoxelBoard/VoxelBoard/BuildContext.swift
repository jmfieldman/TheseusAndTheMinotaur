//
//  BuildContext.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel

/// A door in the boundary, in voxels (`ctx.doors` in the research).
public struct BoardDoor: Sendable {
    public var isExit: Bool
    public var side: Direction
    public var index: Int
    /// First and one-past-last voxel of the opening along the wall.
    public var span0: Int
    public var span1: Int
    /// The boundary line (voxel z for north/south doors, x for east/west).
    public var line: Int

    /// North and south doors run along x.
    public var horizontal: Bool {
        side == .north || side == .south
    }
}

/// Coordinates for building outward from a door (`doorFrame` in the
/// research): `a(s)` is the cross-wall coordinate `s` voxels outside the
/// board, `k` runs along the wall.
public struct DoorFrame: Sendable {
    public let door: BoardDoor
    /// -1 for north and west doors (outside is toward 0), +1 otherwise.
    public let direction: Int
    /// Voxels from the boundary to the volume's edge.
    public let length: Int

    public func a(_ s: Int) -> Int {
        direction > 0 ? door.line + s : door.line - 1 - s
    }

    /// World (x, z) of a cross/along pair.
    public func position(_ a: Int, _ k: Int) -> (x: Int, z: Int) {
        door.horizontal ? (k, a) : (a, k)
    }

    public func put(_ volume: inout VoxelVolume, _ a: Int, _ k: Int, _ y: Int, _ color: Int, _ glow: VoxelGlow = .off) {
        let p = position(a, k)
        volume.set(p.x, y, p.z, color, glow)
    }

    public func clear(_ volume: inout VoxelVolume, _ a: Int, _ k: Int, _ y: Int) {
        let p = position(a, k)
        volume.clear(p.x, y, p.z)
    }
}

/// Everything a build pass or biome hook can read and write
/// (the research's `ctx`). Coordinates are world voxels.
public final class BuildContext {
    public var vol: VoxelVolume
    public private(set) var plan: BoardPlan
    /// The biome building now: the map's own, or for the blended band at
    /// its bottom, briefly the zone below's (``with(biome:_:)``).
    public private(set) var biome: any Biome
    public let seed: Int
    public var rnd: VoxelRandom
    /// Board size in tiles (on a map: the level in focus).
    public private(set) var width: Int
    public private(set) var height: Int
    /// Volume size in voxels.
    public let sizeX: Int
    public let sizeY: Int
    public let sizeZ: Int
    /// The plinth (board plus a 4-voxel rim): x in `px0 ..< px1`, z in `pz0 ..< pz1`.
    /// On a map, the plinth of the level in focus.
    public private(set) var px0: Int
    public private(set) var px1: Int
    public private(set) var pz0: Int
    public private(set) var pz1: Int
    public private(set) var doors: [BoardDoor] = []
    /// Plinth corners where lamps stand.
    public private(set) var lampSpots: [(x: Int, z: Int)] = []
    public var lights: [VoxelLight] = []
    public var effects: [AmbientEffect] = []
    public var pieces: [VoxelPiece] = []

    // Blocked-tile fields, filled by the blockers pass.
    var blockMask: [UInt8] = []
    var blockDistance: [Float] = []
    var blockAlone: [UInt8] = []

    private(set) var marginWest: Int
    private(set) var marginNorth: Int

    /// A map (``MapBoardBuilder``): every level's plinth, so terrain sees the
    /// distance to the nearest one. Empty for a single board.
    private(set) var mapPlinths: [MapPlinth] = []
    /// Map columns kept free of props (paths).
    var reserved = Set<Int>()
    /// A map's path tiles (``MapBoardBuilder``), planned before the
    /// landscape.
    public internal(set) var mapPaths = PathTiles()

    struct MapPlinth {
        var x0, x1, z0, z1: Int

        func contains(_ x: Int, _ z: Int) -> Bool {
            x >= x0 && x < x1 && z >= z0 && z < z1
        }

        func distance(_ x: Int, _ z: Int) -> Int {
            max(x0 - x, x - (x1 - 1), z0 - z, z - (z1 - 1), 0)
        }
    }

    var isMap: Bool {
        !mapPlinths.isEmpty
    }

    public var palette: BiomePalette {
        biome.palette
    }

    /// `margins` defaults to the game's framing; the study used 26 voxels
    /// all round (`VoxelScale.margin`).
    init(plan: BoardPlan, biome: any Biome, seed: Int, margins: (west: Int, east: Int, north: Int, south: Int)? = nil) {
        self.plan = plan
        self.biome = biome
        self.seed = seed
        self.rnd = VoxelRandom(seed: seed &* 7 &+ 3)
        self.width = plan.width
        self.height = plan.height
        let margins = margins ?? VoxelFraming.margins(width: plan.width, height: plan.height)
        self.marginWest = margins.west
        self.marginNorth = margins.north
        self.sizeX = plan.width * VoxelScale.tile + margins.west + margins.east
        self.sizeZ = plan.height * VoxelScale.tile + margins.north + margins.south
        self.sizeY = VoxelScale.volumeHeight
        self.vol = VoxelVolume(sizeX, sizeY, sizeZ)
        self.px0 = margins.west - 4
        self.px1 = margins.west + plan.width * VoxelScale.tile + 4
        self.pz0 = margins.north - 4
        self.pz1 = margins.north + plan.height * VoxelScale.tile + 4

        placeDoorsAndLamps()
    }

    /// A map's context: `sizeX` × `sizeZ` voxels of ground around the
    /// levels' plinths (`plinths` in tiles: x, z of the north-west tile, and
    /// the level's size). Call ``focus(on:x:z:)`` before running a level's
    /// passes.
    init(map sizeX: Int, _ sizeZ: Int, plinths: [(x: Int, z: Int, width: Int, height: Int)], firstPlan: BoardPlan, biome: any Biome, seed: Int) {
        self.plan = firstPlan
        self.biome = biome
        self.seed = seed
        self.rnd = VoxelRandom(seed: seed &* 7 &+ 3)
        self.width = firstPlan.width
        self.height = firstPlan.height
        self.sizeX = sizeX
        self.sizeZ = sizeZ
        self.sizeY = VoxelScale.volumeHeight
        self.vol = VoxelVolume(sizeX, sizeY, sizeZ)
        self.marginWest = 0
        self.marginNorth = 0
        self.mapPlinths = plinths.map { p in
            let t = VoxelScale.tile
            return MapPlinth(x0: p.x * t - 4, x1: (p.x + p.width) * t + 4, z0: p.z * t - 4, z1: (p.z + p.height) * t + 4)
        }
        // No level in focus yet.
        self.px0 = -1
        self.px1 = -1
        self.pz0 = -1
        self.pz1 = -1
    }

    /// Map: makes `plan`, with its north-west tile at tile (`x`, `z`) of the
    /// map, the level the passes build.
    func focus(on plan: BoardPlan, x: Int, z: Int) {
        let t = VoxelScale.tile
        self.plan = plan
        width = plan.width
        height = plan.height
        marginWest = x * t
        marginNorth = z * t
        px0 = marginWest - 4
        px1 = marginWest + plan.width * t + 4
        pz0 = marginNorth - 4
        pz1 = marginNorth + plan.height * t + 4
        blockMask = []
        blockDistance = []
        blockAlone = []
        placeDoorsAndLamps()
    }

    /// Map: makes a bare rectangle of voxels (no level) the "plinth" that
    /// lamps and decorations gather around: the Crete map's biome podiums.
    func focus(x0: Int, z0: Int, x1: Int, z1: Int) {
        px0 = x0
        px1 = x1
        pz0 = z0
        pz1 = z1
        doors = []
        lampSpots = [(px0 - 9, pz0 - 9), (px1 + 3, pz0 - 9), (px0 - 9, pz1 + 3), (px1 + 3, pz1 + 3)].map { ($0.0 + 3, $0.1 + 3) }
    }

    private func placeDoorsAndLamps() {
        doors = []
        for spot in plan.doors {
            let horizontal = spot.side == .north || spot.side == .south
            let span0 = horizontal ? tx(spot.index) + 1 : tz(spot.index) + 1
            let line =
                switch spot.side {
                case .north: tz(0)
                case .south: tz(height)
                case .west: tx(0)
                case .east: tx(width)
                }
            doors.append(BoardDoor(isExit: spot.isExit, side: spot.side, index: spot.index, span0: span0, span1: span0 + VoxelScale.tile - 2, line: line))
        }
        lampSpots = [(px0 - 9, pz0 - 9), (px1 + 3, pz0 - 9), (px0 - 9, pz1 + 3), (px1 + 3, pz1 + 3)].map { ($0.0 + 3, $0.1 + 3) }
    }

    func applyBlockers(keepWalls: Bool) {
        plan.applyBlockers(keepWalls: keepWalls)
    }

    // MARK: Geometry

    /// Voxel x of a column's west edge.
    public func tx(_ c: Int) -> Int {
        marginWest + c * VoxelScale.tile
    }

    /// Voxel z of a row's north edge.
    public func tz(_ r: Int) -> Int {
        marginNorth + r * VoxelScale.tile
    }

    /// Inside the plinth (on a map: any level's).
    public func inPlinth(_ x: Int, _ z: Int) -> Bool {
        if isMap {
            return mapPlinths.contains { $0.contains(x, z) }
        }
        return inFocus(x, z)
    }

    /// Inside the plinth of the board (or the map level) being built.
    func inFocus(_ x: Int, _ z: Int) -> Bool {
        x >= px0 && x < px1 && z >= pz0 && z < pz1
    }

    /// Voxels outside the plinth (0 inside; on a map, the nearest level's).
    public func distPlinth(_ x: Int, _ z: Int) -> Int {
        if isMap {
            return mapPlinths.reduce(Int.max) { min($0, $1.distance(x, z)) }
        }
        return max(px0 - x, x - (px1 - 1), pz0 - z, z - (pz1 - 1), 0)
    }

    /// Whether a margin column is south of its plinth (toward the camera).
    func isSouth(_ x: Int, _ z: Int) -> Bool {
        guard isMap else {
            return z >= pz1
        }

        let nearest = mapPlinths.min { $0.distance(x, z) < $1.distance(x, z) }
        return nearest.map { z >= $0.z1 } ?? false
    }

    /// Whether (x, z) is in a door's corridor band outside the board.
    public func nearDoor(_ x: Int, _ z: Int, pad: Int = 4) -> Bool {
        doors.contains { d in
            let a = d.horizontal ? x : z
            let out =
                switch d.side {
                case .north: z < pz0 + 4
                case .south: z >= pz1 - 4
                case .west: x < px0 + 4
                case .east: x >= px1 - 4
                }
            return out && a >= d.span0 - 2 - pad && a < d.span1 + 2 + pad
        }
    }

    /// The top solid voxel of a column, at least 0.
    public func ground(_ x: Int, _ z: Int) -> Int {
        max(0, vol.top(x, z))
    }

    /// Prop spots around the plinth, `distance` voxels out every `step`
    /// voxels, on the named sides. South (camera-side) spots are for low
    /// props only.
    public func spots(step: Int, distance: Int, sides: Set<Direction>) -> [(x: Int, z: Int, side: Direction)] {
        var points: [(x: Int, z: Int, side: Direction)] = []
        func push(_ x: Int, _ z: Int, _ side: Direction) {
            guard x >= 4, z >= 4, x <= sizeX - 5, z <= sizeZ - 5, !nearDoor(x, z, pad: 6),
                  !lampSpots.contains(where: { abs($0.x - x) < 11 && abs($0.z - z) < 11 }),
                  !isMap || (!mapPlinths.contains { $0.distance(x, z) < 6 } && !reserved.contains(z * sizeX + x))
            else {
                return
            }

            points.append((x, z, side))
        }
        let half = Double(step) * 0.5
        if sides.contains(.north) {
            for x in stride(from: px0 + 4, to: px1 - 4, by: step) {
                push(x + Int(rnd.next() * half), pz0 - distance - Int(rnd.next() * 4), .north)
            }
        }
        if sides.contains(.south) {
            for x in stride(from: px0 + 4, to: px1 - 4, by: step) {
                push(x + Int(rnd.next() * half), pz1 + distance + Int(rnd.next() * 4), .south)
            }
        }
        if sides.contains(.west) {
            for z in stride(from: pz0 + 4, to: pz1 - 4, by: step) {
                push(px0 - distance - Int(rnd.next() * 4), z + Int(rnd.next() * half), .west)
            }
        }
        if sides.contains(.east) {
            for z in stride(from: pz0 + 4, to: pz1 - 4, by: step) {
                push(px1 + distance + Int(rnd.next() * 4), z + Int(rnd.next() * half), .east)
            }
        }
        return points
    }

    /// Calls `body(x, z, side, index, ground)` at each spot (`decorate`).
    public func decorate(step: Int, distance: Int, sides: Set<Direction>, _ body: (Int, Int, Direction, Int, Int) -> Void) {
        for (i, spot) in spots(step: step, distance: distance, sides: sides).enumerated() {
            body(spot.x, spot.z, spot.side, i, ground(spot.x, spot.z))
        }
    }

    /// Every margin column outside the plinth: `body(x, z, distance, isSouth)`.
    /// Runs `body` with `other` as the biome (its palette, its hooks).
    func with(biome other: any Biome, _ body: () -> Void) {
        let own = biome
        biome = other
        body()
        biome = own
    }

    public func forMargin(_ body: (Int, Int, Int, Bool) -> Void) {
        for z in 0 ..< sizeZ {
            for x in 0 ..< sizeX where !inPlinth(x, z) {
                body(x, z, distPlinth(x, z), isSouth(x, z))
            }
        }
    }

    /// Fills a column from `y0` to `y1` inclusive.
    public func fill(_ x: Int, _ z: Int, _ y0: Int, _ y1: Int, _ color: (Int) -> Int, _ glow: VoxelGlow = .off) {
        guard y0 <= y1 else {
            return
        }

        for y in y0 ... y1 {
            vol.set(x, y, z, color(y), glow)
        }
    }

    public func fill(_ x: Int, _ z: Int, _ y0: Int, _ y1: Int, _ color: Int, _ glow: VoxelGlow = .off) {
        fill(x, z, y0, y1, { _ in color }, glow)
    }

    // MARK: Blocked tiles

    private func blockIndex(_ x: Int, _ z: Int) -> Int? {
        guard !blockMask.isEmpty, inFocus(x, z) else {
            return nil
        }

        return (z - pz0) * (px1 - px0) + (x - px0)
    }

    /// Voxels from a blocked column to walkable floor (0 elsewhere).
    public func distAt(_ x: Int, _ z: Int) -> Double {
        guard let i = blockIndex(x, z), blockMask[i] != 0 else {
            return 0
        }

        return Double(blockDistance[i])
    }

    public func inBlock(_ x: Int, _ z: Int) -> Bool {
        blockIndex(x, z).map { blockMask[$0] != 0 } ?? false
    }

    public func aloneAt(_ x: Int, _ z: Int) -> Bool {
        blockIndex(x, z).map { blockAlone[$0] != 0 } ?? false
    }

    // MARK: Pieces, lights, effects

    public func addLight(x: Double, y: Double, z: Double, color: Int, intensity: Double, distance: Double) {
        lights.append(VoxelLight(x: x, y: y, z: z, color: color, intensity: intensity, distance: distance))
    }

    /// Builds a moving piece inside the given world box and keeps it.
    /// Returns the piece's index, or nil if nothing was drawn.
    @discardableResult
    public func addPiece(_ role: VoxelPiece.Role, x0: Int, y0: Int, z0: Int, w: Int, h: Int, d: Int, pivot: SIMD3<Float>? = nil, _ build: (inout VoxelVolume) -> Void) -> Int? {
        var canvas = VoxelVolume(w, h, d, origin: SIMD3(x0, y0, z0))
        build(&canvas)
        guard let cropped = canvas.cropped() else {
            return nil
        }

        pieces.append(VoxelPiece(role: role, volume: cropped, pivot: pivot))
        return pieces.count - 1
    }

    /// Adds an ambient effect, moving `piece` if given.
    @discardableResult
    public func addEffect(_ kind: String, piece: Int? = nil, position: SIMD3<Float>, parameters: [String: Float] = [:]) -> Int {
        effects.append(AmbientEffect(kind: kind, piece: piece, position: position, parameters: parameters))
        return effects.count - 1
    }

    /// Builds a prop as a piece moved by an ambient effect (a turning gear,
    /// a bobbing boat). Returns the effect's index.
    @discardableResult
    public func addAnimatedProp(_ kind: String, x0: Int, y0: Int, z0: Int, w: Int, h: Int, d: Int, pivot: SIMD3<Float>, parameters: [String: Float] = [:], _ build: (inout VoxelVolume) -> Void) -> Int? {
        let effect = effects.count
        guard let piece = addPiece(.ambient(effect), x0: x0, y0: y0, z0: z0, w: w, h: h, d: d, pivot: pivot, build) else {
            return nil
        }

        return addEffect(kind, piece: piece, position: pivot, parameters: parameters)
    }
}
