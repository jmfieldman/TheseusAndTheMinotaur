//
//  LevelGeneratorTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameRules
import LevelGenerator
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Synchronization
import Testing

/// A small, fast configuration so the suite stays quick in Debug builds.
private func quickConfiguration(seed: UInt64 = 7) -> GeneratorConfiguration {
    GeneratorConfiguration(seed: seed, populationSize: 16, generations: 12, minTurns: 4, minMinotaurActiveRatio: 0.3, resultCount: 5)
}

private func baseLevel(size: Int = 6) -> Level {
    Level.random(width: size, height: size, density: 0, seed: 11)
}

/// A hang (deadlock or infinite loop) fails after a minute instead of stalling the run.
@Suite(.timeLimit(.minutes(1)))
struct LevelGeneratorTests {
    @Test func sameSeedSameResult() {
        let first = LevelGenerator.run(base: baseLevel(), configuration: quickConfiguration())
        let second = LevelGenerator.run(base: baseLevel(), configuration: quickConfiguration())
        #expect(first.levels == second.levels)
        #expect(first.evaluations == second.evaluations)
        #expect(!first.levels.isEmpty)
    }

    @Test func differentSeedsExploreDifferently() {
        let first = LevelGenerator.run(base: baseLevel(), configuration: quickConfiguration(seed: 1))
        let second = LevelGenerator.run(base: baseLevel(), configuration: quickConfiguration(seed: 2))
        #expect(first.levels.map(\.level.edges) != second.levels.map(\.level.edges))
    }

    @Test func resultsAreValidSolvableAndHonest() throws {
        let configuration = quickConfiguration()
        let result = LevelGenerator.run(base: baseLevel(), configuration: configuration)
        for generated in result.levels {
            let level = generated.level
            #expect(level.isValid)
            let summary = try #require(level.solverSummary)
            #expect(summary.turnsToExit >= configuration.minTurns)
            // The cached summary must match a fresh solve of the level.
            let solution = try #require(LevelSolver.solve(level, weights: configuration.weights).startSolution)
            #expect(solution.summary == summary)
            #expect(generated.statistics == solution.statistics)
            #expect(generated.fitness == summary.interest)
            #expect(level.generation?.seed == configuration.seed)
        }
        // Best first, and distinct.
        for (first, second) in zip(result.levels, result.levels.dropFirst()) {
            #expect(first.fitness >= second.fitness)
        }
        #expect(Set(result.levels.map(\.level)).count == result.levels.count)
    }

    @Test func locksAndDoorsAreRespected() {
        var base = baseLevel()
        let lockedWall = Edge(tile: Tile(x: 2, y: 2), side: .north)
        let lockedOpen = Edge(tile: Tile(x: 3, y: 1), side: .east)
        base.edges.setLock(lockedWall, .wall)
        base.edges.setLock(lockedOpen, .open)
        // Lock every edge in the first row too.
        for x in 0 ..< base.width {
            base.edges.setLock(Edge(tile: Tile(x: x, y: 0), side: .north), .open)
        }
        let result = LevelGenerator.run(base: base, configuration: quickConfiguration())
        #expect(!result.levels.isEmpty)
        for generated in result.levels {
            let level = generated.level
            #expect(level.entrance == base.entrance)
            #expect(level.exit == base.exit)
            for edge in base.edges.interiorEdges where base.edges.lock(edge) != .soft {
                #expect(level.edges.lock(edge) == base.edges.lock(edge))
                #expect(level.edges.hasWall(edge) == base.edges.hasWall(edge))
            }
        }
    }

    @Test func resultsAreDiverse() {
        var configuration = quickConfiguration()
        configuration.minimumWallDifference = 5
        let result = LevelGenerator.run(base: baseLevel(), configuration: configuration)
        let levels = result.levels.map(\.level)
        for (index, first) in levels.enumerated() {
            for second in levels.dropFirst(index + 1) where first.minotaurStart == second.minotaurStart {
                let differing = first.edges.interiorEdges.count(where: { first.edges.hasWall($0) != second.edges.hasWall($0) })
                #expect(differing >= 5)
            }
        }
    }

    @Test func lockedSpikesArePreservedAndScored() throws {
        var base = Level.random(width: 7, height: 7, density: 0, seed: 31, spikes: 5)
        for tile in base.features.tiles(with: .spikes) {
            base.features.setLocked(tile, true)
        }
        var configuration = quickConfiguration()
        configuration.weights.minotaurSpikeBlock = 10
        let result = LevelGenerator.run(base: base, configuration: configuration)
        #expect(!result.levels.isEmpty)
        for generated in result.levels {
            #expect(generated.level.features == base.features)
            let solution = try #require(LevelSolver.solve(generated.level, weights: configuration.weights).startSolution)
            #expect(solution.summary == generated.level.solverSummary)
        }
    }

    @Test func unlockedSpikesAreRemovedWhenTheLimitIsZero() {
        let base = Level.random(width: 7, height: 7, density: 0, seed: 31, spikes: 5)
        let result = LevelGenerator.run(base: base, configuration: quickConfiguration())
        for generated in result.levels {
            #expect(generated.level.features.tiles(with: .spikes).isEmpty)
        }
    }

    @Test(arguments: [(0, 3), (2, 2), (1, 6)])
    func generatedSpikesStayWithinLimits(min: Int, max: Int) throws {
        var base = baseLevel(size: 7)
        // One locked spike, one locked empty tile, and both door tiles.
        let lockedSpike = Tile(x: 3, y: 3)
        let reserved = Tile(x: 4, y: 4)
        base.features[lockedSpike] = .spikes
        base.features.setLocked(lockedSpike, true)
        base.features.setLocked(reserved, true)
        var configuration = quickConfiguration()
        configuration.featureLimits.spikes = FeatureLimit(min: min, max: max)
        let result = LevelGenerator.run(base: base, configuration: configuration)
        #expect(!result.levels.isEmpty)
        for generated in result.levels {
            let level = generated.level
            #expect(level.isValid)
            #expect(level.features[lockedSpike].contains(.spikes))
            #expect(level.features.isLocked(lockedSpike))
            #expect(level.features[reserved].isEmpty)
            #expect(level.features.isLocked(reserved))
            let generatedSpikes = level.features.tiles(with: .spikes).filter { !level.features.isLocked($0) }
            #expect((min ... max).contains(generatedSpikes.count))
            #expect(!generatedSpikes.contains(level.entrance.tile))
            #expect(!generatedSpikes.contains(level.exit.tile))
            let solution = try #require(LevelSolver.solve(level, weights: configuration.weights).startSolution)
            #expect(solution.summary == level.solverSummary)
        }
    }

    @Test func spikeGenerationIsDeterministic() {
        var configuration = quickConfiguration(seed: 12)
        configuration.featureLimits.spikes = FeatureLimit(min: 1, max: 4)
        let first = LevelGenerator.run(base: baseLevel(), configuration: configuration)
        let second = LevelGenerator.run(base: baseLevel(), configuration: configuration)
        #expect(first.levels == second.levels)
    }

    @Test func pinnedMinotaurStaysPut() {
        var base = baseLevel()
        base.isMinotaurStartPinned = true
        let result = LevelGenerator.run(base: base, configuration: quickConfiguration())
        for generated in result.levels {
            #expect(generated.level.minotaurStart == base.minotaurStart)
        }
    }

    @Test func freeMinotaurNeverStartsOnADoor() {
        let base = baseLevel()
        let result = LevelGenerator.run(base: base, configuration: quickConfiguration())
        for generated in result.levels {
            #expect(generated.level.minotaurStart != base.entrance.tile)
            #expect(generated.level.minotaurStart != base.exit.tile)
        }
    }

    @Test func bestFitnessNeverDecreases() {
        let fitness = Mutex<[Int]>([])
        _ = LevelGenerator.run(base: baseLevel(), configuration: quickConfiguration()) { progress in
            if let best = progress.bestFitness {
                fitness.withLock { $0.append(best) }
            }
        }
        let values = fitness.withLock { $0 }
        #expect(!values.isEmpty)
        for (earlier, later) in zip(values, values.dropFirst()) {
            #expect(later >= earlier)
        }
    }

    @Test func cancellationStopsEarly() {
        let calls = Mutex(0)
        let result = LevelGenerator.run(
            base: baseLevel(),
            configuration: quickConfiguration(),
            progress: { _ in calls.withLock { $0 += 1 } },
            isCancelled: { calls.withLock { $0 >= 2 } },
        )
        #expect(result.wasCancelled)
        #expect(result.generationsRun == 1)
    }

    @Test func fullyLockedLevelReturnsAtMostTheBase() {
        var base = Level.ascii([
            "+-+-+-+-+",
            "|     |M|",
            "+ + + +-+",
            "|       |",
            "+ + + + +",
            "|       |",
            "+ + + + +",
            "|T     E|",
            "+-+-+-+-+",
        ], pinMinotaur: true)
        for edge in base.edges.interiorEdges {
            base.edges.setLock(edge, base.edges.hasWall(edge) ? .wall : .open)
        }
        var configuration = quickConfiguration()
        configuration.minTurns = 1
        configuration.minMinotaurActiveRatio = 0
        let result = LevelGenerator.run(base: base, configuration: configuration)
        #expect(result.levels.count == 1)
        #expect(result.levels.first?.level.edges == base.edges)
    }

    @Test func rejectsLayoutsBelowTheMinimumLength() {
        var configuration = quickConfiguration()
        configuration.minTurns = 1000
        let result = LevelGenerator.run(base: baseLevel(), configuration: configuration)
        #expect(result.levels.isEmpty)
    }

    @Test func splitMixIsDeterministic() {
        var first = SplitMix64(seed: 99)
        var second = SplitMix64(seed: 99)
        for _ in 0 ..< 100 {
            #expect(first.next() == second.next())
        }
        var unit = SplitMix64(seed: 1)
        for _ in 0 ..< 1000 {
            let value = unit.unit()
            #expect(value >= 0 && value < 1)
            #expect((0 ..< 7).contains(unit.below(7)))
        }
    }
}
