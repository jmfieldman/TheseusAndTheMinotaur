//
//  FeatureGridTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel
import LevelModelTestHelpers
import Testing

struct FeatureGridTests {
    @Test func tilesHoldFeatures() {
        var grid = FeatureGrid(width: 5, height: 4)
        #expect(grid.isEmpty)
        grid[Tile(x: 2, y: 1)] = .spikes
        #expect(grid[Tile(x: 2, y: 1)].contains(.spikes))
        #expect(grid.occupiedTiles == [Tile(x: 2, y: 1)])
        #expect(grid.tiles(with: .spikes) == [Tile(x: 2, y: 1)])
        // Off-board reads are empty and writes are ignored.
        grid[Tile(x: 9, y: 9)] = .spikes
        #expect(grid[Tile(x: 9, y: 9)].isEmpty)
        #expect(grid.occupiedTiles.count == 1)
    }

    @Test func resizeKeepsWhatFits() {
        var level = Level.random(width: 6, height: 6, density: 0.2, seed: 3)
        level.features[Tile(x: 1, y: 1)] = .spikes
        level.features[Tile(x: 5, y: 5)] = .spikes
        level.resize(width: 4, height: 4)
        #expect(level.features.width == 4)
        #expect(level.features.tiles(with: .spikes) == [Tile(x: 1, y: 1)])
        #expect(level.edges.width == 4)
    }

    @Test func spikesRoundTripThroughJSON() throws {
        let level = Level.random(width: 6, height: 6, density: 0.3, seed: 8, spikes: 4)
        #expect(level.features.tiles(with: .spikes).count == 4)
        let data = try LevelCoding.encode(level)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"spikes\""))
        #expect(try LevelCoding.decode(data) == level)
    }

    @Test func filesWithoutFeaturesStillDecode() throws {
        let level = Level.random(width: 5, height: 5, density: 0.3, seed: 2)
        var object = try #require(JSONSerialization.jsonObject(with: LevelCoding.encode(level)) as? [String: Any])
        object.removeValue(forKey: "features")
        let decoded = try LevelCoding.decode(JSONSerialization.data(withJSONObject: object))
        #expect(decoded.features.isEmpty)
        #expect(decoded == level)
    }

    @Test func unknownFeatureKindsAreRejected() throws {
        let level = Level.random(width: 5, height: 5, density: 0.3, seed: 2)
        var object = try #require(JSONSerialization.jsonObject(with: LevelCoding.encode(level)) as? [String: Any])
        object["features"] = [["x": 1, "y": 1, "kinds": ["lava"]]]
        #expect(throws: DecodingError.self) {
            try LevelCoding.decode(JSONSerialization.data(withJSONObject: object))
        }
    }

    @Test func locksRoundTripIncludingEmptyTiles() throws {
        var level = Level.random(width: 6, height: 6, density: 0.2, seed: 6, spikes: 3)
        let spike = level.features.tiles(with: .spikes)[0]
        let empty = try #require(level.edges.interiorEdges.map(\.tile).first { level.features[$0].isEmpty })
        level.features.setLocked(spike, true)
        level.features.setLocked(empty, true)
        #expect(Set(level.features.lockedTiles) == [spike, empty])
        let decoded = try LevelCoding.decode(LevelCoding.encode(level))
        #expect(decoded == level)
        #expect(decoded.features.isLocked(empty))
        #expect(decoded.features[empty].isEmpty)
        // Resizing keeps locks that fit.
        level.resize(width: 4, height: 4)
        #expect(level.features.lockedTiles.allSatisfy { $0.x < 4 && $0.y < 4 })
    }

    @Test func spikesCantSitOnDoors() {
        var level = Level.random(width: 6, height: 6, density: 0.2, seed: 4)
        level.features[level.entrance.tile] = .spikes
        #expect(level.issues.contains(.featureOnEntrance))
        level.features[level.entrance.tile] = []
        level.features[level.exit.tile] = .spikes
        #expect(level.issues.contains(.featureOnExit))
        level.features[level.exit.tile] = []
        // The Minotaur may start on spikes.
        level.features[level.minotaurStart] = .spikes
        #expect(level.isValid)
    }

    @Test func asciiSpikes() {
        let level = Level.ascii([
            "+-+-+-+-+",
            "|S     M|",
            "+ + + + +",
            "|  S    |",
            "+ + + + +",
            "|       |",
            "+ + + + +",
            "|T     E|",
            "+-+-+-+-+",
        ])
        #expect(Set(level.features.tiles(with: .spikes)) == [Tile(x: 0, y: 3), Tile(x: 1, y: 2)])
        #expect(Level.ascii(level.asciiArt).features == level.features)
    }
}
