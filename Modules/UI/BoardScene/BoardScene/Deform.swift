//
//  Deform.swift
//  Copyright © 2026 Theseus.
//

import simd

/// Per-vertex squash and stretch, anchored at the bottom center of an actor
/// (`SDL/src/render/renderer.c:78-93`, `actor_render.h:50-69`).
///
/// - `squash` scales height, with volume kept by `1/√squash` across.
/// - `flare` widens the base, tapering to nothing at the top.
/// - `lean` shears the top by an absolute offset (grid x, z), not an angle.
/// - `squish` compresses along the horizontal `squishDirection`.
public struct Deform: Equatable, Sendable {
    public var squash: Float = 1
    public var flare: Float = 0
    public var lean: SIMD2<Float> = .zero
    public var squishDirection: SIMD2<Float> = .zero
    public var squish: Float = 0

    public static let identity = Deform()

    public init(squash: Float = 1, flare: Float = 0, lean: SIMD2<Float> = .zero, squishDirection: SIMD2<Float> = .zero, squish: Float = 0) {
        self.squash = squash
        self.flare = flare
        self.lean = lean
        self.squishDirection = squishDirection
        self.squish = squish
    }

    /// Deforms a local position (base at `y = 0`) of a body `height` tall.
    /// Local axes match grid space (x east, y up, z north).
    @inline(__always)
    public func apply(_ point: SIMD3<Float>, height: Float) -> SIMD3<Float> {
        var p = point
        let t = min(max(p.y / height, 0), 1)
        p.y *= squash
        var xz = SIMD2(p.x, p.z) * (1 / max(squash, 0.01).squareRoot())
        xz *= 1 + flare * max(1 - t, 0)
        xz += lean * t
        let projection = simd_dot(xz, squishDirection)
        xz -= squishDirection * projection * squish
        return SIMD3(xz.x, p.y, xz.y)
    }

    /// A damped landing wobble (`A sin(ωt) e^(−kt)`), with the flare it
    /// implies when the wobble dips below rest.
    public static func wobble(time: Float, amplitude: Float, frequency: Float, decay: Float, flareGain: Float) -> Deform {
        let w = amplitude * sin(time * frequency) * exp(-time * decay)
        let squash = 1 + w
        return Deform(squash: squash, flare: max(0, (1 - squash) * flareGain))
    }

    /// Theseus after a hop lands (`puzzle_scene.c:3262-3271`), 0.18 s.
    public static func theseusWobble(_ time: Float) -> Deform {
        wobble(time: time, amplitude: 0.04, frequency: 22, decay: 18, flareGain: 0.3)
    }

    /// The Minotaur after his last step lands (`puzzle_scene.c:2716-2726`), 0.20 s.
    public static func minotaurWobble(_ time: Float) -> Deform {
        wobble(time: time, amplitude: 0.06, frequency: 20, decay: 14, flareGain: 0.4)
    }

    public static let theseusWobbleDuration: Float = 0.18
    public static let minotaurWobbleDuration: Float = 0.20

    /// The stretch of a hazard death or teleport (`squash = 1 + 2u²`).
    public static func taffy(_ squash: Float) -> Deform {
        Deform(squash: squash, flare: -(1 - 1 / squash.squareRoot()) * 0.5)
    }
}
