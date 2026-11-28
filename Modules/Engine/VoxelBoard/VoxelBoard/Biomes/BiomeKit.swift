//
//  BiomeKit.swift
//  Copyright © 2026 Theseus.
//

/// Building blocks shared by biomes (`pit`, `lavaVoxel`, `waterVoxel` in
/// `research/voxel-art/site/p3-biomes.js:10-42`).
public enum BiomeKit {
    static let FY = VoxelScale.floorY

    static func hash(_ a: Int, _ b: Int, _ c: Int, _ s: Int = 0) -> Double {
        VoxelNoise.hash(a, b, c, s)
    }

    /// A blocked area cut into the floor: broken floor at the lip, rock
    /// stepping down, then a liquid (or nothing) at `level`, with optional
    /// islands. Every closure is optional; `rock` colors the walls when
    /// `wall` is nil.
    public struct Pit: Sendable {
        public var level: Int
        public var floor = 0
        public var rock = 0x6D685F
        public var slope = 1.8
        public var wall: (@Sendable (BuildContext, Int, Int, Int) -> Int)?
        public var lip: (@Sendable (BuildContext, Int, Int) -> Int)?
        public var stepTop: (@Sendable (BuildContext, Int, Int, Int) -> Int)?
        /// The island top height at a column, or nil for liquid.
        public var island: (@Sendable (BuildContext, Int, Int, Double) -> Int?)?
        public var islandTop: (@Sendable (BuildContext, Int, Int, Int) -> Int)?
        /// The liquid voxel at a column (nil leaves it empty).
        public var liquid: (@Sendable (BuildContext, Int, Int, Double) -> SpillVoxel?)?
        /// The animation channel of the liquid surface.
        public var liquidChannel: VoxelChannel = .ripple

        public init(level: Int) {
            self.level = level
        }

        /// Builds one column.
        public func column(_ ctx: BuildContext, _ x: Int, _ z: Int, _ d: Double) {
            let n = VoxelNoise.vnoise(x, z, 3, ctx.seed + 7)
            func wallColor(_ y: Int) -> Int {
                if let wall {
                    return wall(ctx, x, y, z)
                }
                return VoxelColor.jit(VoxelColor.jit(rock, 0.16, hash(x >> 2, y / 3, z >> 2, ctx.seed)), 0.05, hash(x, y, z))
            }
            enum Kind { case lip, step, island, liquid }
            let top: Int, kind: Kind
            if d < 1.5 {
                top = n < 0.35 ? FY - 3 : FY - 1
                kind = .lip
            } else if d < 4.5 {
                top = max(level + 1, FY - 2 - jsRound((d - 1.5) * slope + n * 2))
                kind = .step
            } else if let height = island?(ctx, x, z, d) {
                top = height
                kind = .island
            } else {
                top = level
                kind = .liquid
            }
            if floor < top {
                for y in floor ..< top {
                    ctx.vol.set(x, y, z, wallColor(y))
                }
            }
            switch kind {
            case .lip:
                ctx.vol.set(x, top, z, lip?(ctx, x, z) ?? VoxelColor.jit(VoxelColor.shade(ctx.palette.floorA, 0.85), 0.06, hash(x, 3, z)))

            case .liquid:
                if let voxel = liquid?(ctx, x, z, d) {
                    ctx.vol.set(x, top, z, voxel.color, voxel.glow, channel: liquidChannel)
                }

            case .island:
                ctx.vol.set(x, top, z, islandTop?(ctx, x, top, z) ?? wallColor(top))

            case .step:
                ctx.vol.set(x, top, z, stepTop?(ctx, x, top, z) ?? wallColor(top))
            }
        }
    }

    /// Molten rock: hotter streaks glow brighter.
    public static func lava(_ x: Int, _ z: Int, seed: Int) -> SpillVoxel {
        let ln = VoxelNoise.fbm(Double(x) * 1.3, Double(z), 10, seed + 2)
        let col = ln > 0.72 ? 0xFFD25A : ln > 0.55 ? 0xFF9A24 : ln > 0.4 ? 0xFF6A14 : 0xD8400E
        return SpillVoxel(VoxelColor.jit(col, 0.06, hash(x, 1, z)), ln > 0.74 ? .bright : .soft)
    }

    /// Water in three tones, with foam within `foamAt` voxels of the shore.
    public static func water(_ ctx: BuildContext, _ x: Int, _ z: Int, distance: Double?, palette: [Int], foamAt: Double? = nil) -> SpillVoxel {
        let n = VoxelNoise.fbm(Double(x) * 1.2, Double(z), 8, ctx.seed + 5)
        if let foamAt, let distance, distance < foamAt, hash(x, 2, z) < 0.5 {
            return SpillVoxel(0xE8F4F6)
        }
        let c = n > 0.66 ? palette[2] : n > 0.45 ? palette[1] : palette[0]
        let sparkle = (x * 3 + z * 2) % 17 == 0 && n > 0.5
        return SpillVoxel(sparkle ? VoxelColor.shade(palette[2], 1.12) : VoxelColor.jit(c, 0.03, hash(x, 1, z)))
    }
}
