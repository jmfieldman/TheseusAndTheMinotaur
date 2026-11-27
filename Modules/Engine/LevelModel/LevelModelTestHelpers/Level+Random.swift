//
//  Level+Random.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// A small deterministic PRNG for test fixtures (independent of the
/// generator's, so fixtures never change when the generator does).
public struct FixtureRandom {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    }

    public mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        var value = state
        value ^= value >> 33
        value &*= 0xFF51_AFD7_ED55_8CCD
        value ^= value >> 33
        return value
    }

    public mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }

    public mutating func chance(_ probability: Double) -> Bool {
        Double(next() >> 11) * 0x1.0P-53 < probability
    }
}

public extension Level {
    /// A valid random level: entrance on the west edge, exit on the east
    /// edge, the Minotaur anywhere else, interior walls at `density`.
    /// `plates` weight plates each link 1–3 random interior edges within 3
    /// tiles (walls or openings as they fell), never a door edge.
    /// `medusas` faces hang on random walls (interior walls, or the outer
    /// wall away from the doors), never on a plate's linked edge.
    static func random(width: Int, height: Int, density: Double, seed: UInt64, spikes: Int = 0, plates: Int = 0, medusas: Int = 0) -> Level {
        var rng = FixtureRandom(seed: seed)
        var edges = EdgeGrid(width: width, height: height)
        for edge in edges.interiorEdges where rng.chance(density) {
            edges.setWall(edge, true)
        }
        let entrance = Tile(x: 0, y: rng.below(height))
        let exit = Tile(x: width - 1, y: rng.below(height))
        var minotaur = entrance
        while minotaur == entrance || minotaur == exit {
            minotaur = Tile(x: rng.below(width), y: rng.below(height))
        }
        var features = FeatureGrid(width: width, height: height)
        var placed = 0
        var attempts = 0
        while placed < spikes, attempts < 1000 {
            attempts += 1
            let tile = Tile(x: rng.below(width), y: rng.below(height))
            guard tile != entrance, tile != exit, features[tile].isEmpty else {
                continue
            }

            features[tile] = .spikes
            placed += 1
        }
        placed = 0
        attempts = 0
        let interior = edges.interiorEdges
        while placed < plates, attempts < 1000 {
            attempts += 1
            let tile = Tile(x: rng.below(width), y: rng.below(height))
            guard tile != entrance, tile != exit, features[tile].isEmpty else {
                continue
            }

            features[tile] = .plate
            placed += 1
            let nearby = interior.filter { abs($0.tile.x - tile.x) + abs($0.tile.y - tile.y) <= 3 && features.plate(linking: $0) == nil }
            for _ in 0 ..< 1 + rng.below(3) where !nearby.isEmpty {
                features.setLink(nearby[rng.below(nearby.count)], to: tile)
            }
        }
        placed = 0
        attempts = 0
        while placed < medusas, attempts < 1000 {
            attempts += 1
            let tile = Tile(x: rng.below(width), y: rng.below(height))
            let side = Direction.allCases[rng.below(4)]
            let face = MedusaFace(tile: tile, side: side)
            let door = Door(tile: tile, side: side)
            guard edges.hasWall(at: tile, side: side), door != Door(tile: entrance, side: .west), door != Door(tile: exit, side: .east),
                  features.plate(linking: face.edge) == nil, !features.hasMedusa(face)
            else {
                continue
            }

            features.setMedusa(face, true)
            placed += 1
        }
        return Level(
            id: "random-\(seed)",
            width: width,
            height: height,
            entrance: Door(tile: entrance, side: .west),
            exit: Door(tile: exit, side: .east),
            minotaurStart: minotaur,
            edges: edges,
            features: features,
        )
    }
}
