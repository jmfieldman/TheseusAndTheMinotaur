//
//  MechanicsGeneratorTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelGenerator
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Testing

/// The generator keeps the newer mechanisms fixed and evolves walls around
/// them (`docs/engineering/mechanics-build-log.md`).
@Suite(.timeLimit(.minutes(1)))
struct MechanicsGeneratorTests {
    @Test(arguments: Level.RandomMechanic.allCases)
    func generatorKeepsMechanismsAndSolvesWithThem(mechanic: Level.RandomMechanic) throws {
        var base = Level.randomMechanics(seed: 77, mechanics: [mechanic], count: 2)
        base = Level(
            id: base.id,
            width: 7,
            height: 6,
            entrance: base.entrance,
            exit: Door(tile: Tile(x: 6, y: base.exit.tile.y), side: .east),
            minotaurStart: base.minotaurStart,
            edges: base.edges.resized(width: 7, height: 6),
            features: base.features.resized(width: 7, height: 6),
        )
        try #require(base.issues.isEmpty, "\(base.issues)")
        let configuration = GeneratorConfiguration(seed: 3, populationSize: 12, generations: 6, minTurns: 3, minMinotaurActiveRatio: 0, minDecisionRatio: 0, resultCount: 3)
        let result = LevelGenerator.run(base: base, configuration: configuration)
        #expect(!result.levels.isEmpty, "no level generated around \(mechanic)")
        for generated in result.levels {
            let level = generated.level
            #expect(level.isValid, "\(level.issues)")
            #expect(level.features.mechanisms == base.features.mechanisms)
            for tile in base.features.occupiedTiles where !base.features[tile].intersection([.pit, .crumbling, .ice, .conveyor, .teleporter, .toggle]).isEmpty {
                #expect(level.features[tile].intersection([.pit, .crumbling, .ice, .conveyor, .teleporter, .toggle]) == base.features[tile].intersection([.pit, .crumbling, .ice, .conveyor, .teleporter, .toggle]))
            }
            // The cached summary matches a fresh solve of the written level.
            let solution = try #require(LevelSolver.solve(level, weights: configuration.weights).startSolution)
            #expect(solution.summary == level.solverSummary)
        }
    }

    @Test func generatorPlacesTileMechanicsWithinLimits() throws {
        let base = Level.random(width: 7, height: 6, density: 0.15, seed: 41)
        var configuration = GeneratorConfiguration(seed: 9, populationSize: 14, generations: 8, minTurns: 3, minMinotaurActiveRatio: 0, minDecisionRatio: 0, resultCount: 4)
        configuration.featureLimits.crumbling = FeatureLimit(min: 1, max: 1)
        configuration.featureLimits.ice = FeatureLimit(min: 0, max: 2)
        configuration.featureLimits.conveyors = FeatureLimit(min: 1, max: 1)
        configuration.featureLimits.teleporters = FeatureLimit(min: 1, max: 1)
        let result = LevelGenerator.run(base: base, configuration: configuration)
        #expect(!result.levels.isEmpty)
        for generated in result.levels {
            let level = generated.level
            #expect(level.isValid, "\(level.issues)")
            let features = level.features
            #expect(features.tiles(with: .pit).isEmpty)
            #expect(features.tiles(with: .crumbling).count == 1)
            #expect(features.tiles(with: .ice).count <= 2)
            #expect(features.conveyors.count == 1)
            #expect(features.teleporters.count == 1)
            // Never stacked.
            for tile in features.occupiedTiles {
                #expect(features[tile].rawValue.nonzeroBitCount == 1, "stacked at \(tile)")
            }
            let solution = try #require(LevelSolver.solve(level, weights: configuration.weights).startSolution)
            #expect(solution.summary == level.solverSummary)
        }
    }
}
