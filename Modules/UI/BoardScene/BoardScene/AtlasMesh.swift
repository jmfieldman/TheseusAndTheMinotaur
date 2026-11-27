//
//  AtlasMesh.swift
//  Copyright © 2026 Theseus.
//

import simd

/// A textured mesh baked on the CPU: every face gets its own region of one
/// texture, painted texel by texel. This is how the SDL shaders' surface
/// math (wall slabs, floor washes, lightmaps, lighting) runs here without
/// custom Metal shaders: it's evaluated once at level load and shown with
/// unlit materials.
public struct AtlasMesh: Sendable {
    /// World-space vertex data.
    public var positions: [SIMD3<Float>] = []
    public var normals: [SIMD3<Float>] = []
    public var uvs: [SIMD2<Float>] = []
    public var indices: [UInt32] = []
    /// RGBA8 texels, row-major, top row first.
    public var pixels: [UInt8] = []
    public var width = 0
    public var height = 0

    public var isEmpty: Bool {
        indices.isEmpty
    }
}

/// Colors a face: grid-space position, grid-space normal, and the face's own
/// 0…1 coordinates. Returns display RGB.
typealias FacePainter = (_ position: SIMD3<Float>, _ normal: SIMD3<Float>, _ faceUV: SIMD2<Float>) -> SIMD3<Float>

/// Collects faces and bakes them into an ``AtlasMesh``.
struct AtlasBuilder {
    struct Face {
        var origin: SIMD3<Float>
        var uAxis: SIMD3<Float>
        var vAxis: SIMD3<Float>
        var uLength: Float
        var vLength: Float
        var normal: SIMD3<Float>
        var texelsU: Int
        var texelsV: Int
        var painter: FacePainter
    }

    private(set) var faces: [Face] = []
    /// Flat-colored triangles (pyramid tips and the like): 2×2 texels each.
    private(set) var triangles: [(corners: [SIMD3<Float>], normal: SIMD3<Float>, color: SIMD3<Float>)] = []

    /// Adds a flat triangle (grid space, any winding) facing `normal`, already shaded.
    mutating func addTriangle(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, normal: SIMD3<Float>, color: SIMD3<Float>) {
        triangles.append(([a, b, c], normal, color))
    }

    /// Adds a quad from `origin` spanning `u` and `v` (grid space).
    mutating func addQuad(origin: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, normal: SIMD3<Float>, texelsPerUnit: Float, minTexels: Int = 2, maxTexels: Int = 2048, painter: @escaping FacePainter) {
        let uLength = simd_length(u)
        let vLength = simd_length(v)
        guard uLength > 0.0001, vLength > 0.0001 else {
            return
        }

        let tu = min(max(Int((uLength * texelsPerUnit).rounded(.up)), minTexels), maxTexels)
        let tv = min(max(Int((vLength * texelsPerUnit).rounded(.up)), minTexels), maxTexels)
        faces.append(Face(origin: origin, uAxis: u / uLength, vAxis: v / vLength, uLength: uLength, vLength: vLength, normal: normal, texelsU: tu, texelsV: tv, painter: painter))
    }

    /// Adds a box's five visible faces (no bottom).
    mutating func addBox(min m: SIMD3<Float>, size s: SIMD3<Float>, texelsPerUnit: Float, minTexels: Int = 2, maxTexels: Int = 2048, painter: @escaping FacePainter) {
        let x = SIMD3<Float>(s.x, 0, 0)
        let y = SIMD3<Float>(0, s.y, 0)
        let z = SIMD3<Float>(0, 0, s.z)
        addQuad(origin: m + y, u: x, v: z, normal: [0, 1, 0], texelsPerUnit: texelsPerUnit, minTexels: minTexels, maxTexels: maxTexels, painter: painter)
        addQuad(origin: m, u: x, v: y, normal: [0, 0, -1], texelsPerUnit: texelsPerUnit, minTexels: minTexels, maxTexels: maxTexels, painter: painter)
        addQuad(origin: m + x + z, u: -x, v: y, normal: [0, 0, 1], texelsPerUnit: texelsPerUnit, minTexels: minTexels, maxTexels: maxTexels, painter: painter)
        addQuad(origin: m + z, u: -z, v: y, normal: [-1, 0, 0], texelsPerUnit: texelsPerUnit, minTexels: minTexels, maxTexels: maxTexels, painter: painter)
        addQuad(origin: m + x, u: z, v: y, normal: [1, 0, 0], texelsPerUnit: texelsPerUnit, minTexels: minTexels, maxTexels: maxTexels, painter: painter)
    }

    /// Packs the faces into shelves, paints every texel, and emits the mesh.
    func bake(maxWidth: Int = 2048) -> AtlasMesh {
        var mesh = AtlasMesh()
        guard !faces.isEmpty || !triangles.isEmpty else {
            return mesh
        }

        // Shelf packing, tallest first. Each region has a one-texel border.
        let order = faces.indices.sorted { faces[$0].texelsV + 2 > faces[$1].texelsV + 2 }
        let area = faces.reduce(0) { $0 + ($1.texelsU + 2) * ($1.texelsV + 2) } + triangles.count * 16
        var width = 64
        while width < maxWidth, width * width < area * 2 {
            width *= 2
        }
        width = max(width, (faces.map(\.texelsU).max() ?? 0) + 2)
        var origins = [SIMD2<Int>](repeating: .zero, count: faces.count)
        var x = 0
        var y = 0
        var shelf = 0
        for index in order {
            let w = faces[index].texelsU + 2
            let h = faces[index].texelsV + 2
            if x + w > width {
                x = 0
                y += shelf
                shelf = 0
            }
            origins[index] = SIMD2(x, y)
            x += w
            shelf = max(shelf, h)
        }
        // Triangles: one 4×4 cell each, after the faces.
        var triangleOrigins: [SIMD2<Int>] = []
        for _ in triangles {
            if x + 4 > width {
                x = 0
                y += shelf
                shelf = 0
            }
            triangleOrigins.append(SIMD2(x, y))
            x += 4
            shelf = max(shelf, 4)
        }
        let height = y + shelf
        mesh.width = width
        mesh.height = height
        mesh.pixels = [UInt8](repeating: 0, count: width * height * 4)

        for (index, face) in faces.enumerated() {
            let o = origins[index]
            // Paint, clamping the border ring to the nearest edge texel.
            for j in -1 ... face.texelsV {
                let jj = min(max(j, 0), face.texelsV - 1)
                let v = (Float(jj) + 0.5) / Float(face.texelsV)
                for i in -1 ... face.texelsU {
                    let ii = min(max(i, 0), face.texelsU - 1)
                    let u = (Float(ii) + 0.5) / Float(face.texelsU)
                    let point = face.origin + face.uAxis * (u * face.uLength) + face.vAxis * (v * face.vLength)
                    let color = face.painter(point, face.normal, SIMD2(u, v))
                    let px = o.x + 1 + i
                    let py = o.y + 1 + j
                    let offset = (py * width + px) * 4
                    mesh.pixels[offset] = Self.byte(color.x)
                    mesh.pixels[offset + 1] = Self.byte(color.y)
                    mesh.pixels[offset + 2] = Self.byte(color.z)
                    mesh.pixels[offset + 3] = 255
                }
            }

            // Geometry, converted to world space, wound counterclockwise from outside.
            let base = UInt32(mesh.positions.count)
            let corners: [(SIMD3<Float>, SIMD2<Float>)] = [
                (face.origin, [0, 0]),
                (face.origin + face.uAxis * face.uLength, [1, 0]),
                (face.origin + face.uAxis * face.uLength + face.vAxis * face.vLength, [1, 1]),
                (face.origin + face.vAxis * face.vLength, [0, 1]),
            ]
            let normal = BoardGeometry.world(face.normal)
            for (corner, st) in corners {
                mesh.positions.append(BoardGeometry.world(corner))
                mesh.normals.append(normal)
                let px = Float(o.x + 1) + st.x * Float(face.texelsU)
                let py = Float(o.y + 1) + st.y * Float(face.texelsV)
                mesh.uvs.append(SIMD2(px / Float(width), 1 - py / Float(height)))
            }
            let a = mesh.positions[Int(base)]
            let b = mesh.positions[Int(base) + 1]
            let c = mesh.positions[Int(base) + 2]
            if simd_dot(simd_cross(b - a, c - a), normal) >= 0 {
                mesh.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
            } else {
                mesh.indices += [base, base + 2, base + 1, base, base + 3, base + 2]
            }
        }
        for (index, triangle) in triangles.enumerated() {
            let o = triangleOrigins[index]
            for j in 0 ..< 4 {
                for i in 0 ..< 4 {
                    let offset = ((o.y + j) * width + o.x + i) * 4
                    mesh.pixels[offset] = Self.byte(triangle.color.x)
                    mesh.pixels[offset + 1] = Self.byte(triangle.color.y)
                    mesh.pixels[offset + 2] = Self.byte(triangle.color.z)
                    mesh.pixels[offset + 3] = 255
                }
            }
            let uv = SIMD2(Float(o.x + 2) / Float(width), 1 - Float(o.y + 2) / Float(height))
            let normal = BoardGeometry.world(triangle.normal)
            let base = UInt32(mesh.positions.count)
            for corner in triangle.corners {
                mesh.positions.append(BoardGeometry.world(corner))
                mesh.normals.append(normal)
                mesh.uvs.append(uv)
            }
            let a = mesh.positions[Int(base)]
            let b = mesh.positions[Int(base) + 1]
            let c = mesh.positions[Int(base) + 2]
            mesh.indices += simd_dot(simd_cross(b - a, c - a), normal) >= 0 ? [base, base + 1, base + 2] : [base, base + 2, base + 1]
        }
        return mesh
    }

    @inline(__always)
    static func byte(_ value: Float) -> UInt8 {
        UInt8(min(max(value, 0), 1) * 255 + 0.5)
    }
}
