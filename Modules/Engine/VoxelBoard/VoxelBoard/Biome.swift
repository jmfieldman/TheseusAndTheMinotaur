//
//  Biome.swift
//  Copyright © 2026 Theseus.
//

/// A biome's materials (`wall`, `cap`, `floorA`, … in the research biomes).
/// Colors are display RGB.
public struct BiomePalette: Sendable, Equatable {
    public var wall: Int
    public var cap: Int
    public var post: Int
    public var floorA: Int
    public var floorB: Int
    /// Under the floor tiles.
    public var under: Int
    public var plinth: Int
    /// The corridor floor outside the doors.
    public var path: Int?
    /// Entrance lantern color (the exit's is always gold).
    public var doorGlow: Int?
    /// Where the plinth starts (0 = the bottom of the volume).
    public var plinthBottom: Int?

    public init(wall: Int, cap: Int, post: Int, floorA: Int, floorB: Int, under: Int, plinth: Int, path: Int? = nil, doorGlow: Int? = nil, plinthBottom: Int? = nil) {
        self.wall = wall
        self.cap = cap
        self.post = post
        self.floorA = floorA
        self.floorB = floorB
        self.under = under
        self.plinth = plinth
        self.path = path
        self.doorGlow = doorGlow
        self.plinthBottom = plinthBottom
    }
}

/// A blocked tile, handed to ``Biome/blockerProps(_:tiles:)``.
public struct BlockedTile: Sendable {
    public var r: Int
    public var c: Int
    /// The tile's north-west voxel corner.
    public var x: Int
    public var z: Int
    /// No blocked neighbor.
    public var alone: Bool
}

/// What a biome's spill hook puts on a floor voxel near the board's edge.
public struct SpillVoxel: Sendable {
    public var color: Int
    public var glow: VoxelGlow

    public init(_ color: Int, _ glow: VoxelGlow = .off) {
        self.color = color
        self.glow = glow
    }
}

/// A themed world: materials, sky, and the hooks that dress a board.
///
/// The builder (``VoxelBoardBuilder``) lays out the shared structure every
/// biome has (plinth, floor, walls, doors, mechanics) and calls these hooks
/// for everything biome-specific. Every hook has a default, so a new biome
/// only writes what it changes. Mirrors the research biome objects in
/// `research/voxel-art/site/p3-biomes.js`.
public protocol Biome: Sendable {
    var id: String { get }
    var name: String { get }
    var palette: BiomePalette { get }
    var atmosphere: Atmosphere { get }

    /// The ground around the plinth.
    func terrain(_ ctx: BuildContext)
    /// One column of a blocked tile. `distance` is voxels to the nearest
    /// walkable floor, `edgeDistance` voxels to the plinth's outer edge.
    func blocker(_ ctx: BuildContext, x: Int, z: Int, distance: Double, edgeDistance: Int, alone: Bool)
    /// Props on blocked tiles, after every column is built.
    func blockerProps(_ ctx: BuildContext, tiles: [BlockedTile])
    /// A lamp at a plinth corner.
    func lamp(_ ctx: BuildContext, x: Int, z: Int)
    /// Props around the board.
    func decorate(_ ctx: BuildContext)
    /// Something lying on a floor voxel `distance` voxels from the board edge.
    func spill(_ ctx: BuildContext, x: Int, z: Int, distance: Int) -> SpillVoxel?
    func wallTint(_ ctx: BuildContext, x: Int, y: Int, z: Int, top: Bool, color: Int) -> Int
    func floorDetail(_ ctx: BuildContext, x: Int, z: Int, lx: Int, lz: Int, color: Int) -> Int
    func plinthTint(_ ctx: BuildContext, x: Int, y: Int, z: Int, color: Int) -> Int
    /// Below the plinth, for biomes that float (`plinthBottom`).
    func underside(_ ctx: BuildContext)
    /// One corridor cross-section voxel column outside a door; returns
    /// false to use the default (plinth under the path).
    func corridorBase(_ ctx: BuildContext, frame: DoorFrame, door: BoardDoor, a: Int, k: Int, s: Int) -> Bool
    /// The ground of a map between its levels, after terrain and paths
    /// (`docs/design/landscape-generator.md`). Maps only.
    func landscape(_ ctx: BuildContext, plan: LandscapePlan)
    /// One path tile of a map (16 × 16 voxels from `x0`, `z0`), leaving in
    /// the directions `arms` holds (north 1, east 2, south 4, west 8). Drawn
    /// before the landscape; reserve the voxels the landscape must keep
    /// off (`docs/design/landscape-generator.md#Paths`). Maps only.
    func pathTile(_ ctx: BuildContext, x0: Int, z0: Int, arms: UInt8)
}

public extension Biome {
    func terrain(_: BuildContext) {}
    func blocker(_ ctx: BuildContext, x: Int, z: Int, distance _: Double, edgeDistance _: Int, alone _: Bool) {
        for y in 0 ..< VoxelScale.floorY - 1 {
            ctx.vol.set(x, y, z, palette.under)
        }
    }

    func blockerProps(_: BuildContext, tiles _: [BlockedTile]) {}
    func lamp(_: BuildContext, x _: Int, z _: Int) {}
    func decorate(_: BuildContext) {}
    func spill(_: BuildContext, x _: Int, z _: Int, distance _: Int) -> SpillVoxel? {
        nil
    }

    func wallTint(_: BuildContext, x _: Int, y _: Int, z _: Int, top _: Bool, color: Int) -> Int {
        color
    }

    func floorDetail(_: BuildContext, x _: Int, z _: Int, lx _: Int, lz _: Int, color: Int) -> Int {
        color
    }

    func plinthTint(_: BuildContext, x _: Int, y _: Int, z _: Int, color: Int) -> Int {
        color
    }

    func underside(_: BuildContext) {}
    func landscape(_: BuildContext, plan _: LandscapePlan) {}

    /// A 6-voxel lane of the path color along the tile's arms, ragged at
    /// the sides, laid on the ground.
    func pathTile(_ ctx: BuildContext, x0: Int, z0: Int, arms: UInt8) {
        let t = VoxelScale.tile, lo = 5, hi = 11
        let color = palette.path ?? palette.floorB
        for lz in 0 ..< t {
            for lx in 0 ..< t {
                let lane = PathTiles.inLane(lx, lz, arms: arms, lo: lo, hi: hi)
                let x = x0 + lx, z = z0 + lz
                // Ragged: a voxel either side of the lane, sometimes.
                let edge = !lane && PathTiles.near(lx, lz, arms: arms, lo: lo, hi: hi) && VoxelNoise.hash(x, 3, z, ctx.seed) < 0.4
                guard lane || edge, x >= 0, z >= 0, x < ctx.sizeX, z < ctx.sizeZ, !ctx.inPlinth(x, z), ctx.reserved.insert(z * ctx.sizeX + x).inserted else {
                    continue
                }

                let g = max(ctx.ground(x, z), VoxelScale.floorY - 5)
                ctx.fill(x, z, 0, g, palette.under)
                ctx.vol.set(x, g, z, VoxelColor.jit(color, 0.08, VoxelNoise.hash(x, 5, z, ctx.seed)))
            }
        }
    }

    func corridorBase(_: BuildContext, frame _: DoorFrame, door _: BoardDoor, a _: Int, k _: Int, s _: Int) -> Bool {
        false
    }
}

/// Every biome the builder knows, by id, in roster order
/// (`docs/design/biomes.md`). Add a biome by appending it here.
public enum BiomeCatalog {
    public static let all: [any Biome] = [
        ShipwreckShore(), StoneLabyrinth(), DarkForest(), SunkenTemple(), Volcano(), FrozenPeaks(),
        BronzeWorkshop(), MarbleRuins(), Underworld(), SkyTerraces(), MinotaursSanctum(),
    ]

    public static func biome(id: String) -> (any Biome)? {
        all.first { $0.id == id }
    }

    /// The biome a level gets when nothing chose one.
    public static var fallback: any Biome {
        biome(id: "stone") ?? StoneLabyrinth()
    }
}
