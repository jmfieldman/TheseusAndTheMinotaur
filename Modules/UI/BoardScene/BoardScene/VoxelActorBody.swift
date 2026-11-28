//
//  VoxelActorBody.swift
//  Copyright © 2026 Theseus.
//

import RealityKit
import simd
import VoxelBoard

/// A voxel actor (Theseus or the Minotaur) that squashes, flares, leans and
/// rolls like the SDL cubes: its voxel mesh is re-posed on the CPU every
/// frame through ``Deform``. Light is baked into the vertices once.
///
/// Attachments (the Minotaur's horns and face) are part of the same mesh
/// but shrink toward their anchor with ``update(_:attachmentScale:)``, so
/// they can tuck in while he rolls and regrow after.
@MainActor
final class VoxelActorBody {
    let entity = ModelEntity()
    /// Footprint width in tiles.
    let width: Float
    /// Body height in tiles.
    let height: Float
    private let mesh: LowLevelMesh?
    /// Grid-space local positions (base center at the origin, +z north).
    private let local: [SIMD3<Float>]
    /// Per vertex: the anchor it shrinks toward, or nil for the body.
    private let anchors: [SIMD3<Float>?]
    private let colors: [UInt32]
    private let stoneColors: [UInt32]
    private var isStone = false

    /// - Parameters:
    ///   - body: the actor's voxels; +z (south) is the side the camera sees.
    ///   - attachments: extra voxel volumes in the same coordinates, each
    ///     with the voxel point it shrinks toward.
    init(body: VoxelVolume, attachments: [(volume: VoxelVolume, anchor: SIMD3<Float>)] = [], lighting: VoxelLighting) {
        let voxel = 1 / Float(VoxelScale.tile)
        self.width = Float(min(body.sizeX, body.sizeZ)) * voxel
        self.height = Float(body.sizeY) * voxel
        let footprintCenter = SIMD2<Float>(Float(body.origin.x) + Float(body.sizeX) / 2, Float(body.origin.z) + Float(min(body.sizeX, body.sizeZ)) / 2)

        func toGrid(_ p: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3((p.x - footprintCenter.x) * voxel, p.y * voxel, -(p.z - footprintCenter.y) * voxel)
        }

        var positions: [SIMD3<Float>] = []
        var anchors: [SIMD3<Float>?] = []
        var colors: [UInt32] = []
        var extras: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        var parts: [(VoxelVolume, SIMD3<Float>?)] = [(body, nil)]
        parts += attachments.map { ($0.volume, $0.anchor) }
        for (volume, anchor) in parts {
            let mesher = VoxelMesher(lighting: lighting, occluder: volume)
            let m = mesher.mesh(volume, shadows: false)
            let base = UInt32(positions.count)
            positions += m.positions.map(toGrid)
            anchors += m.positions.map { _ in anchor.map(toGrid) }
            colors += m.colors
            extras += m.extras
            indices += m.indices.map { $0 + base }
        }
        self.local = positions
        self.anchors = anchors
        self.colors = colors
        self.stoneColors = colors.map(Self.petrified)

        var combined = VoxelMesh()
        combined.positions = positions
        combined.colors = colors
        combined.extras = extras
        combined.indices = indices
        combined.boundsMin = SIMD3(-1, -0.5, -1)
        combined.boundsMax = SIMD3(1, 1.5, 1)
        self.mesh = VoxelRender.lowLevelMesh(combined)
        if let mesh, let resource = try? MeshResource(from: mesh), let material = VoxelRender.material {
            entity.model = ModelComponent(mesh: resource, materials: [material])
        }
        update(.standing(at: .zero, shadowScale: 1))
    }

    /// Grey stone, keeping each vertex's brightness (Medusa's gaze).
    static func petrified(_ color: UInt32) -> UInt32 {
        let r = Float(color & 0xFF), g = Float((color >> 8) & 0xFF), b = Float((color >> 16) & 0xFF)
        let l = 0.299 * r + 0.587 * g + 0.114 * b
        let grey = SIMD3<Float>(l * 1.02, l, l * 0.94).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255))
        return UInt32(grey.x) | (UInt32(grey.y) << 8) | (UInt32(grey.z) << 16) | (color & 0xFF00_0000)
    }

    /// Poses and reshapes the body (grid-space pose, ground at `y = 0`).
    func update(_ pose: ActorPose, attachmentScale: Float = 1) {
        entity.isEnabled = pose.isVisible
        guard pose.isVisible, let mesh else {
            return
        }

        entity.transform = Transform(scale: .one, rotation: BoardGeometry.world(pose.rotation), translation: BoardGeometry.world(pose.translation))
        let recolor = pose.isStone != isStone
        isStone = pose.isStone
        let deform = pose.deform
        let height = height
        let scale = max(attachmentScale, 0)
        let colors = isStone ? stoneColors : colors
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            guard let base = raw.baseAddress else {
                return
            }

            for k in local.indices {
                var p = local[k]
                if let anchor = anchors[k] {
                    p = anchor + (p - anchor) * scale
                }
                p = deform.apply(p, height: height)
                let o = base + k * VoxelRender.stride
                o.storeBytes(of: p.x, toByteOffset: 0, as: Float.self)
                o.storeBytes(of: p.y, toByteOffset: 4, as: Float.self)
                o.storeBytes(of: -p.z, toByteOffset: 8, as: Float.self)
                if recolor {
                    o.storeBytes(of: colors[k], toByteOffset: 12, as: UInt32.self)
                }
            }
        }
    }
}
