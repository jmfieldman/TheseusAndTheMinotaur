//
//  BoardFraming.swift
//  Copyright © 2026 Theseus.
//

/// Where the level screen's camera looks, relative to its board: the floor
/// point at the middle of the screen (tiles from the board's north-west
/// corner, z southward) and the half width in view (tiles). A biome map
/// aims its zoom at exactly this, so the switch to the level matches.
public struct BoardFraming: Equatable, Sendable {
    public var x: Double
    public var z: Double
    public var halfWidth: Double

    public init(x: Double, z: Double, halfWidth: Double) {
        self.x = x
        self.z = z
        self.halfWidth = halfWidth
    }
}
