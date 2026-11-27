//
//  BoardGeometry.swift
//  Copyright © 2026 Theseus.
//

import LevelModel
import simd

/// The board's coordinate spaces.
///
/// **Grid space** is the SDL prototype's: one tile is one unit, `y` is up,
/// the floor's top is `y = 0`, tile `(c, r)` covers `x ∈ [c, c+1]`,
/// `z ∈ [r, r+1]`, and `+z` is north. Everything procedural (walls, floor,
/// shadows, lighting, motion) is computed here so the SDL math ports as is.
///
/// **World space** is RealityKit's: the same with `z` negated, so north
/// points away from a camera that sits south of the board and east is
/// screen right.
public struct BoardGeometry: Equatable, Sendable {
    public let width: Int
    public let height: Int

    /// SDL constants (`SDL/src/render/diorama_gen.c:14-21`).
    public static let wallHeight: Float = 0.30
    public static let wallThickness: Float = 0.20
    public static let floorThickness: Float = 0.15

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// The center of a tile's top face in grid space. Tiles outside the
    /// grid (one step beyond a door) are allowed.
    public func center(x: Int, y: Int) -> SIMD3<Float> {
        SIMD3(Float(x) + 0.5, 0, Float(y) + 0.5)
    }

    public func center(_ tile: Tile) -> SIMD3<Float> {
        center(x: tile.x, y: tile.y)
    }

    /// The tile just outside a door, where Theseus enters from and escapes to.
    public func outside(_ door: Door) -> SIMD3<Float> {
        center(door.tile.moved(door.side))
    }

    /// The grid-space center of the whole board.
    public var boardCenter: SIMD3<Float> {
        SIMD3(Float(width) / 2, 0, Float(height) / 2)
    }

    /// A unit step in `direction`, in grid space.
    public static func offset(_ direction: Direction) -> SIMD3<Float> {
        SIMD3(Float(direction.dx), 0, Float(direction.dy))
    }

    /// Grid space to RealityKit world space.
    @inline(__always)
    public static func world(_ p: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(p.x, p.y, -p.z)
    }

    /// A grid-space rotation as a world-space rotation (mirroring `z`).
    @inline(__always)
    public static func world(_ q: simd_quatf) -> simd_quatf {
        simd_quatf(ix: -q.imag.x, iy: -q.imag.y, iz: q.imag.z, r: q.real)
    }
}
