//
//  VoxelMesher.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import simd

/// A meshed volume with its light baked in, ready for a renderer.
///
/// Positions are world voxels. Each vertex color packs display-encoded
/// (sRGB) lit color in RGB and the glow in alpha (255 none, 128 soft, 0
/// bright), so one byte per channel keeps dark tones smooth; the shader
/// decodes it and adds the glow gain. `extras` carries the animation
/// channel (x) and a per-voxel phase in `0 ..< 1` (y).
public struct VoxelMesh: Sendable {
    public var positions: [SIMD3<Float>] = []
    public var colors: [UInt32] = []
    public var extras: [SIMD2<Float>] = []
    public var indices: [UInt32] = []
    public var faceCount = 0
    public var boundsMin = SIMD3<Float>(repeating: .infinity)
    public var boundsMax = SIMD3<Float>(repeating: -.infinity)

    public var isEmpty: Bool {
        indices.isEmpty
    }

    public init() {}
}

/// The lights a mesh is baked under: the biome's sun and sky plus the
/// board's point lights, as in the study's three.js scene (Lambert
/// materials, no tone mapping, sun shadows).
public struct VoxelLighting: Sendable {
    public var sunDirection: SIMD3<Float>
    /// Linear color × intensity.
    public var sun: SIMD3<Float>
    public var sky: SIMD3<Float>
    public var ground: SIMD3<Float>
    public var points: [(position: SIMD3<Float>, color: SIMD3<Float>, distance: Float)]

    public init(atmosphere: Atmosphere, lights: [VoxelLight]) {
        self.sunDirection = simd_normalize(atmosphere.sunDirection)
        self.sun = VoxelColor.linear(atmosphere.sunColor) * atmosphere.sunIntensity
        self.sky = VoxelColor.linear(atmosphere.skyColor) * atmosphere.hemisphereIntensity
        self.ground = VoxelColor.linear(atmosphere.groundColor) * atmosphere.hemisphereIntensity
        self.points = lights.map { ($0.position, VoxelColor.linear($0.color) * $0.intensity, $0.distance) }
    }
}

/// Culled-face meshing with per-vertex ambient occlusion (`meshVolume` in
/// `p3-engine.js`), plus baked lighting: a hemisphere sky, the sun with
/// voxel ray-traced shadows (softened over each vertex's four cells), and
/// point lights. The board never moves, so baking it once gives the
/// study's look without real-time shadows.
public struct VoxelMesher {
    /// Ambient occlusion by number of open neighbors (0…3).
    static let occlusion: [Float] = [0.42, 0.62, 0.82, 1.0]

    struct Face {
        let normal: SIMD3<Int>
        let corners: [SIMD3<Int>]
        /// Per corner: side 1, side 2, diagonal (offsets from the voxel).
        let aoCells: [(SIMD3<Int>, SIMD3<Int>, SIMD3<Int>)]
    }

    static let faces: [Face] = {
        var faces: [Face] = []
        for axis in 0 ..< 3 {
            for sign in [1, -1] {
                let u = (axis + 1) % 3, v = (axis + 2) % 3
                var normal = SIMD3<Int>.zero
                normal[axis] = sign
                let ks = sign > 0 ? [(0, 0), (1, 0), (1, 1), (0, 1)] : [(0, 0), (0, 1), (1, 1), (1, 0)]
                var corners: [SIMD3<Int>] = []
                var ao: [(SIMD3<Int>, SIMD3<Int>, SIMD3<Int>)] = []
                for (ku, kv) in ks {
                    var p = SIMD3<Int>.zero
                    p[axis] = sign > 0 ? 1 : 0
                    p[u] = ku
                    p[v] = kv
                    corners.append(p)
                    let su = ku != 0 ? 1 : -1, sv = kv != 0 ? 1 : -1
                    var s1 = normal, s2 = normal, cc = normal
                    s1[u] += su
                    s2[v] += sv
                    cc[u] += su
                    cc[v] += sv
                    ao.append((s1, s2, cc))
                }
                faces.append(Face(normal: normal, corners: corners, aoCells: ao))
            }
        }
        return faces
    }()

    public let lighting: VoxelLighting
    /// The volume shadows are traced through (the board).
    public let occluder: VoxelVolume
    private let shared: MeshShared

    /// A second light that takes over across a range of z: the sky and sun
    /// of the zone below, across a climb segment's transition band, so the
    /// band's last row is lit exactly like the segment below it.
    public struct Blend: Sendable {
        /// The lighting at `z1` and beyond (its point lights are ignored;
        /// the mesher's own are used throughout).
        public var lighting: VoxelLighting
        /// World voxels: `lighting` starts to mix in at `z0` and has fully
        /// taken over at `z1`.
        public var z0: Float
        public var z1: Float

        public init(lighting: VoxelLighting, z0: Float, z1: Float) {
            self.lighting = lighting
            self.z0 = z0
            self.z1 = z1
        }
    }

    public init(lighting: VoxelLighting, occluder: VoxelVolume, blend: Blend? = nil) {
        self.lighting = lighting
        self.occluder = occluder
        self.shared = MeshShared(lighting: lighting, occluder: occluder, blend: blend.map { ($0, MeshShared(lighting: $0.lighting, occluder: occluder, blend: nil)) })
    }

    /// sRGB byte → linear, and linear (4096 steps) → sRGB byte.
    static let toLinear: [Float] = (0 ..< 256).map { i in
        let c = Float(i) / 255
        return c < 0.04045 ? c * 0.077_399_38 : powf(c * 0.947_867_3 + 0.052_132_7, 2.4)
    }

    static let encodeSteps = 4096
    static let toDisplay: [UInt8] = (0 ... encodeSteps).map { i in
        let v = Float(i) / Float(encodeSteps)
        let s = v < 0.003_130_8 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055
        return UInt8(max(0, min(255, (s * 255).rounded())))
    }

    /// Meshes `volume` (the board itself, or a piece lit as if it stood on
    /// the board), in parallel slabs along z.
    public func mesh(_ volume: VoxelVolume, ambientOcclusion: Bool = true, shadows: Bool = true) -> VoxelMesh {
        let slabs = max(1, min(volume.sizeZ / 8, ProcessInfo.processInfo.activeProcessorCount * 2))
        let results = SlabResults(count: slabs)
        let sizeZ = volume.sizeZ
        let shared = shared
        volume.cells.withUnsafeBufferPointer { buffer in
            let cells = CellPointer(base: buffer.baseAddress)
            let geometry = SlabGeometry(size: SIMD3(volume.sizeX, volume.sizeY, volume.sizeZ), origin: volume.origin, ambientOcclusion: ambientOcclusion, shadows: shadows)
            DispatchQueue.concurrentPerform(iterations: slabs) { i in
                let z0 = sizeZ * i / slabs, z1 = sizeZ * (i + 1) / slabs
                results.store(shared.meshSlab(cells, geometry, z: z0 ..< z1), at: i)
            }
        }
        var out = VoxelMesh()
        for part in results.all {
            let base = UInt32(out.positions.count)
            out.positions += part.positions
            out.colors += part.colors
            out.extras += part.extras
            out.indices += part.indices.map { $0 + base }
            out.faceCount += part.faceCount
            out.boundsMin = simd_min(out.boundsMin, part.boundsMin)
            out.boundsMax = simd_max(out.boundsMax, part.boundsMax)
        }
        return out
    }

    /// Packs linear RGB as display-encoded bytes (R in the low byte).
    static func encode(_ linear: SIMD3<Float>) -> UInt32 {
        let steps = Float(encodeSteps)
        let scaled = simd_clamp(linear, .zero, .one) * steps
        let r = UInt32(toDisplay[Int(scaled.x + 0.5)]), g = UInt32(toDisplay[Int(scaled.y + 0.5)]), b = UInt32(toDisplay[Int(scaled.z + 0.5)])
        return r | (g << 8) | (b << 16)
    }
}

struct CellPointer: @unchecked Sendable {
    let base: UnsafePointer<UInt32>?
}

struct SlabGeometry: Sendable {
    let size: SIMD3<Int>
    let origin: SIMD3<Int>
    let ambientOcclusion: Bool
    let shadows: Bool
}

/// Everything the parallel slabs read, in flat buffers so the inner loop
/// touches no reference counts (Debug builds otherwise serialize on them).
private final class MeshShared: @unchecked Sendable {
    let lighting: VoxelLighting
    let occluderSize: SIMD3<Int>
    let occluderOrigin: SIMD3<Int>
    let occluderCells: UnsafeMutablePointer<UInt32>
    /// -1 unknown, 0 shadowed, 1 lit. Two slabs may trace the same cell at
    /// once; both write the same byte.
    let sun: UnsafeMutablePointer<Int8>
    let lightCount: Int
    let lightPositions: UnsafeMutablePointer<SIMD3<Float>>
    let lightColors: UnsafeMutablePointer<SIMD3<Float>>
    let lightRanges: UnsafeMutablePointer<Float>
    /// Per face (6): normal; per face and corner (24): corner offset and
    /// the side 1, side 2 and diagonal cells.
    let normals: UnsafeMutablePointer<SIMD3<Int>>
    let corners: UnsafeMutablePointer<SIMD3<Int>>
    let aoCells: UnsafeMutablePointer<SIMD3<Int>>
    let toLinear: UnsafeMutablePointer<Float>
    let toDisplay: UnsafeMutablePointer<UInt8>
    let occlusion: UnsafeMutablePointer<Float>
    /// The second light across a band, with its own sun cache.
    let blend: (blend: VoxelMesher.Blend, shared: MeshShared)?

    init(lighting: VoxelLighting, occluder: VoxelVolume, blend: (VoxelMesher.Blend, MeshShared)?) {
        self.lighting = lighting
        self.blend = blend
        self.occluderSize = SIMD3(occluder.sizeX, occluder.sizeY, occluder.sizeZ)
        self.occluderOrigin = occluder.origin
        let count = max(1, occluder.cells.count)
        let copy = UnsafeMutablePointer<UInt32>.allocate(capacity: count)
        copy.initialize(repeating: 0, count: count)
        occluder.cells.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                copy.update(from: base, count: buffer.count)
            }
        }
        self.occluderCells = copy
        self.sun = .allocate(capacity: count)
        sun.initialize(repeating: -1, count: count)
        self.lightCount = lighting.points.count
        self.lightPositions = .allocate(capacity: max(1, lightCount))
        self.lightColors = .allocate(capacity: max(1, lightCount))
        self.lightRanges = .allocate(capacity: max(1, lightCount))
        for (i, light) in lighting.points.enumerated() {
            (lightPositions + i).initialize(to: light.position)
            (lightColors + i).initialize(to: light.color)
            (lightRanges + i).initialize(to: light.distance)
        }
        self.normals = .allocate(capacity: 6)
        self.corners = .allocate(capacity: 24)
        self.aoCells = .allocate(capacity: 72)
        for (f, face) in VoxelMesher.faces.enumerated() {
            (normals + f).initialize(to: face.normal)
            for k in 0 ..< 4 {
                (corners + f * 4 + k).initialize(to: face.corners[k])
                let (s1, s2, cc) = face.aoCells[k]
                (aoCells + (f * 4 + k) * 3).initialize(to: s1)
                (aoCells + (f * 4 + k) * 3 + 1).initialize(to: s2)
                (aoCells + (f * 4 + k) * 3 + 2).initialize(to: cc)
            }
        }
        self.toLinear = .allocate(capacity: 256)
        toLinear.initialize(from: VoxelMesher.toLinear, count: 256)
        self.toDisplay = .allocate(capacity: VoxelMesher.encodeSteps + 1)
        toDisplay.initialize(from: VoxelMesher.toDisplay, count: VoxelMesher.encodeSteps + 1)
        self.occlusion = .allocate(capacity: 4)
        occlusion.initialize(from: VoxelMesher.occlusion, count: 4)
    }

    deinit {
        for pointer in [UnsafeMutableRawPointer(occluderCells), UnsafeMutableRawPointer(sun), UnsafeMutableRawPointer(lightPositions), UnsafeMutableRawPointer(lightColors), UnsafeMutableRawPointer(lightRanges), UnsafeMutableRawPointer(normals), UnsafeMutableRawPointer(corners), UnsafeMutableRawPointer(aoCells), UnsafeMutableRawPointer(toLinear), UnsafeMutableRawPointer(toDisplay), UnsafeMutableRawPointer(occlusion)] {
            pointer.deallocate()
        }
    }

    @inline(__always)
    func encode(_ linear: SIMD3<Float>) -> UInt32 {
        let scaled = simd_clamp(linear, .zero, .one) * Float(VoxelMesher.encodeSteps)
        return UInt32(toDisplay[Int(scaled.x + 0.5)]) | (UInt32(toDisplay[Int(scaled.y + 0.5)]) << 8) | (UInt32(toDisplay[Int(scaled.z + 0.5)]) << 16)
    }

    /// One slab of the mesh.
    func meshSlab(_ cellPointer: CellPointer, _ g: SlabGeometry, z zRange: Range<Int>) -> VoxelMesh {
        var out = VoxelMesh()
        guard let cells = cellPointer.base else {
            return out
        }

        let sizeX = g.size.x, sizeY = g.size.y, sizeZ = g.size.z
        let ox = g.origin.x, oy = g.origin.y, oz = g.origin.z
        let invPi = 1 / Float.pi
        let sky = lighting.sky, ground = lighting.ground, sunColor = lighting.sun, sunDirection = lighting.sunDirection
        // The band's second light, hoisted out of the loop.
        let other = blend?.shared
        let bandZ0 = blend?.blend.z0 ?? .infinity, bandDepth = max((blend?.blend.z1 ?? 1) - bandZ0, 1)
        let otherSky = other?.lighting.sky ?? .zero, otherGround = other?.lighting.ground ?? .zero
        let otherSun = other?.lighting.sun ?? .zero, otherDirection = other?.lighting.sunDirection ?? .zero
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
        @inline(__always) func solid(_ x: Int, _ y: Int, _ z: Int) -> Bool {
            let lx = x - ox, ly = y - oy, lz = z - oz
            guard lx >= 0, ly >= 0, lz >= 0, lx < sizeX, ly < sizeY, lz < sizeZ else {
                return false
            }

            return cells[(ly * sizeZ + lz) * sizeX + lx] != 0
        }
        for y in 0 ..< sizeY {
            for z in zRange {
                for x in 0 ..< sizeX {
                    let cell = cells[(y * sizeZ + z) * sizeX + x]
                    guard cell != 0 else {
                        continue
                    }

                    let px = x + ox, py = y + oy, pz = z + oz
                    let glow = (cell >> 24) & 3
                    let extra = SIMD2(Float((cell >> 26) & 31), Float(VoxelNoise.hash(px, py, pz, 91)))
                    let albedo = SIMD3(toLinear[Int((cell >> 16) & 255)], toLinear[Int((cell >> 8) & 255)], toLinear[Int(cell & 255)])
                    for f in 0 ..< 6 {
                        let n = normals[f]
                        if py + n.y < 0 || solid(px + n.x, py + n.y, pz + n.z) {
                            continue
                        }

                        let base = UInt32(out.positions.count)
                        var aos = SIMD4<Int>(3, 3, 3, 3)
                        let normal = SIMD3<Float>(Float(n.x), Float(n.y), Float(n.z))
                        let hemisphere = ground + (sky - ground) * (normal.y * 0.5 + 0.5)
                        let sunDot = simd_dot(normal, sunDirection)
                        for k in 0 ..< 4 {
                            let c = corners[f * 4 + k]
                            let corner = SIMD3<Float>(Float(px + c.x), Float(py + c.y), Float(pz + c.z))
                            out.positions.append(corner)
                            lo = simd_min(lo, corner)
                            hi = simd_max(hi, corner)
                            out.extras.append(extra)
                            let s1 = aoCells[(f * 4 + k) * 3], s2 = aoCells[(f * 4 + k) * 3 + 1], cc = aoCells[(f * 4 + k) * 3 + 2]
                            let a1 = solid(px + s1.x, py + s1.y, pz + s1.z)
                            let a2 = solid(px + s2.x, py + s2.y, pz + s2.z)
                            let a3 = solid(px + cc.x, py + cc.y, pz + cc.z)
                            if glow != 0 {
                                out.colors.append(encode(albedo) | (glow == 1 ? 0 : 128 << 24))
                                continue
                            }

                            let ao = !g.ambientOcclusion ? 3 : a1 && a2 ? 0 : 3 - ((a1 ? 1 : 0) + (a2 ? 1 : 0) + (a3 ? 1 : 0))
                            aos[k] = ao
                            var irradiance = hemisphere
                            if sunDot > 0 {
                                irradiance += sunColor * (sunDot * (g.shadows ? shade(px, py, pz, n, s1, s2, cc, a1, a2, a3) : 1))
                            }
                            if corner.z > bandZ0, let other {
                                // The zone below's sky and sun take over across the band.
                                let f = min(1, (corner.z - bandZ0) / bandDepth)
                                let t = f * f * (3 - 2 * f)
                                var below = otherGround + (otherSky - otherGround) * (normal.y * 0.5 + 0.5)
                                let otherDot = simd_dot(normal, otherDirection)
                                if otherDot > 0 {
                                    below += otherSun * (otherDot * (g.shadows ? other.shade(px, py, pz, n, s1, s2, cc, a1, a2, a3) : 1))
                                }
                                irradiance += (below - irradiance) * t
                            }
                            for i in 0 ..< lightCount {
                                let toLight = lightPositions[i] - corner
                                let range = lightRanges[i]
                                let d2 = simd_length_squared(toLight)
                                guard d2 < range * range, d2 > 0 else {
                                    continue
                                }

                                let distance = d2.squareRoot()
                                let dotNL = simd_dot(normal, toLight) / distance
                                guard dotNL > 0 else {
                                    continue
                                }

                                let q = d2 / (range * range)
                                let cut = max(0, 1 - q * q)
                                let falloff = cut * cut / max(powf(distance, 1.1), 0.01)
                                irradiance += lightColors[i] * (dotNL * falloff)
                            }
                            out.colors.append(encode(albedo * irradiance * (invPi * occlusion[ao])) | (255 << 24))
                        }
                        if aos[0] + aos[2] < aos[1] + aos[3] {
                            out.indices.append(base + 1)
                            out.indices.append(base + 2)
                            out.indices.append(base + 3)
                            out.indices.append(base + 1)
                            out.indices.append(base + 3)
                            out.indices.append(base)
                        } else {
                            out.indices.append(base)
                            out.indices.append(base + 1)
                            out.indices.append(base + 2)
                            out.indices.append(base)
                            out.indices.append(base + 2)
                            out.indices.append(base + 3)
                        }
                        out.faceCount += 1
                    }
                }
            }
        }
        out.boundsMin = lo
        out.boundsMax = hi
        return out
    }

    /// Sunlight at a corner: averaged over the open cells around it.
    @inline(__always)
    func shade(_ px: Int, _ py: Int, _ pz: Int, _ n: SIMD3<Int>, _ s1: SIMD3<Int>, _ s2: SIMD3<Int>, _ cc: SIMD3<Int>, _ a1: Bool, _ a2: Bool, _ a3: Bool) -> Float {
        var sum = sunlight(px + n.x, py + n.y, pz + n.z), count: Float = 1
        if !a1 {
            sum += sunlight(px + s1.x, py + s1.y, pz + s1.z)
            count += 1
        }
        if !a2 {
            sum += sunlight(px + s2.x, py + s2.y, pz + s2.z)
            count += 1
        }
        if !a3 {
            sum += sunlight(px + cc.x, py + cc.y, pz + cc.z)
            count += 1
        }
        return sum / count
    }

    /// 1 if an open cell sees the sun through the occluder, else 0 (cached).
    @inline(__always)
    func sunlight(_ x: Int, _ y: Int, _ z: Int) -> Float {
        let lx = x - occluderOrigin.x, ly = y - occluderOrigin.y, lz = z - occluderOrigin.z
        let inside = lx >= 0 && ly >= 0 && lz >= 0 && lx < occluderSize.x && ly < occluderSize.y && lz < occluderSize.z
        let index = inside ? (ly * occluderSize.z + lz) * occluderSize.x + lx : -1
        if index >= 0, sun[index] >= 0 {
            return Float(sun[index])
        }

        let lit: Int8 = traceSun(from: SIMD3<Float>(Float(x), Float(y), Float(z)) + 0.5) ? 1 : 0
        if index >= 0 {
            sun[index] = lit
        }
        return Float(lit)
    }

    /// Amanatides–Woo walk toward the sun; true if nothing solid is hit
    /// before leaving the occluder.
    func traceSun(from start: SIMD3<Float>) -> Bool {
        let d = lighting.sunDirection
        let o = occluderOrigin, size = occluderSize
        var cx = Int(start.x.rounded(.down)), cy = Int(start.y.rounded(.down)), cz = Int(start.z.rounded(.down))
        let stepX = d.x > 0 ? 1 : -1, stepY = d.y > 0 ? 1 : -1, stepZ = d.z > 0 ? 1 : -1
        func boundary(_ c: Int, _ step: Int, _ s: Float, _ dir: Float) -> Float {
            dir == 0 ? .infinity : (Float(c) + (step > 0 ? 1 : 0) - s) / dir
        }
        var tx = boundary(cx, stepX, start.x, d.x), ty = boundary(cy, stepY, start.y, d.y), tz = boundary(cz, stepZ, start.z, d.z)
        let dx = d.x == 0 ? Float.infinity : abs(1 / d.x), dy = d.y == 0 ? Float.infinity : abs(1 / d.y), dz = d.z == 0 ? Float.infinity : abs(1 / d.z)
        while true {
            if tx < ty, tx < tz {
                cx += stepX
                tx += dx
            } else if ty < tz {
                cy += stepY
                ty += dy
            } else {
                cz += stepZ
                tz += dz
            }
            let lx = cx - o.x, ly = cy - o.y, lz = cz - o.z
            if ly >= size.y || ly < 0 || lx < 0 || lz < 0 || lx >= size.x || lz >= size.z {
                return true
            }
            if occluderCells[(ly * size.z + lz) * size.x + lx] != 0 {
                return false
            }
        }
    }
}

/// One mesh per slab, filled from parallel workers (each writes only its slot).
private final class SlabResults: @unchecked Sendable {
    private let lock = NSLock()
    private var meshes: [VoxelMesh]

    init(count: Int) {
        self.meshes = [VoxelMesh](repeating: VoxelMesh(), count: count)
    }

    func store(_ mesh: VoxelMesh, at index: Int) {
        lock.withLock { meshes[index] = mesh }
    }

    var all: [VoxelMesh] {
        lock.withLock { meshes }
    }
}
