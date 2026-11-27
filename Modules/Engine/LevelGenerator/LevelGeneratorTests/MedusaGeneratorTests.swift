//
//  MedusaGeneratorTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelGenerator
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Testing

private func configuration(seed: UInt64 = 7, medusas: FeatureLimit) -> GeneratorConfiguration {
    var configuration = GeneratorConfiguration(seed: seed, populationSize: 16, generations: 12, minTurns: 4, minMinotaurActiveRatio: 0.3, minDecisionRatio: 0, resultCount: 5)
    configuration.featureLimits.medusas = medusas
    return configuration
}

/// Medusa faces in the generator (`docs/features/medusa-wall.md`).
@Suite(.timeLimit(.minutes(1)))
struct MedusaGeneratorTests {
    @Test(arguments: [(1, 2), (0, 3), (2, 2)])
    func generatedFacesStayWithinLimitsOnWalls(min: Int, max: Int) throws {
        let base = Level.random(width: 7, height: 7, density: 0.2, seed: 23)
        let configuration = configuration(medusas: FeatureLimit(min: min, max: max))
        let result = LevelGenerator.run(base: base, configuration: configuration)
        #expect(!result.levels.isEmpty)
        for generated in result.levels {
            let level = generated.level
            #expect(level.isValid, "\(level.issues)")
            #expect((min ... max).contains(level.features.medusas.count))
            for face in level.features.medusas {
                #expect(level.edges.hasWall(at: face.tile, side: face.side))
            }
            let solution = try #require(LevelSolver.solve(level, weights: configuration.weights).startSolution)
            #expect(solution.summary == level.solverSummary)
        }
    }

    @Test func lockedFacesAndTheirWallsStay() {
        var base = Level.random(width: 7, height: 7, density: 0.1, seed: 29)
        let face = MedusaFace(tile: Tile(x: 3, y: 3), side: .north)
        base.edges.setWall(face.edge, true)
        base.features.setMedusa(face, true)
        base.features.setLocked(face.tile, true)
        let byEdge = MedusaFace(tile: Tile(x: 5, y: 2), side: .east)
        base.edges.setWall(byEdge.edge, true)
        base.edges.setLock(byEdge.edge, .wall)
        base.features.setMedusa(byEdge, true)
        let result = LevelGenerator.run(base: base, configuration: configuration(medusas: FeatureLimit(min: 0, max: 1)))
        #expect(!result.levels.isEmpty)
        for generated in result.levels {
            let level = generated.level
            #expect(level.features.hasMedusa(face))
            #expect(level.features.hasMedusa(byEdge))
            #expect(level.edges.hasWall(face.edge))
            #expect(level.isValid, "\(level.issues)")
        }
    }

    @Test func unlockedFacesAreRemovedWhenTheLimitIsZero() {
        let base = Level.random(width: 7, height: 7, density: 0.3, seed: 31, medusas: 3)
        let result = LevelGenerator.run(base: base, configuration: configuration(medusas: FeatureLimit()))
        for generated in result.levels {
            #expect(generated.level.features.medusas.isEmpty)
        }
    }

    @Test func facesAndPlatesTogetherStayValidAndDeterministic() {
        let base = Level.random(width: 6, height: 6, density: 0.25, seed: 8, plates: 1, medusas: 1)
        var config = configuration(seed: 4, medusas: FeatureLimit(min: 1, max: 3))
        config.featureLimits.plates = FeatureLimit(min: 1, max: 2)
        let first = LevelGenerator.run(base: base, configuration: config)
        let second = LevelGenerator.run(base: base, configuration: config)
        #expect(first.levels == second.levels)
        for generated in first.levels {
            #expect(generated.level.isValid, "\(generated.level.issues)")
        }
    }
}
