//
//  SplitMix64.swift
//  Copyright © 2026 Theseus.
//

/// A tiny, fast, seedable random number generator, so generator runs are
/// reproducible on every platform.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A uniform value in `0 ..< bound` (bound > 0).
    @inlinable
    public mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }

    /// A uniform value in `[0, 1)`.
    @inlinable
    public mutating func unit() -> Double {
        Double(next() >> 11) * 0x1.0P-53
    }
}
