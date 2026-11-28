//
//  AmbientAnimators.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import RealityKit
import simd
import VoxelBoard

/// Moves one ambient effect every frame. `time` is seconds since the board
/// appeared.
@MainActor
public protocol AmbientAnimator: AnyObject {
    func update(time: Double)
}

/// Makes animators for the ``AmbientEffect`` kinds a board asks for. A new
/// kind of motion (birds, falling leaves, smoke) is one `register` call;
/// boards asking for a kind nobody registered just stay still.
@MainActor
public enum AmbientAnimatorRegistry {
    /// Builds an animator for an effect. `pivot` is the piece's pivot
    /// entity (in voxel units, under the board) when the effect moves a
    /// piece; `layer` is where new entities (particles) go.
    public typealias Factory = (_ effect: AmbientEffect, _ pivot: Entity?, _ layer: Entity) -> (any AmbientAnimator)?

    private static var factories: [String: Factory] = [
        "spin": { effect, pivot, _ in pivot.map { SpinAnimator(effect, pivot: $0) } },
        "bob": { effect, pivot, _ in pivot.map { BobAnimator(effect, pivot: $0) } },
        "drift": { effect, pivot, _ in pivot.map { DriftAnimator(effect, pivot: $0) } },
    ]

    public static func register(_ kind: String, _ factory: @escaping Factory) {
        factories[kind] = factory
    }

    public static var kinds: [String] {
        factories.keys.sorted()
    }

    static func make(_ effect: AmbientEffect, pivot: Entity?, layer: Entity) -> (any AmbientAnimator)? {
        factories[effect.kind]?(effect, pivot, layer)
    }
}

/// Turns a piece about its pivot: `axis` (0 x, 1 y, 2 z), `speed` rad/s.
final class SpinAnimator: AmbientAnimator {
    let pivot: Entity
    let axis: SIMD3<Float>
    let speed: Float
    let base: simd_quatf

    init(_ effect: AmbientEffect, pivot: Entity) {
        self.pivot = pivot
        let index = Int(effect.parameters["axis"] ?? 1)
        var axis = SIMD3<Float>.zero
        axis[max(0, min(2, index))] = 1
        self.axis = axis
        self.speed = effect.parameters["speed"] ?? 0.8
        self.base = pivot.orientation
    }

    func update(time: Double) {
        pivot.orientation = simd_quatf(angle: Float(time) * speed, axis: axis) * base
    }
}

/// Floats a piece up and down: `amplitude` voxels over `period` seconds.
final class BobAnimator: AmbientAnimator {
    let pivot: Entity
    let base: SIMD3<Float>
    let amplitude: Float
    let period: Float
    let phase: Float

    init(_ effect: AmbientEffect, pivot: Entity) {
        self.pivot = pivot
        self.base = pivot.position
        self.amplitude = effect.parameters["amplitude"] ?? 0.6
        self.period = max(0.1, effect.parameters["period"] ?? 3)
        self.phase = Float(VoxelNoise.hash(Int(effect.position.x), Int(effect.position.y), Int(effect.position.z))) * 2 * .pi
    }

    func update(time: Double) {
        let a = Float(time) / period * 2 * .pi + phase
        pivot.position = base + SIMD3(0, amplitude * sin(a), 0)
        pivot.orientation = simd_quatf(angle: 0.04 * sin(a * 0.5), axis: [1, 0, 0])
    }
}

/// Slides a piece back and forth: `dx`, `dz` voxels/s, turning back after
/// `range` voxels.
final class DriftAnimator: AmbientAnimator {
    let pivot: Entity
    let base: SIMD3<Float>
    let velocity: SIMD3<Float>
    let range: Float

    init(_ effect: AmbientEffect, pivot: Entity) {
        self.pivot = pivot
        self.base = pivot.position
        self.velocity = SIMD3(effect.parameters["dx"] ?? 1, 0, effect.parameters["dz"] ?? 0)
        self.range = max(1, effect.parameters["range"] ?? 12)
    }

    func update(time: Double) {
        let speed = simd_length(velocity)
        guard speed > 0 else {
            return
        }

        // A smooth ping-pong over `range`.
        let travel = Float(time) * speed / range
        let s = (1 - cos(travel * .pi)) / 2
        pivot.position = base + simd_normalize(velocity) * (s * range - range / 2)
    }
}
