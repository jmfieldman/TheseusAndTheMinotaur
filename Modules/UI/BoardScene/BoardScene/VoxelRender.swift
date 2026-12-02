//
//  VoxelRender.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import Metal
import RealityKit
import simd
import VoxelBoard

/// Turns ``VoxelMesh``es into RealityKit entities drawn with the voxel
/// material (`VoxelBoard.metal`): unlit, baked light, shader animation.
@MainActor
enum VoxelRender {
    /// Interleaved vertex: position (float3), color (uchar4 normalized),
    /// extras (float2: channel, phase).
    static let stride = 24

    private static var cachedMaterial: CustomMaterial?
    private static var materialFailed = false
    /// Why the material failed to load (diagnostics).
    private(set) static var materialError: String?

    /// The shared voxel material, or nil if the shaders didn't load.
    static var material: CustomMaterial? {
        if let cachedMaterial {
            return cachedMaterial
        }
        guard !materialFailed else {
            return nil
        }

        do {
            guard let device = MTLCreateSystemDefaultDevice() else {
                throw CocoaError(.featureUnsupported)
            }

            let library = try VoxelShaders.library(device)
            // swiftlint:disable:next named_assets
            let surface = CustomMaterial.SurfaceShader(named: "voxelSurface", in: library)
            let geometry = CustomMaterial.GeometryModifier(named: "voxelGeometry", in: library)
            let material = try CustomMaterial(surfaceShader: surface, geometryModifier: geometry, lightingModel: .unlit)
            cachedMaterial = material
            return material
        } catch {
            materialFailed = true
            materialError = "\(error)"
            return nil
        }
    }

    private static var otherMaterials: [String: CustomMaterial] = [:]

    /// The motion mask material (`voxelMask`): what each voxel animates, as
    /// flat colors, for the climb's baked strips.
    static var maskMaterial: CustomMaterial? {
        material(surface: "voxelMask", geometry: "voxelGeometry")
    }

    /// The climb strip material (`climbStrip`): a baked strip (base color)
    /// moved by its motion mask (custom texture).
    static var stripMaterial: CustomMaterial? {
        material(surface: "climbStrip", geometry: nil)
    }

    private static func material(surface: String, geometry: String?) -> CustomMaterial? {
        if let cached = otherMaterials[surface] {
            return cached
        }
        guard let device = MTLCreateSystemDefaultDevice(), let library = try? VoxelShaders.library(device) else {
            return nil
        }

        let shader = CustomMaterial.SurfaceShader(named: surface, in: library)
        let material: CustomMaterial? =
            if let geometry {
                try? CustomMaterial(surfaceShader: shader, geometryModifier: .init(named: geometry, in: library), lightingModel: .unlit)
            } else {
                try? CustomMaterial(surfaceShader: shader, lightingModel: .unlit)
            }
        otherMaterials[surface] = material
        return material
    }

    static var descriptorAttributes: [LowLevelMesh.Attribute] {
        [
            .init(semantic: .position, format: .float3, offset: 0),
            .init(semantic: .color, format: .uchar4Normalized, offset: 12),
            .init(semantic: .uv1, format: .float2, offset: 16),
        ]
    }

    /// A low-level mesh holding `mesh`, with `positions` overriding its
    /// positions when given (in the same order).
    static func lowLevelMesh(_ mesh: VoxelMesh, scale: Float = 1, offset: SIMD3<Float> = .zero) -> LowLevelMesh? {
        guard !mesh.isEmpty else {
            return nil
        }

        var descriptor = LowLevelMesh.Descriptor(
            vertexCapacity: mesh.positions.count,
            vertexAttributes: descriptorAttributes,
            vertexLayouts: [.init(bufferIndex: 0, bufferStride: stride)],
            indexCapacity: mesh.indices.count,
        )
        descriptor.indexType = .uint32
        guard let low = try? LowLevelMesh(descriptor: descriptor) else {
            return nil
        }

        low.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            guard let base = raw.baseAddress else {
                return
            }

            for k in mesh.positions.indices {
                let o = base + k * stride
                let p = (mesh.positions[k] + offset) * scale
                o.storeBytes(of: p.x, toByteOffset: 0, as: Float.self)
                o.storeBytes(of: p.y, toByteOffset: 4, as: Float.self)
                o.storeBytes(of: p.z, toByteOffset: 8, as: Float.self)
                o.storeBytes(of: mesh.colors[k], toByteOffset: 12, as: UInt32.self)
                o.storeBytes(of: mesh.extras[k].x, toByteOffset: 16, as: Float.self)
                o.storeBytes(of: mesh.extras[k].y, toByteOffset: 20, as: Float.self)
            }
        }
        low.withUnsafeMutableIndices { raw in
            let typed = raw.bindMemory(to: UInt32.self)
            for (k, index) in mesh.indices.enumerated() {
                typed[k] = index
            }
        }
        let lo = (mesh.boundsMin + offset) * scale, hi = (mesh.boundsMax + offset) * scale
        low.parts.replaceAll([LowLevelMesh.Part(indexCount: mesh.indices.count, topology: .triangle, bounds: BoundingBox(min: simd_min(lo, hi), max: simd_max(lo, hi)))])
        return low
    }

    /// An entity drawing `mesh` in voxel units (scale it to tiles yourself).
    static func entity(_ mesh: VoxelMesh) -> ModelEntity? {
        guard let low = lowLevelMesh(mesh), let resource = try? MeshResource(from: low), let material else {
            return nil
        }

        return ModelEntity(mesh: resource, materials: [material])
    }
}
