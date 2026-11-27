//
//  BoardBake.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import simd

/// Everything the board needs, baked off the main thread at level load: the
/// static board (floor and walls) and the moving pieces (plate doors,
/// spikes, plates, the exit gate), each as a textured ``AtlasMesh``.
public struct BoardBake: Sendable {
    public struct LinkedWall: Sendable {
        public var tile: Int
        public var bit: UInt8
        /// World-space pivot on the floor; the mesh is relative to it.
        public var pivot: SIMD3<Float>
        public var mesh: AtlasMesh
    }

    public var board: AtlasMesh
    public var linkedWalls: [LinkedWall]
    /// One spike cluster around its tile center (world-space offsets).
    public var spike: AtlasMesh
    public var plate: AtlasMesh
    /// Bars that close the exit door after a win, relative to the door's
    /// floor midpoint.
    public var gate: AtlasMesh
    public var gatePivot: SIMD3<Float>

    /// Texture densities (texels per tile).
    static let wallDensity: Float = 64
    static let floorDensity = Float(BoardStyle.shadowResolution)
    static let trimDensity: Float = 64

    /// Raised spikes stand this far above the floor.
    public static let spikeTop: Float = 0.36
    static let spikeShaft: Float = 0.336
    static let spikeTip: Float = 0.168

    public static func make(_ stage: BoardStage, style: BoardStyle) -> BoardBake {
        let blueprint = BoardBlueprint.make(stage, style: style)
        let lights = blueprint.pointLights
        let lightmap = Lightmap(stage: stage, boxes: blueprint.boxes, shadow: style.floorShadow)

        // Static board.
        var builder = AtlasBuilder()
        addFloor(&builder, stage: stage, blueprint: blueprint, lightmap: lightmap, style: style, lights: lights)
        for box in blueprint.boxes {
            add(box, to: &builder, style: style, lights: lights)
        }
        let board = builder.bake()

        // Plate doors: wall slabs tinted toward the plate color.
        let linked = blueprint.linkedWalls.map { edge, box in
            var tinted = box
            tinted.color = simd_mix(box.color, SIMD3(0.50, 0.36, 0.70), SIMD3(repeating: 0.35))
            var wall = AtlasBuilder()
            add(tinted, to: &wall, style: style, lights: lights)
            let center = box.min + box.size / 2
            let pivot = BoardGeometry.world(SIMD3(center.x, 0, center.z))
            var mesh = wall.bake(maxWidth: 512)
            mesh.positions = mesh.positions.map { $0 - pivot }
            let a = stage.compiled.tileIndex(edge.tile)
            return LinkedWall(tile: a, bit: edge.side.bit, pivot: pivot, mesh: mesh)
        }

        let gate = gateMesh(stage, style: style)
        return BoardBake(board: board, linkedWalls: linked, spike: spikeMesh(lights: lights), plate: plateMesh(), gate: gate.mesh, gatePivot: gate.pivot)
    }

    // MARK: Floor

    private static func addFloor(_ builder: inout AtlasBuilder, stage: BoardStage, blueprint: BoardBlueprint, lightmap: Lightmap, style: BoardStyle, lights: [SceneLighting.PointLight]) {
        let w = Float(stage.level.width)
        let h = Float(stage.level.height)
        let colors = blueprint.floorColors
        builder.addQuad(origin: .zero, u: [w, 0, 0], v: [0, 0, h], normal: [0, 1, 0], texelsPerUnit: floorDensity, maxTexels: 4096) { p, n, _ in
            let c = min(max(Int(p.x), 0), colors[0].count - 1)
            let r = min(max(Int(p.z), 0), colors.count - 1)
            let tile = SIMD2(Float(c), Float(r))
            let offset = SIMD2(ShaderNoise.hash2d(tile), ShaderNoise.hash2d(tile + SIMD2(73, 157))) * 100
            let local = SIMD2(p.x - Float(c), p.z - Float(r))
            let wash = 0.93 + (1.03 - 0.93) * ShaderNoise.fbm((local + offset) * 6)
            let base = colors[r][c] * wash * lightmap.light(at: SIMD2(p.x, p.z))
            return SceneLighting.shade(base, normal: n, at: p, points: lights)
        }
        // The floor slab's sides.
        let depth = BoardGeometry.floorThickness
        let side = style.palette.platformSide
        let paint: FacePainter = { p, n, _ in SceneLighting.shade(side, normal: n, at: p, points: lights) }
        builder.addQuad(origin: [0, -depth, 0], u: [w, 0, 0], v: [0, depth, 0], normal: [0, 0, -1], texelsPerUnit: 4, painter: paint)
        builder.addQuad(origin: [w, -depth, h], u: [-w, 0, 0], v: [0, depth, 0], normal: [0, 0, 1], texelsPerUnit: 4, painter: paint)
        builder.addQuad(origin: [0, -depth, h], u: [0, 0, -h], v: [0, depth, 0], normal: [-1, 0, 0], texelsPerUnit: 4, painter: paint)
        builder.addQuad(origin: [w, -depth, 0], u: [0, 0, h], v: [0, depth, 0], normal: [1, 0, 0], texelsPerUnit: 4, painter: paint)
    }

    // MARK: Boxes

    static func add(_ box: BlueprintBox, to builder: inout AtlasBuilder, style: BoardStyle, lights: [SceneLighting.PointLight]) {
        switch box.surface {
        case let .wall(kind):
            builder.addBox(min: box.min, size: box.size, texelsPerUnit: wallDensity) { p, n, _ in
                let base = WallSurface.color(at: p, normal: n, box: box, kind: kind, style: style)
                return SceneLighting.shade(base, normal: n, at: p, points: lights)
            }

        case .trim:
            let seed = ShaderNoise.hash2d(SIMD2(box.min.x * 13.1 + box.min.y * 7.7, box.min.z * 17.3))
            builder.addBox(min: box.min, size: box.size, texelsPerUnit: trimDensity, minTexels: 8, maxTexels: 32) { p, n, uv in
                // The AO atlas's bevel and grain (`ao_baker.c:217-252`).
                let edge = min(uv.x, 1 - uv.x, uv.y, 1 - uv.y)
                let bevel = 1 - 0.12 * (1 - Ease.smoothstep(0, 0.15, edge))
                let grain = 1 - 0.06 * (ShaderNoise.hash2d(uv * 32 + SIMD2(seed * 97, n.x * 3 + n.z * 5 + n.y * 7)) * 2 - 1)
                return SceneLighting.shade(box.color * bevel * grain, normal: n, at: p, points: lights)
            }

        case .flat:
            builder.addBox(min: box.min, size: box.size, texelsPerUnit: 8) { p, n, _ in
                SceneLighting.shade(box.color, normal: n, at: p, points: lights)
            }
        }
    }

    // MARK: Moving pieces

    private static func spikeMesh(lights: [SceneLighting.PointLight]) -> AtlasMesh {
        var builder = AtlasBuilder()
        let steel = SIMD3<Float>(0.62, 0.64, 0.68)
        let half: Float = 0.03
        for pip in SpikeLayout.pips {
            let base = SIMD3(pip.x - half, 0, pip.y - half)
            builder.addBox(min: base, size: SIMD3(2 * half, spikeShaft, 2 * half), texelsPerUnit: 8) { _, n, _ in
                SceneLighting.shade(steel, normal: n, at: nil)
            }
            let apex = SIMD3(pip.x, spikeShaft + spikeTip, pip.y)
            let corners = [SIMD3(pip.x - half, spikeShaft, pip.y - half), SIMD3(pip.x + half, spikeShaft, pip.y - half), SIMD3(pip.x + half, spikeShaft, pip.y + half), SIMD3(pip.x - half, spikeShaft, pip.y + half)]
            for i in 0 ..< 4 {
                let a = corners[i]
                let b = corners[(i + 1) % 4]
                let mid = (a + b) / 2
                let outward = simd_normalize(SIMD3(mid.x - pip.x, 0, mid.z - pip.y))
                let normal = simd_normalize(outward * spikeTip + SIMD3(0, half, 0))
                builder.addTriangle(a, b, apex, normal: normal, color: SceneLighting.shade(steel, normal: normal))
            }
        }
        // Built around the tile center at the origin, top at `spikeTop`.
        var mesh = builder.bake(maxWidth: 256)
        let lift = spikeTop - (spikeShaft + spikeTip)
        mesh.positions = mesh.positions.map { $0 + SIMD3(0, lift, 0) }
        return mesh
    }

    private static func plateMesh() -> AtlasMesh {
        var builder = AtlasBuilder()
        let color = SIMD3<Float>(0.50, 0.36, 0.70)
        builder.addBox(min: [-0.35, 0, -0.35], size: [0.70, 0.03, 0.70], texelsPerUnit: trimDensity, minTexels: 8, maxTexels: 32) { _, n, uv in
            let edge = min(uv.x, 1 - uv.x, uv.y, 1 - uv.y)
            let bevel = 1 - 0.18 * (1 - Ease.smoothstep(0, 0.12, edge))
            return SceneLighting.shade(color * bevel, normal: n, at: nil)
        }
        return builder.bake(maxWidth: 256)
    }

    private static func gateMesh(_ stage: BoardStage, style: BoardStyle) -> (mesh: AtlasMesh, pivot: SIMD3<Float>) {
        let door = stage.level.exit
        let center = stage.geometry.center(door.tile) + BoardGeometry.offset(door.side) * 0.5
        let along: SIMD3<Float> = door.side == .north || door.side == .south ? [1, 0, 0] : [0, 0, 1]
        let iron = SIMD3<Float>(0.24, 0.22, 0.20)
        let height = Float(style.doorFrameBlocks) * 0.1 - 0.06
        var builder = AtlasBuilder()
        for i in 0 ..< 4 {
            let offset = -0.3 + 0.2 * Float(i)
            let p = center + along * offset - SIMD3(0.025, 0, 0.025)
            builder.addBox(min: p, size: [0.05, height, 0.05], texelsPerUnit: 8) { q, n, _ in
                SceneLighting.shade(iron, normal: n, at: q)
            }
        }
        let rail = center - along * 0.4 + SIMD3(0, height * 0.55, 0) - (SIMD3(1, 0, 1) - along) * 0.03
        builder.addBox(min: rail, size: along * 0.8 + (SIMD3(1, 0, 1) - along) * 0.06 + SIMD3(0, 0.05, 0), texelsPerUnit: 8) { q, n, _ in
            SceneLighting.shade(iron, normal: n, at: q)
        }
        var mesh = builder.bake(maxWidth: 256)
        let pivot = BoardGeometry.world(center)
        mesh.positions = mesh.positions.map { $0 - pivot }
        return (mesh, pivot)
    }
}

// MARK: - Wall surface

/// The SDL wall shader, run per texel (`SDL/src/render/renderer.c:219-327`)
/// with the baked vertex gradient (`voxel_mesh.c:329-349`): full-height
/// slabs of jittered width along each wall, mortar gaps, worn bevels,
/// per-slab color variation and grain.
enum WallSurface {
    static func color(at p: SIMD3<Float>, normal n: SIMD3<Float>, box: BlueprintBox, kind: BlueprintBox.WallKind, style: BoardStyle) -> SIMD3<Float> {
        let wall = style.wall
        let base = box.color * gradient(y: p.y, normal: n, box: box, softness: style.floorShadow.softness)
        let isTop = n.y > 0.5
        let alongX = kind != .vertical
        let worldUV: SIMD2<Float> = isTop ? (alongX ? SIMD2(p.x, p.z) : SIMD2(p.z, p.x)) : (alongX ? SIMD2(p.x, p.y) : SIMD2(p.z, p.y))
        let grainOf: (SIMD2<Float>) -> Float = { offset in
            ShaderNoise.fbm((worldUV + offset) * wall.grainScale)
        }

        if kind == .corner {
            return base * (1 - wall.grainIntensity + 2 * wall.grainIntensity * grainOf(.zero))
        }

        let segment = alongX ? box.size.x : box.size.z
        let local = min(max(alongX ? p.x - box.min.x : p.z - box.min.z, 0), segment)
        let average = (wall.slabWidthMin + wall.slabWidthMax) / 2
        let count = max(1, (segment / average + 0.5).rounded(.down))
        let width = segment / count
        let seed = (worldUV.x - local) * 17.3
        let jitter = width * 0.35
        func boundary(_ i: Float) -> Float {
            if i <= 0 {
                return 0
            }
            if i >= count {
                return segment
            }
            return i * width + (ShaderNoise.hash2d(SIMD2(i, seed)) - 0.5) * 2 * jitter
        }
        var column = min(max((local / width).rounded(.down), 0), count - 1)
        if local < boundary(column) {
            column -= 1
        } else if local >= boundary(column + 1) {
            column += 1
        }
        column = min(max(column, 0), count - 1)
        let left = boundary(column)
        let right = boundary(column + 1)
        let x = right > left ? (local - left) / (right - left) : 0.5
        var edge = min(x, 1 - x) * 2
        if wall.wear > 0 {
            edge = Ease.clamp01(edge + (ShaderNoise.fbm(worldUV * 30) * 2 - 1) * wall.wear * 0.15)
        }
        let gap = (1 - Ease.smoothstep(0, wall.mortarWidth, edge)) * wall.mortarDarkness
        let wornBevel = wall.bevelWidth + wall.wear * 0.15
        let bevel = (1 - Ease.smoothstep(0, wornBevel, edge)) * wall.bevelDarkness
        let rim = -0.06 + (0.08 + 0.06) * Ease.clamp01(worldUV.y / BoardGeometry.wallHeight)
        let highlight = 1 + (1 - Ease.smoothstep(0, wornBevel * 1.5, edge)) * rim * wall.wear
        let slab = SIMD2(column, seed)
        let variation = 1 + (ShaderNoise.hash2d(slab + SIMD2(42, 17)) - 0.5) * wall.colorVariation
        let grainOffset = SIMD2(ShaderNoise.hash2d(slab), ShaderNoise.hash2d(slab + SIMD2(73, 157))) * 7
        let grain = 1 - wall.grainIntensity + 2 * wall.grainIntensity * grainOf(grainOffset)
        let mixed = simd_mix(base, wall.gapColor, SIMD3(repeating: Ease.clamp01(gap + bevel)))
        return mixed * highlight * variation * grain
    }

    /// The darkening baked into wall vertices: a seam where the wall meets the
    /// floor and a slightly darker top, interpolated linearly up each side.
    static func gradient(y: Float, normal: SIMD3<Float>, box: BlueprintBox, softness s: Float) -> Float {
        let h = BoardGeometry.wallHeight
        func value(_ y: Float) -> Float {
            let seam = Ease.smoothstep(0, h * (0.12 + 0.28 * s), y)
            let seamFloor = 0.60 + 0.22 * s
            let top = Ease.smoothstep(h, h * (0.90 - 0.10 * s), y)
            let topFloor = 0.88 + 0.06 * s
            return (seamFloor + (1 - seamFloor) * seam) * (topFloor + (1 - topFloor) * top)
        }
        let y0 = box.min.y
        let y1 = box.max.y
        if normal.y > 0.5 {
            return value(y1)
        }
        let t = box.size.y > 0 ? Ease.clamp01((y - y0) / box.size.y) : 0
        return value(y0) + (value(y1) - value(y0)) * t
    }
}

// MARK: - Lightmap

/// Wall and object shadows on the floor (`SDL/src/render/floor_lightmap.c`):
/// every caster stamps a padded, offset rectangle (darkest wins, weighted by
/// height), then a Gaussian blur.
struct Lightmap {
    let resolution: Int
    let width: Int
    let height: Int
    /// Light per texel, 0…1 (1 = unshadowed).
    private(set) var light: [Float]

    init(stage: BoardStage, boxes: [BlueprintBox], shadow: BoardStyle.Shadow) {
        let res = BoardStyle.shadowResolution
        self.resolution = res
        self.width = stage.level.width * res
        self.height = stage.level.height * res
        var dark = [Float](repeating: 0, count: width * height)
        for box in boxes where box.castsShadow && box.size.y >= 0.01 {
            let weight = min(box.size.y / BoardGeometry.wallHeight, 1) * shadow.intensity
            let x0 = box.min.x - shadow.pad + shadow.offset.x
            let x1 = box.max.x + shadow.pad + shadow.offset.x
            let z0 = box.min.z - shadow.pad + shadow.offset.y
            let z1 = box.max.z + shadow.pad + shadow.offset.y
            let i0 = max(Int((x0 * Float(res) - 0.5).rounded(.up)), 0)
            let i1 = min(Int((x1 * Float(res) - 0.5).rounded(.down)), width - 1)
            let j0 = max(Int((z0 * Float(res) - 0.5).rounded(.up)), 0)
            let j1 = min(Int((z1 * Float(res) - 0.5).rounded(.down)), height - 1)
            guard i0 <= i1, j0 <= j1 else {
                continue
            }

            for j in j0 ... j1 {
                for i in i0 ... i1 {
                    dark[j * width + i] = max(dark[j * width + i], weight)
                }
            }
        }
        let sigma = shadow.softness * shadow.blurRadius
        if sigma >= 0.5 {
            dark = Self.blur(dark, width: width, height: height, sigma: sigma)
        }
        self.light = dark.map { 1 - $0 }
    }

    /// The light at a grid-space floor point (nearest texel).
    func light(at p: SIMD2<Float>) -> Float {
        let i = min(max(Int(p.x * Float(resolution)), 0), width - 1)
        let j = min(max(Int(p.y * Float(resolution)), 0), height - 1)
        return light[j * width + i]
    }

    /// Separable Gaussian, clamped at the edges.
    static func blur(_ values: [Float], width: Int, height: Int, sigma: Float) -> [Float] {
        let radius = min(Int((2 * sigma).rounded(.up)), 32)
        let kernel = (-radius ... radius).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
        let total = kernel.reduce(0, +)
        let weights = kernel.map { $0 / total }
        var pass = values
        for j in 0 ..< height {
            for i in 0 ..< width {
                var sum: Float = 0
                for k in -radius ... radius {
                    sum += values[j * width + min(max(i + k, 0), width - 1)] * weights[k + radius]
                }
                pass[j * width + i] = sum
            }
        }
        var result = pass
        for j in 0 ..< height {
            for i in 0 ..< width {
                var sum: Float = 0
                for k in -radius ... radius {
                    sum += pass[min(max(j + k, 0), height - 1) * width + i] * weights[k + radius]
                }
                result[j * width + i] = sum
            }
        }
        return result
    }
}
