//
//  VoxelNoise.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// The research engine's noise and color helpers
/// (`research/voxel-art/site/p3-engine.js:8-33`), ported bit for bit so a
/// level built here matches the study. All integer math wraps at 32 bits
/// like JavaScript's `Math.imul` and `>>>`.
public enum VoxelNoise {
    /// A hash of four integers to `0 ..< 1`.
    @inlinable
    public static func hash(_ a: Int, _ b: Int, _ c: Int, _ s: Int = 0) -> Double {
        var h = UInt32(truncatingIfNeeded: Int32(truncatingIfNeeded: a)) &* 374_761_393
        h ^= UInt32(truncatingIfNeeded: Int32(truncatingIfNeeded: b)) &* 668_265_263
        h ^= UInt32(truncatingIfNeeded: Int32(truncatingIfNeeded: c)) &* 1_440_662_683
        h ^= UInt32(truncatingIfNeeded: Int32(truncatingIfNeeded: s) &+ 1) &* 2_246_822_519
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Double(h) / 4_294_967_296
    }

    /// JavaScript's `x | 0` for the doubles the research passes to `hash`.
    @inlinable
    public static func hash(_ a: Double, _ b: Double, _ c: Double, _ s: Int = 0) -> Double {
        hash(truncate(a), truncate(b), truncate(c), s)
    }

    @inlinable
    static func truncate(_ value: Double) -> Int {
        value.isFinite ? Int(Int32(truncatingIfNeeded: Int64(value.rounded(.towardZero)))) : 0
    }

    /// Smooth value noise on a `scale`-voxel lattice.
    @inlinable
    public static func vnoise(_ x: Double, _ z: Double, _ scale: Double, _ seed: Int) -> Double {
        let fx = x / scale, fz = z / scale
        let x0 = fx.rounded(.down), z0 = fz.rounded(.down)
        let tx = fx - x0, tz = fz - z0
        let sx = tx * tx * (3 - 2 * tx), sz = tz * tz * (3 - 2 * tz)
        let ix = Int(x0), iz = Int(z0)
        let a = hash(ix, 7, iz, seed), b = hash(ix + 1, 7, iz, seed)
        let c = hash(ix, 7, iz + 1, seed), d = hash(ix + 1, 7, iz + 1, seed)
        let top = a + (b - a) * sx, bottom = c + (d - c) * sx
        return top + (bottom - top) * sz
    }

    @inlinable
    public static func vnoise(_ x: Int, _ z: Int, _ scale: Double, _ seed: Int) -> Double {
        vnoise(Double(x), Double(z), scale, seed)
    }

    /// Two octaves of value noise.
    @inlinable
    public static func fbm(_ x: Double, _ z: Double, _ scale: Double, _ seed: Int) -> Double {
        vnoise(x, z, scale, seed) * 0.65 + vnoise(x, z, scale / 2.3, seed + 11) * 0.35
    }

    @inlinable
    public static func fbm(_ x: Int, _ z: Int, _ scale: Double, _ seed: Int) -> Double {
        fbm(Double(x), Double(z), scale, seed)
    }
}

/// Mulberry32, the research's seeded generator (`rng` in p3-engine.js).
public struct VoxelRandom: Sendable {
    private var state: UInt32

    public init(seed: Int) {
        self.state = UInt32(truncatingIfNeeded: Int32(truncatingIfNeeded: seed))
    }

    /// The next value in `0 ..< 1`.
    public mutating func next() -> Double {
        state = state &+ 0x6D2B_79F5
        var t = (state ^ (state >> 15)) &* (1 | state)
        t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
        return Double(t ^ (t >> 14)) / 4_294_967_296
    }

    /// The next value in `0 ..< bound`.
    public mutating func int(_ bound: Int) -> Int {
        min(bound - 1, Int(next() * Double(bound)))
    }
}

/// Colors as `0xRRGGBB` display (sRGB) integers, like the research.
public enum VoxelColor {
    @inlinable
    static func clamp255(_ value: Double) -> Int {
        // `!(value > 0)` also maps NaN to 0, as JavaScript's color math does.
        !(value > 0) ? 0 : value > 255 ? 255 : Int(value.rounded(.toNearestOrAwayFromZero))
    }

    /// Scales every channel by `factor`.
    @inlinable
    public static func shade(_ color: Int, _ factor: Double) -> Int {
        (clamp255(Double((color >> 16) & 255) * factor) << 16)
            | (clamp255(Double((color >> 8) & 255) * factor) << 8)
            | clamp255(Double(color & 255) * factor)
    }

    /// Brightness jitter of up to `amount` either way, chosen by `h` in `0 ..< 1`.
    @inlinable
    public static func jit(_ color: Int, _ amount: Double, _ h: Double) -> Int {
        shade(color, 1 + (h - 0.5) * 2 * amount)
    }

    @inlinable
    public static func mix(_ a: Int, _ b: Int, _ t: Double) -> Int {
        let ar = Double((a >> 16) & 255), ag = Double((a >> 8) & 255), ab = Double(a & 255)
        let br = Double((b >> 16) & 255), bg = Double((b >> 8) & 255), bb = Double(b & 255)
        return (clamp255(ar + (br - ar) * t) << 16) | (clamp255(ag + (bg - ag) * t) << 8) | clamp255(ab + (bb - ab) * t)
    }

    /// One of `colors`, chosen by `h` in `0 ..< 1`.
    @inlinable
    public static func pick<T>(_ items: [T], _ h: Double) -> T {
        items[min(items.count - 1, Int(h * Double(items.count)))]
    }

    /// Display RGB to linear, per channel (three.js `SRGBToLinear`).
    @inlinable
    public static func linear(_ color: Int) -> SIMD3<Float> {
        func channel(_ value: Int) -> Float {
            let c = Float(value) / 255
            return c < 0.04045 ? c * 0.077_399_38 : Float.pow(c * 0.947_867_3 + 0.052_132_7, 2.4)
        }
        return SIMD3(channel((color >> 16) & 255), channel((color >> 8) & 255), channel(color & 255))
    }
}

/// JavaScript's `Math.round`: halves round up, toward +∞.
@inlinable
public func jsRound(_ value: Double) -> Int {
    Int((value + 0.5).rounded(.down))
}

/// JavaScript's `Math.floor` to an integer.
@inlinable
public func jsFloor(_ value: Double) -> Int {
    Int(value.rounded(.down))
}

extension Float {
    @usableFromInline
    static func pow(_ base: Float, _ exponent: Float) -> Float {
        Float(Foundation.pow(Double(base), Double(exponent)))
    }
}
