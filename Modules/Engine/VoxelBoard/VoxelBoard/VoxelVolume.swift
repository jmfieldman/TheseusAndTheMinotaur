//
//  VoxelVolume.swift
//  Copyright © 2026 Theseus.
//

/// How a voxel glows. Glowing voxels skip lighting and ambient occlusion
/// (`meshVolume` in `p3-engine.js`).
public enum VoxelGlow: UInt8, Sendable, CaseIterable {
    case off = 0
    /// A light source: drawn 2.6× bright so it blooms.
    case bright = 1
    /// Self-lit but not blooming (lava crust, embers).
    case soft = 2
}

/// A per-voxel animation channel, read by the board shader each frame:
/// cheap motion for many voxels at once (water, lava, foliage, flames).
/// Whole rigid props that move (gears, birds) are ``VoxelPiece``s instead.
/// New channels are added here and in `VoxelBoard.metal`; voxels on a
/// channel the shader doesn't know yet stay still.
public enum VoxelChannel: UInt8, Sendable, CaseIterable {
    case still = 0
    /// Light flicker on glowing voxels (lanterns, fire).
    case flicker = 1
    /// Gentle swell and shimmer on a liquid surface.
    case ripple = 2
    /// Sway that grows with height above the prop's base (leaves, reeds).
    case sway = 3
    /// Slow brightness churn (lava).
    case churn = 4
}

/// A dense voxel grid. Each cell packs color (`0xRRGGBB`, display RGB),
/// glow and animation channel into one `UInt32`; 0 is empty.
///
/// The builder API mirrors the research's `Volume` class so biome code
/// ports line for line. Out-of-range writes are ignored.
public struct VoxelVolume: Sendable, Equatable {
    public let sizeX: Int
    public let sizeY: Int
    public let sizeZ: Int
    /// World voxel coordinates of cell (0, 0, 0). Every coordinate argument
    /// is in world voxels, so a small piece volume takes the same calls as
    /// the board.
    public let origin: SIMD3<Int>
    public internal(set) var cells: [UInt32]
    /// Channel stamped on voxels written without an explicit one.
    public var paintChannel: VoxelChannel = .still

    @usableFromInline static let solidBit: UInt32 = 1 << 31

    public init(_ sizeX: Int, _ sizeY: Int, _ sizeZ: Int, origin: SIMD3<Int> = .zero) {
        self.sizeX = sizeX
        self.sizeY = sizeY
        self.sizeZ = sizeZ
        self.origin = origin
        self.cells = [UInt32](repeating: 0, count: sizeX * sizeY * sizeZ)
    }

    init(_ sizeX: Int, _ sizeY: Int, _ sizeZ: Int, origin: SIMD3<Int>, cells: [UInt32]) {
        precondition(cells.count == sizeX * sizeY * sizeZ)
        self.sizeX = sizeX
        self.sizeY = sizeY
        self.sizeZ = sizeZ
        self.origin = origin
        self.cells = cells
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.origin == b.origin && a.sizeX == b.sizeX && a.sizeY == b.sizeY && a.sizeZ == b.sizeZ && a.cells == b.cells
    }

    @inlinable
    public func contains(_ x: Int, _ y: Int, _ z: Int) -> Bool {
        let lx = x - origin.x, ly = y - origin.y, lz = z - origin.z
        return lx >= 0 && ly >= 0 && lz >= 0 && lx < sizeX && ly < sizeY && lz < sizeZ
    }

    /// The cell index of a world voxel (which must be inside).
    @inlinable
    public func index(_ x: Int, _ y: Int, _ z: Int) -> Int {
        ((y - origin.y) * sizeZ + (z - origin.z)) * sizeX + (x - origin.x)
    }

    /// The cell index of a local position.
    @inlinable
    public func localIndex(_ x: Int, _ y: Int, _ z: Int) -> Int {
        (y * sizeZ + z) * sizeX + x
    }

    @inlinable
    public static func pack(_ color: Int, glow: VoxelGlow, channel: VoxelChannel) -> UInt32 {
        solidBit | (UInt32(channel.rawValue & 31) << 26) | (UInt32(glow.rawValue & 3) << 24) | UInt32(color & 0xFFFFFF)
    }

    @inlinable
    public static func color(of cell: UInt32) -> Int {
        Int(cell & 0xFFFFFF)
    }

    @inlinable
    public static func glow(of cell: UInt32) -> VoxelGlow {
        VoxelGlow(rawValue: UInt8((cell >> 24) & 3)) ?? .off
    }

    @inlinable
    public static func channel(of cell: UInt32) -> UInt8 {
        UInt8((cell >> 26) & 31)
    }

    /// `start ..< start + length` clipped to the volume's extent on one axis
    /// (empty when the box lies wholly outside it).
    static func span(_ origin: Int, _ size: Int, _ start: Int, _ length: Int) -> Range<Int> {
        let lo = max(origin, start), hi = min(origin + size, start + length)
        return lo < hi ? lo ..< hi : lo ..< lo
    }

    public mutating func set(_ x: Int, _ y: Int, _ z: Int, _ color: Int, _ glow: VoxelGlow = .off, channel: VoxelChannel? = nil) {
        guard contains(x, y, z) else {
            return
        }

        cells[index(x, y, z)] = Self.pack(color, glow: glow, channel: channel ?? paintChannel)
    }

    /// Writes a raw packed cell (copying between volumes).
    public mutating func setCell(_ x: Int, _ y: Int, _ z: Int, _ cell: UInt32) {
        guard contains(x, y, z) else {
            return
        }

        cells[index(x, y, z)] = cell
    }

    public mutating func clear(_ x: Int, _ y: Int, _ z: Int) {
        guard contains(x, y, z) else {
            return
        }

        cells[index(x, y, z)] = 0
    }

    @inlinable
    public func solid(_ x: Int, _ y: Int, _ z: Int) -> Bool {
        contains(x, y, z) && cells[index(x, y, z)] != 0
    }

    /// The raw cell, or 0 outside the volume.
    @inlinable
    public func cell(_ x: Int, _ y: Int, _ z: Int) -> UInt32 {
        contains(x, y, z) ? cells[index(x, y, z)] : 0
    }

    /// The color at a voxel, or -1 when empty (the research's `get`).
    public func get(_ x: Int, _ y: Int, _ z: Int) -> Int {
        let cell = cell(x, y, z)
        return cell == 0 ? -1 : Self.color(of: cell)
    }

    public mutating func box(_ x0: Int, _ y0: Int, _ z0: Int, _ w: Int, _ h: Int, _ d: Int, _ color: Int, _ glow: VoxelGlow = .off) {
        guard w > 0, h > 0, d > 0 else {
            return
        }

        let packed = Self.pack(color, glow: glow, channel: paintChannel)
        for y in Self.span(origin.y, sizeY, y0, h) {
            for z in Self.span(origin.z, sizeZ, z0, d) {
                for x in Self.span(origin.x, sizeX, x0, w) {
                    cells[index(x, y, z)] = packed
                }
            }
        }
    }

    public mutating func box(_ x0: Int, _ y0: Int, _ z0: Int, _ w: Int, _ h: Int, _ d: Int, _ glow: VoxelGlow = .off, _ color: (Int, Int, Int) -> Int) {
        guard w > 0, h > 0, d > 0 else {
            return
        }

        for y in Self.span(origin.y, sizeY, y0, h) {
            for z in Self.span(origin.z, sizeZ, z0, d) {
                for x in Self.span(origin.x, sizeX, x0, w) {
                    cells[index(x, y, z)] = Self.pack(color(x, y, z), glow: glow, channel: paintChannel)
                }
            }
        }
    }

    public mutating func clearBox(_ x0: Int, _ y0: Int, _ z0: Int, _ w: Int, _ h: Int, _ d: Int) {
        guard w > 0, h > 0, d > 0 else {
            return
        }

        for y in Self.span(origin.y, sizeY, y0, h) {
            for z in Self.span(origin.z, sizeZ, z0, d) {
                for x in Self.span(origin.x, sizeX, x0, w) {
                    cells[index(x, y, z)] = 0
                }
            }
        }
    }

    /// The highest solid voxel in a column, or -1.
    public func top(_ x: Int, _ z: Int) -> Int {
        guard contains(x, origin.y, z) else {
            return -1
        }

        let column = index(x, origin.y, z)
        var y = sizeY - 1
        while y >= 0 {
            if cells[column + y * sizeZ * sizeX] != 0 {
                return y + origin.y
            }
            y -= 1
        }
        return -1
    }

    /// Runs `body` with every voxel it writes stamped with `channel`.
    public mutating func painting(_ channel: VoxelChannel, _ body: (inout VoxelVolume) -> Void) {
        let saved = paintChannel
        paintChannel = channel
        body(&self)
        paintChannel = saved
    }

    /// The smallest volume holding every solid voxel, or nil when empty.
    public func cropped() -> VoxelVolume? {
        var lo = SIMD3(Int.max, Int.max, Int.max), hi = SIMD3(Int.min, Int.min, Int.min)
        for y in 0 ..< sizeY {
            for z in 0 ..< sizeZ {
                for x in 0 ..< sizeX where cells[localIndex(x, y, z)] != 0 {
                    lo = pointwiseMin(lo, SIMD3(x, y, z))
                    hi = pointwiseMax(hi, SIMD3(x, y, z))
                }
            }
        }
        guard lo.x <= hi.x else {
            return nil
        }

        let size = hi &- lo &+ 1
        var out = VoxelVolume(size.x, size.y, size.z, origin: origin &+ lo)
        for y in 0 ..< size.y {
            for z in 0 ..< size.z {
                for x in 0 ..< size.x {
                    out.cells[out.localIndex(x, y, z)] = cells[localIndex(x + lo.x, y + lo.y, z + lo.z)]
                }
            }
        }
        return out
    }

    /// Number of solid voxels.
    public var solidCount: Int {
        cells.reduce(0) { $0 + ($1 == 0 ? 0 : 1) }
    }
}
