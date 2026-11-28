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
/// oracle for the optimized one. Value iteration over every state, keyed by
/// `GameState` itself (no index tricks).
struct ReferenceSolver {
    let level: CompiledLevel
    let weights: InterestWeights
    private(set) var dist: [GameState: Int] = [:]
    private(set) var interest: [GameState: Int] = [:]
    private(set) var isDecision: [GameState: Bool] = [:]
    private(set) var traps: [GameState: Int] = [:]

    init(level: CompiledLevel, weights: InterestWeights = .standard, states given: [GameState]? = nil) {
        self.level = level
        self.weights = weights
        let states = given ?? allStates(level)
        for state in states where level.status(of: state) == .escaped {
            dist[state] = 0
            interest[state] = 0
        }
        var changed = true
        while changed {
            changed = false
            for state in states where level.status(of: state) == .ongoing {
                for (_, next, record) in level.legalTurns(from: state) where !record.status.isLoss {
                    guard let target = dist[next] else {
                        continue
                    }

                    if target + 1 < dist[state] ?? Int.max {
                        dist[state] = target + 1
                        changed = true
                    }
                }
            }
        }
        // Pessimistic interest over optimal routes, by increasing distance.
        let order = dist.filter { $0.value > 0 }.sorted { $0.value < $1.value }.map(\.key)
        for state in order {
            var best = Int.max
            for (_, next, record) in level.legalTurns(from: state) where !record.status.isLoss {
                guard dist[next] == (dist[state] ?? 0) - 1, let tail = interest[next] else {
                    continue
                }

                best = min(best, Self.weight(record, weights) + tail)
            }
            // Choices: every real option, judged by where it leads.
            let distance = dist[state] ?? 0
            var moving = 0, wrong = 0, trapCount = 0
            var movingOptimal = false, waitOptimal = false
            for (action, next, record) in level.legalTurns(from: state) where !record.status.isLoss {
                if action != .wait {
                    moving += 1
                }
                if let target = dist[next], target == distance - 1 {
                    if action == .wait {
                        waitOptimal = true
                    } else {
                        movingOptimal = true
                    }
                } else {
                    wrong += 1
                    if dist[next] == nil {
                        trapCount += 1
                    }
                }
            }
            let decision = wrong > 0 && (moving >= weights.junctionOptions || (waitOptimal && !movingOptimal))
            isDecision[state] = decision
            traps[state] = decision ? trapCount : 0
            let gazeTurn = level.legalTurns(from: state).contains { $0.2.status == .petrified }
            interest[state] = best + (decision ? weights.decision + trapCount * weights.trapOption : 0) + (gazeTurn ? weights.gaze : 0)
        }
    }

    /// Reachable states from `start` by legal, non-fatal turns, and how many can't win.
    func reachability(from start: GameState) -> Reachability {
        var seen: Set<GameState> = [start]
        var queue = [start]
        var head = 0
        while head < queue.count {
            let state = queue[head]
            head += 1
            guard level.status(of: state) == .ongoing else {
                continue
            }

            for (_, next, record) in level.legalTurns(from: state) where !record.status.isLoss && !seen.contains(next) {
                seen.insert(next)
                queue.append(next)
            }
        }
        return Reachability(states: queue.count, doomed: queue.count(where: { dist[$0] == nil }))
    }

    static func weight(_ record: TurnRecord, _ weights: InterestWeights) -> Int {
        (record.minotaurSteps > 0 ? weights.minotaurMoved : 0)
            + Int(record.minotaurBlockedSteps) * weights.minotaurBlockedStep
            + (record.action == .wait ? weights.wait : 0)
            + Int(record.minotaurSpikeBlocks) * weights.minotaurSpikeBlock
            + Int(record.minotaurPlateSteps) * weights.minotaurPlateStep
    }
}

/// Every state that can occur: each (Theseus, Minotaur) pair with no spike
/// raised, plus each with a raised spike on a neighbor of Theseus.
func allStates(_ level: CompiledLevel) -> [GameState] {
    var states: [GameState] = []
    for theseus in 0 ..< level.tileCount {
        let tile = level.tile(at: theseus)
        var raised: [Int16] = [-1]
        for direction in Direction.allCases {
            let neighbor = tile.moved(direction)
            if neighbor.x >= 0, neighbor.y >= 0, neighbor.x < level.width, neighbor.y < level.height, level.isSpike(level.tileIndex(neighbor)) {
                raised.append(Int16(level.tileIndex(neighbor)))
            }
        }
        for minotaur in 0 ..< level.tileCount {
            for spike in raised {
                states.append(GameState(theseus: UInt8(theseus), minotaur: UInt8(minotaur), raisedSpike: spike))
            }
        }
    }
    return states
}

/// A hang (deadlock or infinite loop) fails after a minute instead of stalling the run.
@Suite(.timeLimit(.minutes(1)))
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
        let spikes = seed % 2 == 0 ? 0 : 1 + seed % 5
        // A third of the levels get weight plates (some alongside spikes).
        let plates = seed % 3 == 0 ? 1 + seed % 4 : 0
        // And half get Medusa faces (with and without plates and spikes).
        let medusas = seed % 4 < 2 ? 1 + seed % 3 : 0
        let level = CompiledLevel(Level.random(
            width: size,
            height: size + (seed % 2),
            density: 0.25 + Double(seed % 4) * 0.08,
            seed: UInt64(seed),
            spikes: spikes,
            plates: plates,
            medusas: medusas,
        ))
        let weights = InterestWeights(
            minotaurMoved: 1 + seed % 2,
            minotaurBlockedStep: 3,
            wait: seed % 3,
            minotaurSpikeBlock: 2 + seed % 4,
            minotaurPlateStep: 1 + seed % 5,
            decision: 1 + seed % 4,
            trapOption: seed % 3,
            junctionOptions: 2 + seed % 3,
            lostness: seed % 3,
            gaze: 1 + seed % 4,
        )
        let table = LevelSolver.solve(level, weights: weights)
        let reference = ReferenceSolver(level: level, weights: weights)
        for state in allStates(level) {
            let expectedDistance = reference.dist[state]
            #expect(table.turnsToExit(from: state) == expectedDistance, "distance at \(state)")
            if let expectedDistance, expectedDistance > 0 {
                #expect(table.interest(from: state) == reference.interest[state], "interest at \(state)")
                let choice = table.choice(at: state)
                #expect(choice?.isDecision == reference.isDecision[state], "decision at \(state)")
                #expect(choice.map { $0.isDecision ? $0.traps : 0 } == reference.traps[state], "traps at \(state)")
            }
        }
        #expect(table.reachability(from: level.initialState) == reference.reachability(from: level.initialState))
    }

    /// Every optimal route replays through the rules engine to an escape in
    /// exactly the promised number of turns, and its interest adds up.
    @Test(arguments: 0 ..< 20)
    func routesReplayThroughTheRules(seed: Int) throws {
        let level = CompiledLevel(Level.random(width: 6, height: 6, density: 0.3, seed: UInt64(100 + seed), spikes: seed % 4, plates: seed % 3, medusas: seed % 4))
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
            let statistics = solution.statistics
            let weights = table.weights
            let choices = statistics.decisionTurns * weights.decision + statistics.trapOptions * weights.trapOption + statistics.gazeTurns * weights.gaze
            let levelWide = statistics.lostnessPoints - statistics.unusedPoints
            #expect(interest + choices + levelWide == statistics.interest)
            #expect(table.interest(from: state).map { $0 + levelWide } == statistics.interest)
            #expect(statistics.unusedPoints == table.weights.unusedPoints(statistics.usage))
        }
    }

    @Test func workspaceReuseAcrossSizes() {
        let workspace = SolverWorkspace()
        let levels = [
            CompiledLevel(Level.random(width: 8, height: 8, density: 0.3, seed: 1)),
            CompiledLevel(Level.random(width: 4, height: 5, density: 0.3, seed: 2)),
            CompiledLevel(Level.random(width: 16, height: 16, density: 0.3, seed: 3, spikes: 6)),
            CompiledLevel(Level.random(width: 5, height: 5, density: 0.3, seed: 5, spikes: 3)),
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

            let statistics = try #require(workspace.routeStatistics(from: level.initialState, weights: .standard))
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
