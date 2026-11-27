//
//  DecisionInterestTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameRules
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Testing

/// A one-tile-wide serpentine corridor: every move is forced. The Minotaur
/// is boxed into the top-right corner so he never interferes.
private let corridor = CompiledLevel(Level.ascii([
    "+-+-+-+-+-+",
    "|T      |M|",
    "+-+-+-+ +-+",
    "|       | |",
    "+ +-+-+-+-+",
    "|        E|",
    "+-+-+-+-+-+",
]))

/// The same size with no interior walls but the Minotaur's box.
private let open = CompiledLevel(Level.ascii([
    "+-+-+-+-+-+",
    "|T      |M|",
    "+ + + + +-+",
    "|         |",
    "+ + + + + +",
    "|        E|",
    "+-+-+-+-+-+",
]))

/// Decision interest: turns where the player really chooses
/// (`docs/levels/decision-interest.md`).
@Suite(.timeLimit(.minutes(1)))
struct DecisionInterestTests {
    @Test func forcedCorridorsHaveNoDecisions() throws {
        let solution = try #require(LevelSolver.solve(corridor).startSolution)
        #expect(solution.statistics.decisionTurns == 0)
        #expect(solution.statistics.trapOptions == 0)
    }

    @Test func openBoardsHaveDecisions() throws {
        let solution = try #require(LevelSolver.solve(open).startSolution)
        #expect(solution.statistics.decisionTurns > 0)
        // The pessimistic route hugs the walls, where tiles have fewer options.
        #expect(solution.statistics.decisionRatio >= 0.3)
    }

    @Test func aLowerJunctionThresholdCountsCorridorTurns() throws {
        // With 2 options a junction, every corridor turn (forward or back)
        // becomes a decision, because going back is a wrong option.
        let weights = InterestWeights(junctionOptions: 2)
        let solution = try #require(LevelSolver.solve(corridor, weights: weights).startSolution)
        #expect(solution.statistics.decisionTurns > 0)
    }

    @Test func decisionTermsRaiseInterestOnlyWhereThereAreChoices() throws {
        let plain = try #require(LevelSolver.solve(open, weights: .minotaurOnly).startSolution)
        let scored = try #require(LevelSolver.solve(open, weights: .standard).startSolution)
        #expect(scored.statistics.interest > plain.statistics.interest)
        let corridorPlain = try #require(LevelSolver.solve(corridor, weights: .minotaurOnly).startSolution)
        let corridorScored = try #require(LevelSolver.solve(corridor, weights: .standard).startSolution)
        #expect(corridorScored.statistics.interest == corridorPlain.statistics.interest + corridorScored.statistics.lostnessPoints)
    }

    @Test func reachabilityCountsDoomedStates() throws {
        let table = LevelSolver.solve(open)
        let reachability = try #require(table.reachability(from: open.initialState))
        #expect(reachability.states > 1)
        #expect(reachability.doomed <= reachability.states)
        let solution = try #require(table.startSolution)
        #expect(solution.statistics.reachability == reachability)
        #expect(solution.statistics.lostnessPoints == InterestWeights.standard.lostnessPoints(reachable: reachability.states, doomed: reachability.doomed))
        #expect(solution.summary.reachableStates == reachability.states)
        #expect(solution.summary.doomedStates == reachability.doomed)
    }

    @Test func workspaceStatisticsMatchTheTable() {
        for seed in UInt64(0) ..< 12 {
            let level = CompiledLevel(Level.random(width: 7, height: 6, density: 0.3, seed: 900 + seed, spikes: Int(seed % 3)))
            let workspace = SolverWorkspace()
            // Solve something else first so stale marks would show.
            LevelSolver.solve(CompiledLevel(Level.random(width: 9, height: 9, density: 0.3, seed: seed)), into: workspace)
            _ = workspace.routeStatistics(from: GameState(theseus: 0, minotaur: 1), weights: .standard)
            LevelSolver.solve(level, into: workspace)
            let table = LevelSolver.solve(level)
            guard let solution = table.startSolution else {
                continue
            }

            #expect(workspace.routeStatistics(from: level.initialState, weights: .standard) == solution.statistics)
        }
    }

    @Test func olderWeightsAndSummariesDecodeWithDefaults() throws {
        let weights = try JSONDecoder().decode(InterestWeights.self, from: Data(#"{"minotaurMoved":2,"minotaurBlockedStep":1,"wait":2}"#.utf8))
        #expect(weights == .standard)
        let summary = try JSONDecoder().decode(SolverSummary.self, from: Data(#"{"turnsToExit":5,"moveCount":6,"interest":9,"minotaurActiveTurns":4,"minotaurBlockedSteps":1,"waits":0}"#.utf8))
        #expect(summary.decisionTurns == 0)
        #expect(summary.reachableStates == 0)
    }
}
