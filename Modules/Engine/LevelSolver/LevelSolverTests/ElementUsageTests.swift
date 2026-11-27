//
//  ElementUsageTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Testing

/// Unused elements are docked from interest (`docs/levels/decision-interest.md`).
struct ElementUsageTests {
    /// The only way to the exit is the door east of the plate at (1,0),
    /// which opens while Theseus stands on it. A second plate in the sealed
    /// top row is never pressed.
    private func plateLevel() -> CompiledLevel {
        var level = Level.ascii([
            "+-+-+-+-+-+",
            "|P      |M|",
            "+-+-+-+-+-+",
            "|T P|    E|",
            "+-+-+-+-+-+",
        ])
        level.features.setLink(Edge(tile: Tile(x: 1, y: 0), side: .east), to: Tile(x: 1, y: 0))
        level.features.setLink(Edge(tile: Tile(x: 0, y: 1), side: .east), to: Tile(x: 0, y: 1))
        return CompiledLevel(level)
    }

    @Test func aDoorWalkedThroughIsUsedAnIdlePlateIsNot() throws {
        let level = plateLevel()
        let solution = try #require(LevelSolver.solve(level).startSolution)
        let usage = solution.statistics.usage
        #expect(usage.plates == 2)
        #expect(usage.usedPlates == 1)
        #expect(solution.statistics.unusedPoints == InterestWeights.standard.unusedPlate)
        #expect(solution.summary.unusedPlates == 1)
    }

    @Test func aSpikeThatBlocksTheMinotaurIsUsed() {
        let level = CompiledLevel(Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|         |",
            "+ + + + + +",
            "|    S    |",
            "+ + + + + +",
            "|         |",
            "+ + + + + +",
            "|T     M E|",
            "+-+-+-+-+-+",
        ]))
        // Theseus leaves the spike at (2,2) west; it rises and blocks the
        // Minotaur's second step from (3,2).
        let start = GameState(theseus: UInt8(level.tileIndex(Tile(x: 2, y: 2))), minotaur: UInt8(level.tileIndex(Tile(x: 4, y: 2))))
        let used = ElementUsage.measure(level, start: start, actions: [.west])
        #expect(used.spikes == 1)
        #expect(used.usedSpikes == 1)
        // With the Minotaur coming along row 3, the raised spike is never in
        // his way.
        let away = GameState(theseus: start.theseus, minotaur: UInt8(level.tileIndex(Tile(x: 3, y: 3))))
        let idle = ElementUsage.measure(level, start: away, actions: [.west])
        #expect(idle.usedSpikes == 0)
        #expect(idle.unusedSpikes == 1)
    }

    @Test func noElementsNoPenalty() {
        let level = CompiledLevel(Level.random(width: 6, height: 6, density: 0.2, seed: 3))
        guard let solution = LevelSolver.solve(level).startSolution else {
            return
        }

        #expect(solution.statistics.unusedPoints == 0)
    }

    @Test func theWeightsTurnThePenaltyOff() throws {
        let level = plateLevel()
        var weights = InterestWeights.standard
        weights.unusedPlate = 0
        let solution = try #require(LevelSolver.solve(level, weights: weights).startSolution)
        #expect(solution.statistics.unusedPoints == 0)
    }
}
