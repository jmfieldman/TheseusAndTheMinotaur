//
//  BoardGeometry.swift
//  Copyright © 2026 Theseus.
//

import LevelModel
import simd

/// Where things sit in the 3D scene. One tile is one world unit; the board
/// is centered on the origin with its floor's top at `y = 0`. East is `+x`
/// and north is `-z`, so with the camera south of the board looking north,
/// north is up the screen (as in the editor).
public struct BoardGeometry: Equatable, Sendable {
    public let width: Int
    public let height: Int

    /// Wall height, about a third of a tile so walls never hide actors
    /// (`docs/design/visual-style.md#Geometry`).
    public static let wallHeight: Float = 0.34
    public static let wallThickness: Float = 0.12

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// The center of a tile's top face. Tiles outside the grid (one step
    /// beyond a door) are allowed.
    public func center(x: Int, y: Int) -> SIMD3<Float> {
        SIMD3(Float(x) - Float(width - 1) / 2, 0, Float(height - 1) / 2 - Float(y))
    }

    public func center(_ tile: Tile) -> SIMD3<Float> {
        center(x: tile.x, y: tile.y)
    }

    /// The tile just outside a door, where Theseus enters from and escapes to.
    public func outside(_ door: Door) -> SIMD3<Float> {
        center(door.tile.moved(door.side))
    }

    /// The midpoint of a tile's side, on the floor.
    public func edgeCenter(_ tile: Tile, side: Direction) -> SIMD3<Float> {
        center(tile) + Self.offset(side) * 0.5
    }

    /// A unit step in `direction`, in world space.
    public static func offset(_ direction: Direction) -> SIMD3<Float> {
        SIMD3(Float(direction.dx), 0, -Float(direction.dy))
    }
}
