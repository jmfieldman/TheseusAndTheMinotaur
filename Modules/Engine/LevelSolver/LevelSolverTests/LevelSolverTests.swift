//
//  LevelSolverTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Testing

/// A deliberately naive solver built only on `CompiledLevel.step`, used as an
/// oracle for the optimized one. Value iteration over every state.
private struct ReferenceSolver {
    static let infinity = Int.max

    let level: CompiledLevel
    let weights: InterestWeights
    private(set) var dist: [Int]
    private(set) var interest: [Int]

    init(level: CompiledLevel, weights: InterestWeights = .standard) {
        self.level = level
        self.weights = weights
        let n = level.tileCount
        var dist = [Int](repeating: Self.infinity, count: n * n)
        var interest = [Int](repeating: Self.infinity, count: n * n)
        func state(_ index: Int) -> GameState {
            GameState(theseus: UInt8(index / n), minotaur: UInt8(index % n))
        }
        for index in 0 ..< n * n where level.status(of: state(index)) == .escaped {
            dist[index] = 0
            interest[index] = 0
        }
        var changed = true
        while changed {
            changed = false
            for index in 0 ..< n * n where level.status(of: state(index)) == .ongoing {
                for (_, next, record) in level.legalTurns(from: state(index)) where record.status != .captured {
                    let target = Int(next.theseus) * n + Int(next.minotaur)
                    guard dist[target] != Self.infinity else {
                        continue
                    }

                    if dist[target] + 1 < dist[index] {
                        dist[index] = dist[target] + 1
                        changed = true
                    }
                }
            }
        }
        // Pessimistic interest over optimal routes, by increasing distance.
        let order = (0 ..< n * n).filter { dist[$0] != Self.infinity && dist[$0] > 0 }.sorted { dist[$0] < dist[$1] }
        for index in order {
            var best = Self.infinity
            for (_, next, record) in level.legalTurns(from: state(index)) where record.status != .captured {
                let target = Int(next.theseus) * n + Int(next.minotaur)
                guard dist[target] == dist[index] - 1 else {
                    continue
                }

                best = min(best, Self.weight(record, weights) + interest[target])
            }
            interest[index] = best
        }
        self.dist = dist
        self.interest = interest
    }

    static func weight(_ record: TurnRecord, _ weights: InterestWeights) -> Int {
        (record.minotaurSteps > 0 ? weights.minotaurMoved : 0)
            + Int(record.minotaurBlockedSteps) * weights.minotaurBlockedStep
            + (record.action == .wait ? weights.wait : 0)
    }
}

private func allStates(_ level: CompiledLevel) -> [GameState] {
    var states: [GameState] = []
    for theseus in 0 ..< level.tileCount {
        for minotaur in 0 ..< level.tileCount {
            states.append(GameState(theseus: UInt8(theseus), minotaur: UInt8(minotaur)))
        }
    }
    return states
}

struct LevelSolverTests {
    @Test func trivialLevel() throws {
        // The Minotaur is sealed in the corner; Theseus just walks east.
        let level = Level.ascii([
            "+-+-+-+-+",
            "|     |M|",
            "+ + + +-+",
            "|       |",
            "+ + + + +",
            "|       |",
            "+ + + + +",
            "|T     E|",
            "+-+-+-+-+",
        ])
        let table = LevelSolver.solve(level)
        let solution = try #require(table.startSolution)
        #expect(solution.turnsToExit == 3)
        #expect(solution.moveCount == 4)
        #expect(solution.actions == [.east, .east, .east])
    }

    @Test func unsolvableWhenTheExitIsSealed() {
        var level = Level.random(width: 5, height: 5, density: 0, seed: 7)
        let exit = level.exit.tile
        for side in Direction.allCases {
            level.edges.setWall(Edge(tile: exit, side: side), true)
        }
        let table = LevelSolver.solve(level)
        #expect(table.startSolution == nil)
        #expect(table.turnsToExit(from: CompiledLevel(level).initialState) == nil)
    }

    @Test func terminalStatesHaveNoBestAction() {
        let level = CompiledLevel(Level.random(width: 5, height: 4, density: 0.2, seed: 3))
        let table = LevelSolver.solve(level)
        let escaped = GameState(theseus: UInt8(level.exit), minotaur: UInt8(level.minotaurStart))
        #expect(table.turnsToExit(from: escaped) == 0)
        #expect(table.bestAction(from: escaped) == nil)
        let captured = GameState(theseus: 5, minotaur: 5)
        #expect(table.turnsToExit(from: captured) == nil)
    }

    /// The optimized solver must agree with the oracle on every state of many
    /// random levels: same distance, same pessimistic interest.
    @Test(arguments: 0 ..< 60)
    func matchesReferenceSolver(seed: Int) {
        let size = 4 + seed % 3
        let level = CompiledLevel(Level.random(width: size, height: size + (seed % 2), density: 0.25 + Double(seed % 4) * 0.08, seed: UInt64(seed)))
        let weights = InterestWeights(minotaurMoved: 1 + seed % 2, minotaurBlockedStep: 3, wait: seed % 3)
        let table = LevelSolver.solve(level, weights: weights)
        let reference = ReferenceSolver(level: level, weights: weights)
        let n = level.tileCount
        for state in allStates(level) {
            let index = Int(state.theseus) * n + Int(state.minotaur)
            let expectedDistance = reference.dist[index] == ReferenceSolver.infinity ? nil : reference.dist[index]
            #expect(table.turnsToExit(from: state) == expectedDistance, "distance at \(state)")
            if expectedDistance != nil {
                #expect(table.interest(from: state) == reference.interest[index], "interest at \(state)")
            }
        }
    }

    /// Every optimal route replays through the rules engine to an escape in
    /// exactly the promised number of turns, and its interest adds up.
    @Test(arguments: 0 ..< 20)
    func routesReplayThroughTheRules(seed: Int) throws {
        let level = CompiledLevel(Level.random(width: 6, height: 6, density: 0.3, seed: UInt64(100 + seed)))
        let table = LevelSolver.solve(level)
        for state in allStates(level) where level.status(of: state) == .ongoing {
            guard let turns = table.turnsToExit(from: state) else {
                continue
            }

            let solution = try #require(table.solution(from: state))
            #expect(solution.turnsToExit == turns)
            var session = state
            var interest = 0
            for (action, record) in zip(solution.actions, solution.records) {
                guard case let .turn(next, replayed) = level.step(session, action) else {
                    Issue.record("Route step failed")
                    return
                }

                #expect(replayed == record)
                interest += ReferenceSolver.weight(record, table.weights)
                session = next
            }
            #expect(level.status(of: session) == .escaped)
            #expect(interest == solution.statistics.interest)
        }
    }

    @Test func workspaceReuseAcrossSizes() {
        let workspace = SolverWorkspace()
        let levels = [
            CompiledLevel(Level.random(width: 8, height: 8, density: 0.3, seed: 1)),
            CompiledLevel(Level.random(width: 4, height: 5, density: 0.3, seed: 2)),
            CompiledLevel(Level.random(width: 16, height: 16, density: 0.3, seed: 3)),
            CompiledLevel(Level.random(width: 6, height: 4, density: 0.3, seed: 4)),
        ]
        for level in levels {
            LevelSolver.solve(level, into: workspace)
            let fresh = LevelSolver.solve(level)
            for state in allStates(level) {
                #expect(workspace.turnsToExit(from: state) == fresh.turnsToExit(from: state))
                #expect(workspace.interest(from: state) == fresh.interest(from: state))
            }
        }
    }

    @Test func routeStatisticsMatchSolution() throws {
        for seed in UInt64(0) ..< 20 {
            let level = CompiledLevel(Level.random(width: 7, height: 7, density: 0.3, seed: 500 + seed))
            let workspace = SolverWorkspace()
            LevelSolver.solve(level, into: workspace)
            let table = LevelSolver.solve(level)
            guard let solution = table.startSolution else {
                continue
            }

            let statistics = try #require(workspace.routeStatistics(from: level.initialState))
            #expect(statistics == solution.statistics)
            #expect(statistics.turns == solution.turnsToExit)
            let summary = solution.summary
            #expect(summary.moveCount == solution.turnsToExit + 1)
            #expect(summary.waits == solution.actions.count(where: { $0 == .wait }))
        }
    }

    @Test func minotaurStartOptionsAreRankedAndExcludeDoors() {
        let level = CompiledLevel(Level.random(width: 6, height: 6, density: 0.3, seed: 42))
        let table = LevelSolver.solve(level)
        let options = table.minotaurStartOptions()
        #expect(!options.contains { $0.tile == level.tile(at: level.entrance) || $0.tile == level.tile(at: level.exit) })
        for (first, second) in zip(options, options.dropFirst()) {
            #expect((first.turns, first.interest) >= (second.turns, second.interest))
        }
        for option in options {
            let state = GameState(theseus: UInt8(level.entrance), minotaur: UInt8(level.tileIndex(option.tile)))
            #expect(table.turnsToExit(from: state) == option.turns)
        }
    }
}
