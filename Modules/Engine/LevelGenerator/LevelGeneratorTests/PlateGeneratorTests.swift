//
//  PlateGeneratorTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelGenerator
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Testing

private func configuration(seed: UInt64 = 7, plates: FeatureLimit, links: FeatureLimit = FeatureLimit(min: 1, max: 2)) -> GeneratorConfiguration {
    var configuration = GeneratorConfiguration(seed: seed, populationSize: 16, generations: 12, minTurns: 4, minMinotaurActiveRatio: 0.3, minDecisionRatio: 0, resultCount: 5)
    configuration.featureLimits.plates = plates
    configuration.plateLinks = links
    return configuration
}

private func distance(_ tile: Tile, _ edge: Edge) -> Int {
    min(abs(edge.tile.x - tile.x) + abs(edge.tile.y - tile.y), abs(edge.neighbor.x - tile.x) + abs(edge.neighbor.y - tile.y))
}

/// Weight plates in the generator (`docs/features/weight-plate.md`).
@Suite(.timeLimit(.minutes(1)))
struct PlateGeneratorTests {
    @Test(arguments: [(1, 2), (2, 3), (0, 1)])
    func generatedPlatesStayWithinLimitsAndReach(min: Int, max: Int) throws {
        let base = Level.random(width: 7, height: 7, density: 0.15, seed: 21)
        let configuration = configuration(plates: FeatureLimit(min: min, max: max))
        let result = LevelGenerator.run(base: base, configuration: configuration)
        #expect(!result.levels.isEmpty)
        for generated in result.levels {
            let level = generated.level
            #expect(level.isValid)
            let plates = level.features.plates
            #expect((min ... max).contains(plates.count))
            for plate in plates {
                #expect(plate != level.entrance.tile && plate != level.exit.tile)
                #expect(!level.features[plate].contains(.spikes))
                let links = level.features.links(of: plate)
                #expect((1 ... 2).contains(links.count))
                for edge in links {
                    #expect(distance(plate, edge) <= configuration.plateLinkReach)
                    #expect(level.edges.isInterior(edge))
                }
            }
            #expect(Set(level.features.links.map(\.edge)).count == level.features.links.count)
            // The cached summary matches a fresh solve of the written level,
            // so the generator's compiled plates match the level's.
            let solution = try #require(LevelSolver.solve(level, weights: configuration.weights).startSolution)
            #expect(solution.summary == level.solverSummary)
        }
    }

    @Test func lockedPlatesKeepEverything() throws {
        var base = Level.random(width: 7, height: 7, density: 0.2, seed: 33, plates: 2)
        for plate in base.features.plates {
            base.features.setLocked(plate, true)
        }
        let lockedLinks = base.features.links
        let result = LevelGenerator.run(base: base, configuration: configuration(plates: FeatureLimit(min: 0, max: 2)))
        #expect(!result.levels.isEmpty)
        for generated in result.levels {
            let level = generated.level
            for link in lockedLinks {
                #expect(level.features.plate(linking: link.edge) == link.plate)
                // Rest states (door or gate) are fixed too.
                #expect(level.edges.hasWall(link.edge) == base.edges.hasWall(link.edge))
            }
            let solution = try #require(LevelSolver.solve(level, weights: configuration(plates: FeatureLimit(min: 0, max: 2)).weights).startSolution)
            #expect(solution.summary == level.solverSummary)
        }
    }

    @Test func aLockedLinkPinsItsPlateAndOnlyThatLink() {
        var base = Level.random(width: 7, height: 7, density: 0, seed: 41)
        let plate = Tile(x: 3, y: 3)
        let lockedEdge = Edge(tile: plate, side: .north)
        let freeEdge = Edge(tile: plate, side: .east)
        base.features[plate] = .plate
        base.features.setLink(lockedEdge, to: plate)
        base.features.setLink(freeEdge, to: plate)
        base.edges.setWall(lockedEdge, true)
        base.edges.setLock(lockedEdge, .wall)
        let result = LevelGenerator.run(base: base, configuration: configuration(seed: 9, plates: FeatureLimit(min: 1, max: 1), links: FeatureLimit(min: 0, max: 2)))
        #expect(!result.levels.isEmpty)
        for generated in result.levels {
            let level = generated.level
            #expect(level.features[plate].contains(.plate))
            #expect(level.features.plate(linking: lockedEdge) == plate)
            #expect(level.edges.hasWall(lockedEdge))
            #expect(level.features.plates == [plate])
        }
    }

    @Test func unlockedPlatesAreRemovedWhenTheLimitIsZero() {
        let base = Level.random(width: 7, height: 7, density: 0.1, seed: 31, plates: 3)
        let result = LevelGenerator.run(base: base, configuration: configuration(plates: FeatureLimit()))
        for generated in result.levels {
            #expect(generated.level.features.plates.isEmpty)
            #expect(generated.level.features.links.isEmpty)
        }
    }

    @Test func plateGenerationIsDeterministic() {
        let base = Level.random(width: 6, height: 6, density: 0.2, seed: 5, spikes: 2, plates: 1)
        var config = configuration(seed: 12, plates: FeatureLimit(min: 1, max: 3))
        config.featureLimits.spikes = FeatureLimit(min: 0, max: 2)
        let first = LevelGenerator.run(base: base, configuration: config)
        let second = LevelGenerator.run(base: base, configuration: config)
        #expect(first.levels == second.levels)
        for generated in first.levels {
            for plate in generated.level.features.plates {
                #expect(!generated.level.features[plate].contains(.spikes))
            }
        }
    }
}
