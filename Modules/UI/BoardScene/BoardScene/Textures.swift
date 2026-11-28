//
//  Textures.swift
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

/// Soft textures for shadows and dust.
enum SoftTextures {
    /// A pre-blurred square blob shadow (`puzzle_scene.c:1112-1186`).
    /// Returns the texture and the quad's half-extent in tiles.
    @MainActor
    static func blobShadow(size: Float, shadow: BlobShadow) -> (TextureResource?, Float) {
        let resolution = 64
        let sigma = shadow.softness * shadow.blurRadius / 32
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
            values = blur(values, width: resolution, height: resolution, sigma: texelSigma)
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

    /// A separable Gaussian blur.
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

/// A soft square shadow under an actor (the SDL blob shadow). The voxel
/// board's sun comes from the north-west, so it falls toward the camera's
/// right.
struct BlobShadow: Equatable, Sendable {
    var softness: Float = 0.5
    var blurRadius: Float = 6
    var intensity: Float = 0.45
    var scale: Float = 1.1
    /// Toward camera-right and camera-near, in grid (x, z) units.
    var offset = SIMD2<Float>(0.10, -0.05)
}
