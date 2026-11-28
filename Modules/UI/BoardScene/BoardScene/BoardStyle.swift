//
//  BoardStyle.swift
//  Copyright © 2026 Theseus.
//

import simd

/// A biome's look for the board: palette, wall surface, floor and shadows.
/// Ported from the SDL biome configs (`SDL/assets/biomes/*.json`,
/// `SDL/src/data/biome_config.c`); only the fields the SDL renderer actually
/// read are kept. Colors are display RGB in 0…1.
public struct BoardStyle: Equatable, Sendable {
    public struct Palette: Equatable, Sendable {
        public var floorA: SIMD3<Float>
        public var floorB: SIMD3<Float>
        public var wall: SIMD3<Float>
        public var accent: SIMD3<Float>
        public var platformSide: SIMD3<Float>
    }

    /// The procedural wall slabs (`SDL/src/render/renderer.c:219-327`).
    public struct WallSurface: Equatable, Sendable {
        /// Slab width range along the wall (tiles).
        public var slabWidthMin: Float
        public var slabWidthMax: Float
        public var mortarWidth: Float
        public var mortarDarkness: Float
        public var bevelWidth: Float
        public var bevelDarkness: Float
        public var colorVariation: Float
        public var grainIntensity: Float
        public var grainScale: Float
        public var wear: Float
        public var gapColor: SIMD3<Float>
    }

    /// Baked shadows: walls on the floor, and blobs under actors.
    public struct Shadow: Equatable, Sendable {
        public var softness: Float
        public var pad: Float
        /// Toward the camera-right and camera-near, in grid (x, row) units.
        public var offset: SIMD2<Float>
        public var blurRadius: Float
        public var intensity: Float
        /// Blob footprint scale (actors only).
        public var scale: Float
    }

    public var name: String
    public var palette: Palette
    public var wall: WallSurface
    public var floorColorJitter: Float
    public var floorShadow: Shadow
    public var actorShadow: Shadow
    /// Door frame height in 0.1-tile blocks.
    public var doorFrameBlocks: Int
    public var edgeBorderDepth: Int

    /// Floor lightmap resolution, texels per tile.
    public static let shadowResolution = 32

    public static let stoneLabyrinth = BoardStyle(
        name: "stone_labyrinth",
        palette: Palette(floorA: [0.33, 0.31, 0.28], floorB: [0.44, 0.42, 0.38], wall: [0.50, 0.47, 0.40], accent: [0.75, 0.65, 0.25], platformSide: [0.22, 0.20, 0.18]),
        wall: WallSurface(slabWidthMin: 0.15, slabWidthMax: 0.30, mortarWidth: 0.06, mortarDarkness: 0.50, bevelWidth: 0.22, bevelDarkness: 0.12, colorVariation: 0.20, grainIntensity: 0.10, grainScale: 10, wear: 0.40, gapColor: [0.18, 0.14, 0.10]),
        floorColorJitter: 0.01,
        floorShadow: Shadow(softness: 0.1, pad: 0.04, offset: [0.05, -0.05], blurRadius: 4, intensity: 0.45, scale: 1),
        actorShadow: Shadow(softness: 0.1, pad: 0, offset: [0.05, -0.05], blurRadius: 4, intensity: 0.40, scale: 1.0),
        doorFrameBlocks: 4,
        edgeBorderDepth: 1,
    )

    public static let darkForest = BoardStyle(
        name: "dark_forest",
        palette: Palette(floorA: [0.20, 0.25, 0.15], floorB: [0.30, 0.36, 0.24], wall: [0.38, 0.36, 0.30], accent: [0.50, 0.55, 0.30], platformSide: [0.15, 0.18, 0.12]),
        wall: WallSurface(slabWidthMin: 0.25, slabWidthMax: 0.60, mortarWidth: 0.04, mortarDarkness: 0.35, bevelWidth: 0.15, bevelDarkness: 0.08, colorVariation: 0.25, grainIntensity: 0.12, grainScale: 5, wear: 0.25, gapColor: [0.12, 0.10, 0.06]),
        floorColorJitter: 0.015,
        floorShadow: Shadow(softness: 0.1, pad: 0.08, offset: [0.05, -0.05], blurRadius: 7, intensity: 0.35, scale: 1),
        actorShadow: Shadow(softness: 0.2, pad: 0, offset: [0.05, -0.05], blurRadius: 7, intensity: 0.30, scale: 1.1),
        doorFrameBlocks: 5,
        edgeBorderDepth: 2,
    )

    public static let mechanicalHalls = BoardStyle(
        name: "mechanical_halls",
        palette: Palette(floorA: [0.30, 0.30, 0.33], floorB: [0.37, 0.37, 0.40], wall: [0.48, 0.48, 0.52], accent: [0.65, 0.50, 0.20], platformSide: [0.22, 0.22, 0.25]),
        wall: WallSurface(slabWidthMin: 0.35, slabWidthMax: 0.50, mortarWidth: 0.02, mortarDarkness: 0.75, bevelWidth: 0.06, bevelDarkness: 0.05, colorVariation: 0.04, grainIntensity: 0.03, grainScale: 18, wear: 0, gapColor: [0.08, 0.08, 0.10]),
        floorColorJitter: 0.008,
        floorShadow: Shadow(softness: 0.1, pad: 0.08, offset: [0.05, -0.05], blurRadius: 3.5, intensity: 0.40, scale: 1),
        actorShadow: Shadow(softness: 0.1, pad: 0, offset: [0.05, -0.05], blurRadius: 3.5, intensity: 0.35, scale: 1.0),
        doorFrameBlocks: 4,
        edgeBorderDepth: 1,
    )

    public static let crystalCaverns = BoardStyle(
        name: "crystal_caverns",
        palette: Palette(floorA: [0.22, 0.28, 0.35], floorB: [0.28, 0.35, 0.42], wall: [0.35, 0.40, 0.50], accent: [0.50, 0.75, 0.90], platformSide: [0.15, 0.18, 0.22]),
        wall: WallSurface(slabWidthMin: 0.18, slabWidthMax: 0.35, mortarWidth: 0.04, mortarDarkness: 0.45, bevelWidth: 0.18, bevelDarkness: 0.10, colorVariation: 0.15, grainIntensity: 0.06, grainScale: 12, wear: 0.25, gapColor: [0.12, 0.15, 0.20]),
        floorColorJitter: 0.008,
        floorShadow: Shadow(softness: 0.15, pad: 0.08, offset: [0.05, -0.05], blurRadius: 7, intensity: 0.40, scale: 1),
        actorShadow: Shadow(softness: 0.2, pad: 0, offset: [0.05, -0.05], blurRadius: 7, intensity: 0.30, scale: 1.1),
        doorFrameBlocks: 4,
        edgeBorderDepth: 1,
    )

    /// Warm sandstone tuned for the watercolor look
    /// (`docs/assets/references/ref-watercolor-boxes.jpg`): a high-contrast
    /// cream and taupe checker, sandy tan walls, soft offset shadows. Not
    /// an SDL biome.
    public static let sandstone = BoardStyle(
        name: "sandstone",
        palette: Palette(floorA: [0.86, 0.79, 0.67], floorB: [0.60, 0.55, 0.48], wall: [0.80, 0.66, 0.46], accent: [0.95, 0.76, 0.22], platformSide: [0.42, 0.34, 0.26]),
        wall: WallSurface(slabWidthMin: 0.18, slabWidthMax: 0.32, mortarWidth: 0.06, mortarDarkness: 0.55, bevelWidth: 0.20, bevelDarkness: 0.14, colorVariation: 0.18, grainIntensity: 0.08, grainScale: 10, wear: 0.30, gapColor: [0.30, 0.22, 0.15]),
        floorColorJitter: 0.025,
        floorShadow: Shadow(softness: 0.5, pad: 0.05, offset: [0.08, -0.10], blurRadius: 6, intensity: 0.5, scale: 1),
        actorShadow: Shadow(softness: 0.5, pad: 0, offset: [0.07, -0.09], blurRadius: 6, intensity: 0.45, scale: 1.2),
        doorFrameBlocks: 4,
        edgeBorderDepth: 1,
    )

    public static let all: [BoardStyle] = [.sandstone, .stoneLabyrinth, .darkForest, .mechanicalHalls, .crystalCaverns]
}

/// The SDL lighting model (`SDL/src/render/lighting.c:11-28`,
/// `renderer.c:588-631`): ambient plus half-Lambert from one directional
/// light, plus point lights. No specular, no tone mapping. Directions are in
/// grid space (y up, +z north).
public enum SceneLighting {
    /// Toward the light: above, behind the board (north) and to the west.
    public static let direction = simd_normalize(SIMD3<Float>(-0.4, 0.8, 0.5))
    public static let color = SIMD3<Float>(0.90, 0.85, 0.75)
    public static let ambient = SIMD3<Float>(0.25, 0.27, 0.30)
    /// Clear color behind the board.
    public static let background = SIMD3<Float>(0.07, 0.07, 0.09)

    public struct PointLight: Equatable, Sendable {
        public var position: SIMD3<Float>
        public var color: SIMD3<Float>
        public var radius: Float
    }

    /// Half-Lambert factor for a grid-space normal.
    public static func halfLambert(_ normal: SIMD3<Float>) -> Float {
        simd_dot(normal, direction) * 0.5 + 0.5
    }

    /// `ambient * base + light * base * halfLambert`, plus point lights.
    public static func shade(_ base: SIMD3<Float>, normal: SIMD3<Float>, at position: SIMD3<Float>? = nil, points: [PointLight] = []) -> SIMD3<Float> {
        var lit = ambient * base + color * base * halfLambert(normal)
        if let position {
            for light in points {
                let toLight = light.position - position
                let distance = simd_length(toLight)
                guard distance < light.radius, distance > 0 else {
                    continue
                }

                let falloff = 1 - distance / light.radius
                lit += light.color * base * max(0, simd_dot(normal, toLight / distance)) * falloff * falloff
            }
        }
        return lit
    }
}
