//
//  SDLMath.swift
//  Copyright © 2026 Theseus.
//

import simd

/// Easing curves, noise and seeded randomness, ported from the SDL
/// prototype so motion and procedural surfaces match it exactly
/// (`SDL/src/engine/tween.c:5-47`, `SDL/src/render/renderer.c:163-187`,
/// `SDL/src/render/diorama_gen.c:29-62`).
public enum Ease {
    public static func outQuad(_ t: Float) -> Float {
        t * (2 - t)
    }

    public static func inQuad(_ t: Float) -> Float {
        t * t
    }

    public static func inOutQuad(_ t: Float) -> Float {
        t < 0.5 ? 2 * t * t : -1 + (4 - 2 * t) * t
    }

    public static func outCubic(_ t: Float) -> Float {
        let u = t - 1
        return u * u * u + 1
    }

    /// 0 → 1 at the middle → 0.
    public static func parabolicArc(_ t: Float) -> Float {
        4 * t * (1 - t)
    }

    public static func smooth(_ u: Float) -> Float {
        let u = min(max(u, 0), 1)
        return u * u * (3 - 2 * u)
    }

    public static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        guard edge1 != edge0 else {
            return x < edge0 ? 0 : 1
        }

        return smooth((x - edge0) / (edge1 - edge0))
    }

    public static func clamp01(_ x: Float) -> Float {
        min(max(x, 0), 1)
    }
}

/// The shader noise the SDL renderer used for walls and floors.
public enum ShaderNoise {
    @inline(__always)
    public static func fract(_ x: Float) -> Float {
        x - x.rounded(.down)
    }

    /// `hash2d` (Dave Hoskins' hash without sine).
    public static func hash2d(_ p: SIMD2<Float>) -> Float {
        var p3 = SIMD3(fract(p.x * 0.1031), fract(p.y * 0.1030), fract(p.x * 0.0973))
        let d = simd_dot(p3, SIMD3(p3.y, p3.z, p3.x) + 33.33)
        p3 += d
        return fract((p3.x + p3.y) * p3.z)
    }

    /// Bilinear value noise with a smoothstep fade.
    public static func valueNoise(_ p: SIMD2<Float>) -> Float {
        let i = SIMD2(p.x.rounded(.down), p.y.rounded(.down))
        let f = p - i
        let u = f * f * (3 - 2 * f)
        let a = hash2d(i)
        let b = hash2d(i + SIMD2(1, 0))
        let c = hash2d(i + SIMD2(0, 1))
        let d = hash2d(i + SIMD2(1, 1))
        return a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y
    }

    /// Four octaves, amplitude halving, frequency × 2.17.
    public static func fbm(_ p: SIMD2<Float>) -> Float {
        var value: Float = 0
        var amplitude: Float = 0.5
        var q = p
        for _ in 0 ..< 4 {
            value += amplitude * valueNoise(q)
            q *= 2.17
            amplitude *= 0.5
        }
        return value
    }
}

/// The diorama generator's random stream: djb2 of the level id seeds a
/// xorshift32. One stream is shared by every generation step, in order.
public struct DioramaRandom {
    private var state: UInt32

    public init(levelID: String) {
        var h: UInt32 = 5381
        for byte in levelID.utf8 {
            h = h &* 33 &+ UInt32(byte)
        }
        self.state = h == 0 ? 1 : h
    }

    public mutating func next() -> UInt32 {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return state
    }

    /// 0 ..< 1.
    public mutating func float() -> Float {
        Float(next() & 0x7FFFFF) / Float(0x800000)
    }

    /// -range ... range.
    public mutating func jitter(_ range: Float) -> Float {
        (float() * 2 - 1) * range
    }
}
