//
//  ActorRig.swift
//  Copyright © 2026 Theseus.
//

import CoreGraphics
import Metal
import RealityKit
import simd

/// Makes textures from CPU pixels.
enum TextureFactory {
    @MainActor
    static func texture(_ pixels: [UInt8], width: Int, height: Int, alpha: Bool = false) -> TextureResource? {
        guard width > 0, height > 0,
              let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: alpha ? CGImageAlphaInfo.last.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent,
              )
        else {
            return nil
        }

        return try? TextureResource(image: image, options: .init(semantic: .color, mipmapsMode: .none))
    }

    /// An unlit material showing a baked texture exactly as painted.
    @MainActor
    static func material(_ texture: TextureResource?, transparent: Bool = false) -> UnlitMaterial {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        if let texture {
            material.color = .init(tint: .white, texture: .init(texture))
        }
        if transparent {
            material.blending = .transparent(opacity: .init(floatLiteral: 1))
        }
        return material
    }

    /// A model for a baked atlas mesh.
    @MainActor
    static func entity(_ mesh: AtlasMesh) -> ModelEntity? {
        guard !mesh.isEmpty else {
            return nil
        }

        var descriptor = MeshDescriptor(name: "baked")
        descriptor.positions = MeshBuffer(mesh.positions)
        descriptor.normals = MeshBuffer(mesh.normals)
        descriptor.textureCoordinates = MeshBuffer(mesh.uvs)
        descriptor.primitives = .triangles(mesh.indices)
        guard let resource = try? MeshResource.generate(from: [descriptor]) else {
            return nil
        }

        return ModelEntity(mesh: resource, materials: [material(texture(mesh.pixels, width: mesh.width, height: mesh.height))])
    }
}

/// A deformable actor cube (`SDL/src/render/actor_render.c`): subdivided
/// 4×4 per face so squash, flare, lean and squish bend it, rebuilt every
/// frame on the CPU. Shading is the SDL model (ambient + half-Lambert, plus
/// darkening near the ground) through a lookup texture indexed by
/// (light, ground contact), so it stays right while the cube rolls.
@MainActor
final class ActorBody {
    let entity = ModelEntity()
    let size: Float
    private let mesh: LowLevelMesh
    private let localPositions: [SIMD3<Float>]
    private let localNormals: [SIMD3<Float>]
    private let normalMaterial: UnlitMaterial
    private let stoneMaterial: UnlitMaterial
    private var isStone = false

    static let subdivisions = 4
    static let stride = 32

    init(size: Float, color: SIMD3<Float>) {
        self.size = size
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        let n = Self.subdivisions
        let h = size / 2
        // Faces as (normal, u axis, v axis), cube spanning y ∈ [0, size].
        let faces: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            ([0, 1, 0], [1, 0, 0], [0, 0, 1]),
            ([0, -1, 0], [1, 0, 0], [0, 0, -1]),
            ([1, 0, 0], [0, 0, -1], [0, 1, 0]),
            ([-1, 0, 0], [0, 0, 1], [0, 1, 0]),
            ([0, 0, 1], [1, 0, 0], [0, 1, 0]),
            ([0, 0, -1], [-1, 0, 0], [0, 1, 0]),
        ]
        for (normal, u, v) in faces {
            let base = UInt32(positions.count)
            let center = normal * h + SIMD3(0, h, 0)
            for j in 0 ... n {
                for i in 0 ... n {
                    let a = Float(i) / Float(n) * 2 - 1
                    let b = Float(j) / Float(n) * 2 - 1
                    positions.append(center + u * (a * h) + v * (b * h))
                    normals.append(normal)
                }
            }
            // Counterclockwise from outside once z is mirrored into world space.
            let gridCounterclockwise = simd_dot(simd_cross(u, v), normal) > 0
            for j in 0 ..< n {
                for i in 0 ..< n {
                    let p = base + UInt32(j * (n + 1) + i)
                    let q = p + UInt32(n + 1)
                    indices += gridCounterclockwise ? [p, q, p + 1, p + 1, q, q + 1] : [p, p + 1, q, p + 1, q + 1, q]
                }
            }
        }
        self.localPositions = positions
        self.localNormals = normals

        var descriptor = LowLevelMesh.Descriptor(
            vertexCapacity: positions.count,
            vertexAttributes: [
                .init(semantic: .position, format: .float3, offset: 0),
                .init(semantic: .normal, format: .float3, offset: 12),
                .init(semantic: .uv0, format: .float2, offset: 24),
            ],
            vertexLayouts: [.init(bufferIndex: 0, bufferStride: Self.stride)],
            indexCapacity: indices.count,
        )
        descriptor.indexType = .uint32
        // swiftlint:disable:next force_try
        self.mesh = try! LowLevelMesh(descriptor: descriptor)
        mesh.withUnsafeMutableIndices { buffer in
            let typed = buffer.bindMemory(to: UInt32.self)
            for (k, index) in indices.enumerated() {
                typed[k] = index
            }
        }
        mesh.parts.replaceAll([LowLevelMesh.Part(indexCount: indices.count, topology: .triangle, bounds: BoundingBox(min: [-1, -0.5, -1], max: [1, 1.5, 1]))])

        self.normalMaterial = TextureFactory.material(Self.lightingLookup(color))
        self.stoneMaterial = TextureFactory.material(Self.lightingLookup(SIMD3(0.55, 0.55, 0.52)))
        update(.standing(at: .zero, shadowScale: 1))
        if let resource = try? MeshResource(from: mesh) {
            entity.model = ModelComponent(mesh: resource, materials: [normalMaterial])
        }
    }

    /// Poses and reshapes the body (grid-space pose, ground at `y = 0`).
    func update(_ pose: ActorPose) {
        entity.isEnabled = pose.isVisible
        guard pose.isVisible else {
            return
        }

        entity.transform = Transform(scale: .one, rotation: BoardGeometry.world(pose.rotation), translation: BoardGeometry.world(pose.translation))
        if pose.isStone != isStone {
            isStone = pose.isStone
            entity.model?.materials = [isStone ? stoneMaterial : normalMaterial]
        }

        let deform = pose.deform
        let rotation = pose.rotation
        let translation = pose.translation
        let height = size
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let floats = raw.bindMemory(to: Float.self)
            for k in localPositions.indices {
                let p = deform.apply(localPositions[k], height: height)
                let n = localNormals[k]
                let worldNormal = rotation.act(n)
                let light = SceneLighting.halfLambert(worldNormal)
                // Darker near the ground (`renderer.c:508-537`).
                let contact: Float
                if worldNormal.y < -0.5 {
                    contact = 0.82
                } else if worldNormal.y > 0.5 {
                    contact = 1
                } else {
                    let above = (rotation.act(p) + translation).y / height
                    contact = 1 - 0.30 * (1 - Ease.smoothstep(0, 0.5, above))
                }
                let o = k * (Self.stride / 4)
                floats[o] = p.x
                floats[o + 1] = p.y
                floats[o + 2] = -p.z
                floats[o + 3] = n.x
                floats[o + 4] = n.y
                floats[o + 5] = -n.z
                floats[o + 6] = (Ease.clamp01(light) * 31 + 0.5) / 32
                // Row 0 (top) holds full contact; texture v runs bottom-up.
                floats[o + 7] = 1 - ((1 - Ease.clamp01(contact)) * 31 + 0.5) / 32
            }
        }
    }

    /// `base * (ambient + light * u) * v` over a 32×32 grid.
    static func lightingLookup(_ base: SIMD3<Float>) -> TextureResource? {
        let size = 32
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        for row in 0 ..< size {
            let contact = 1 - (Float(row) + 0.5) / Float(size)
            for column in 0 ..< size {
                let light = (Float(column) + 0.5) / Float(size)
                let color = (SceneLighting.ambient * base + SceneLighting.color * base * light) * contact
                let o = (row * size + column) * 4
                pixels[o] = AtlasBuilder.byte(color.x)
                pixels[o + 1] = AtlasBuilder.byte(color.y)
                pixels[o + 2] = AtlasBuilder.byte(color.z)
            }
        }
        return TextureFactory.texture(pixels, width: size, height: size)
    }
}

/// Soft textures for shadows and dust.
enum SoftTextures {
    /// A pre-blurred square blob shadow (`puzzle_scene.c:1112-1186`).
    /// Returns the texture and the quad's half-extent in tiles.
    @MainActor
    static func blobShadow(size: Float, shadow: BoardStyle.Shadow) -> (TextureResource?, Float) {
        let resolution = 64
        let sigma = shadow.softness * shadow.blurRadius / Float(BoardStyle.shadowResolution)
        let footprint = size * shadow.scale * (1 + size * 0.5)
        let extent = max(footprint / 2 + 4 * sigma, footprint * 0.6)
        var values = [Float](repeating: 0, count: resolution * resolution)
        for j in 0 ..< resolution {
            for i in 0 ..< resolution {
                let x = ((Float(i) + 0.5) / Float(resolution) * 2 - 1) * extent
                let z = ((Float(j) + 0.5) / Float(resolution) * 2 - 1) * extent
                if abs(x) <= footprint / 2, abs(z) <= footprint / 2 {
                    values[j * resolution + i] = shadow.intensity
                }
            }
        }
        let texelSigma = sigma * Float(resolution) / (2 * extent)
        if texelSigma >= 0.5 {
            values = Lightmap.blur(values, width: resolution, height: resolution, sigma: texelSigma)
        }
        var pixels = [UInt8](repeating: 0, count: resolution * resolution * 4)
        for k in values.indices {
            pixels[k * 4 + 3] = AtlasBuilder.byte(values[k])
        }
        return (TextureFactory.texture(pixels, width: resolution, height: resolution, alpha: true), extent)
    }

    /// A soft, swirly puff (stands in for SDL's `dust.png`).
    @MainActor
    static func dust() -> TextureResource? {
        let size = 64
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for j in 0 ..< size {
            for i in 0 ..< size {
                let p = SIMD2((Float(i) + 0.5) / Float(size) * 2 - 1, (Float(j) + 0.5) / Float(size) * 2 - 1)
                let r = simd_length(p)
                let swirl = 0.75 + 0.5 * ShaderNoise.fbm(p * 3 + 11)
                let alpha = Ease.clamp01((1 - Ease.smoothstep(0.35, 1, r)) * swirl)
                let o = (j * size + i) * 4
                pixels[o] = 235
                pixels[o + 1] = 230
                pixels[o + 2] = 220
                pixels[o + 3] = AtlasBuilder.byte(alpha)
            }
        }
        return TextureFactory.texture(pixels, width: size, height: size, alpha: true)
    }
}
