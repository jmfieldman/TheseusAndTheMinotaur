//
//  VoxelBoard.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel

/// The finished voxel scenery for one level: a static volume, the pieces
/// that move, the lights, the ambient effects, and the biome's sky.
///
/// It is built once from the level (``VoxelBoardBuilder``), saved next to
/// the level (``VoxelBoardFile``) and loaded as-is, so a level looks the
/// same for everyone, every time. Nothing here knows about rendering.
///
/// Voxel space: x east, y up, z south (toward the camera). A tile is
/// ``VoxelScale/tile`` voxels; tile (row 0, column 0) starts at ``boardOrigin``
/// and the walking surface is at y = ``VoxelScale/floorY``.
public struct VoxelBoard: Sendable, Equatable {
    /// Bumped when the builder's output for the same level changes.
    public static let generatorVersion = 5

    public var levelID: String
    /// A fingerprint of the level content the board was built from; a board
    /// whose fingerprint no longer matches its level is stale.
    public var levelFingerprint: UInt64
    public var generatorVersion: Int
    public var biomeID: String
    public var seed: Int
    public var width: Int
    public var height: Int
    /// Voxel x and z where the board's tiles begin.
    public var boardOrigin: SIMD2<Int>
    public var atmosphere: Atmosphere
    public var volume: VoxelVolume
    public var pieces: [VoxelPiece]
    public var lights: [VoxelLight]
    public var effects: [AmbientEffect]

    /// The voxel x of a column's west edge.
    public func tileX(_ c: Int) -> Int {
        boardOrigin.x + c * VoxelScale.tile
    }

    /// The voxel z of a row's north edge (row 0 is the north row).
    public func tileZ(_ r: Int) -> Int {
        boardOrigin.y + r * VoxelScale.tile
    }
}

/// Sizes shared by every builder (`research/voxel-art/site/p3-engine.js:5-7`).
public enum VoxelScale {
    /// Voxels per tile.
    public static let tile = 16
    /// The walking surface (the top floor voxel is `floorY - 1`).
    public static let floorY = 12
    public static let wallHeight = 6
    public static let boundaryHeight = 8
    public static let medusaHeight = 10
    /// The least scenery margin around the board, voxels (the study's).
    public static let margin = 26
    public static let volumeHeight = 84
    /// Gatepost height above the floor.
    public static let gateTop = floorY + boundaryHeight + 8
    public static let portcullisHeight = boundaryHeight
}

/// A moving part of the board, built as its own small volume.
public struct VoxelPiece: Sendable, Equatable {
    public enum Role: Sendable, Equatable {
        /// The spikes of a spike trap (rise and fall).
        case spikes(Tile)
        /// A weight plate's top (presses down).
        case plate(Tile)
        /// Bars on an edge a weight plate moves (sink into the floor).
        case linkedEdge(Edge)
        /// The entrance portcullis (rises behind Theseus).
        case entranceGate
        /// Scenery moved by an ``AmbientEffect`` (its index).
        case ambient(Int)
    }

    public var role: Role
    public var volume: VoxelVolume
    /// The point the piece turns about, in world voxels.
    public var pivot: SIMD3<Float>

    public init(role: Role, volume: VoxelVolume, pivot: SIMD3<Float>? = nil) {
        self.role = role
        self.volume = volume
        let center = SIMD3<Float>(Float(volume.origin.x) + Float(volume.sizeX) / 2, Float(volume.origin.y), Float(volume.origin.z) + Float(volume.sizeZ) / 2)
        self.pivot = pivot ?? center
    }
}

/// A point light (three.js `PointLight` with decay 1.1).
public struct VoxelLight: Sendable, Equatable {
    /// World voxels.
    public var position: SIMD3<Float>
    /// Display RGB.
    public var color: Int
    public var intensity: Float
    /// Cutoff distance, voxels.
    public var distance: Float

    public init(x: Double, y: Double, z: Double, color: Int, intensity: Double, distance: Double) {
        self.position = SIMD3(Float(x), Float(y), Float(z))
        self.color = color
        self.intensity = Float(intensity)
        self.distance = Float(distance)
    }
}

/// Something that moves on its own while a level is shown: a gear turning,
/// a bird circling, smoke rising. The renderer looks up `kind` in its effect
/// registry; unknown kinds are skipped, so boards built with new effects
/// still load in older builds.
public struct AmbientEffect: Sendable, Equatable {
    /// A registry key, like `"spin"` or `"bob"`.
    public var kind: String
    /// The ``VoxelPiece`` it moves, if any.
    public var piece: Int?
    /// Where it happens, in world voxels.
    public var position: SIMD3<Float>
    /// Kind-specific numbers (speed, radius, axis, …).
    public var parameters: [String: Float]

    public init(kind: String, piece: Int? = nil, position: SIMD3<Float>, parameters: [String: Float] = [:]) {
        self.kind = kind
        self.piece = piece
        self.position = position
        self.parameters = parameters
    }
}

/// The biome's sky and light (`sun`, `hemi`, `bg`, `vignette` in the
/// research biomes). Colors are display RGB.
public struct Atmosphere: Sendable, Equatable {
    public var background: Int
    public var vignette: Int
    public var vignetteAlpha: Float
    public var sunColor: Int
    public var sunIntensity: Float
    /// Toward the sun, voxel space (x east, y up, z south).
    public var sunDirection: SIMD3<Float>
    public var skyColor: Int
    public var groundColor: Int
    public var hemisphereIntensity: Float
    /// Bloom strength on bright glowing voxels.
    public var glow: Float

    public init(background: Int, vignette: Int, vignetteAlpha: Float, sunColor: Int, sunIntensity: Float, sunDirection: SIMD3<Float>, skyColor: Int, groundColor: Int, hemisphereIntensity: Float, glow: Float = 0.75) {
        self.background = background
        self.vignette = vignette
        self.vignetteAlpha = vignetteAlpha
        self.sunColor = sunColor
        self.sunIntensity = sunIntensity
        self.sunDirection = sunDirection
        self.skyColor = skyColor
        self.groundColor = groundColor
        self.hemisphereIntensity = hemisphereIntensity
        self.glow = glow
    }
}

extension Atmosphere: Codable {}

public extension Atmosphere {
    /// Part way from `a` to `b` (`t` in 0…1): colors mixed in display RGB,
    /// the sun's direction re-normalized. For the sky and light across a
    /// transition band on the climb.
    static func mixed(_ a: Atmosphere, _ b: Atmosphere, _ t: Float) -> Atmosphere {
        let t = min(max(t, 0), 1)
        guard t > 0 else {
            return a
        }

        guard t < 1 else {
            return b
        }

        func color(_ x: Int, _ y: Int) -> Int {
            var out = 0
            for shift in [16, 8, 0] {
                let p = Float((x >> shift) & 0xFF), q = Float((y >> shift) & 0xFF)
                out |= Int((p + (q - p) * t).rounded()) << shift
            }
            return out
        }
        func mix(_ x: Float, _ y: Float) -> Float {
            x + (y - x) * t
        }
        let sun = a.sunDirection + (b.sunDirection - a.sunDirection) * t
        let length = (sun * sun).sum().squareRoot()
        return Atmosphere(
            background: color(a.background, b.background),
            vignette: color(a.vignette, b.vignette),
            vignetteAlpha: mix(a.vignetteAlpha, b.vignetteAlpha),
            sunColor: color(a.sunColor, b.sunColor),
            sunIntensity: mix(a.sunIntensity, b.sunIntensity),
            sunDirection: length > 0 ? sun / length : b.sunDirection,
            skyColor: color(a.skyColor, b.skyColor),
            groundColor: color(a.groundColor, b.groundColor),
            hemisphereIntensity: mix(a.hemisphereIntensity, b.hemisphereIntensity),
            glow: mix(a.glow, b.glow),
        )
    }
}

extension VoxelLight: Codable {}

extension AmbientEffect: Codable {}

/// How the game frames a board, and the scenery margins that framing needs.
/// The world fills the screen: on a portrait phone the board fits the width
/// with room beside it; on a landscape TV it fits the height. It sits a
/// little above the middle, and the ground runs on until it fades into the
/// sky at the screen's edges. Margins depend only on the board's size, so a
/// saved board is the same on every device; they cover the tallest and
/// widest portrait phones and a 16:9 TV (decided 2026-11-28).
public enum VoxelFraming {
    /// Camera pitch below the horizon, degrees (the study's).
    public static let pitchDegrees: Double = 66
    /// Portrait screen shapes covered (height / width).
    public static let tallestAspect = 2.25
    public static let shortestAspect = 1.75
    /// Ground beside the board, tiles, when the board fits the width.
    public static let sideRoom = 1.0
    /// The share of the screen height the board may use (the rest is the
    /// HUD above and the controls below).
    public static let boardBand = 0.55
    /// Where the board's center sits, as a fraction of the screen from the top.
    public static let boardCenter = 0.44
    /// A landscape TV (height / width), and the share of its height the
    /// board may use (the TV's HUD is small: no on-screen controls).
    public static let landscapeAspect = 9.0 / 16.0
    public static let landscapeBand = 0.66

    /// The visible width, tiles, for a board on a screen of `aspect` (height
    /// / width) where the board may use `band` of the height.
    public static func viewWidth(width: Int, height: Int, aspect: Double, band: Double = boardBand) -> Double {
        let pitch = pitchDegrees * .pi / 180
        let boardTall = Double(height) * sin(pitch) + 0.3
        return max(Double(width) + 2 * sideRoom, boardTall / (band * aspect))
    }

    /// Scenery margins in voxels: (west, east, north, south).
    public static func margins(width: Int, height: Int) -> (west: Int, east: Int, north: Int, south: Int) {
        let tile = Double(VoxelScale.tile)
        let pitch = pitchDegrees * .pi / 180
        let landscape = viewWidth(width: width, height: height, aspect: landscapeAspect, band: landscapeBand)
        let side = (max(viewWidth(width: width, height: height, aspect: shortestAspect), landscape) - Double(width)) / 2 + 0.5
        // Ground visible top to bottom on the tallest phone (or the TV).
        let depth = max(viewWidth(width: width, height: height, aspect: tallestAspect) * tallestAspect, landscape * landscapeAspect) / sin(pitch)
        let north = boardCenter * depth - Double(height) / 2 + 1
        let south = (1 - boardCenter) * depth - Double(height) / 2 + 1
        func voxels(_ tiles: Double) -> Int {
            max(VoxelScale.margin, Int((tiles * tile).rounded(.up)))
        }
        return (voxels(side), voxels(side), voxels(north), voxels(south))
    }
}
