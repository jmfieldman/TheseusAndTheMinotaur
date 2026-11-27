//
//  SolveTable.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel

/// A finished solve, copied out of a ``SolverWorkspace`` so it can be shared
/// across threads and kept around (the editor holds one per level).
public struct SolveTable: Sendable {
    public let level: CompiledLevel
    public let weights: InterestWeights
    private let dist: [UInt16]
    private let interest: [UInt32]
    private let best: [UInt8]
    private let edgeInfo: [UInt8]
    private let indexer: StateIndexer
    /// Number of states from which Theseus can escape.
    public let winnableStateCount: Int

    init(level: CompiledLevel, weights: InterestWeights, workspace: SolverWorkspace) {
        let states = workspace.stateCount
        self.level = level
        self.weights = weights
        self.dist = Array(UnsafeBufferPointer(start: workspace.dist, count: states))
        self.interest = Array(UnsafeBufferPointer(start: workspace.interest, count: states))
        self.best = Array(UnsafeBufferPointer(start: workspace.best, count: states))
        self.edgeInfo = Array(UnsafeBufferPointer(start: workspace.edgeInfo, count: states * 5))
        self.indexer = workspace.indexer
        self.winnableStateCount = workspace.queueCount
    }

    /// Number of state indices solved (the dense space, reachable or not).
    public var stateCount: Int {
        dist.count
    }

    /// Turns until Theseus stands on the exit alive, or `nil` if he can't.
    public func turnsToExit(from state: GameState) -> Int? {
        guard let position = indexer.index(state), dist[position] != SolverWorkspace.unreachable else {
            return nil
        }

        return Int(dist[position])
    }

    /// Interest of the pessimistic optimal route from `state`.
    public func interest(from state: GameState) -> Int? {
        guard let position = indexer.index(state), dist[position] != SolverWorkspace.unreachable else {
            return nil
        }

        return Int(interest[position])
    }

    /// The optimal next action (a hint), or `nil` if none exists.
    public func bestAction(from state: GameState) -> Action? {
        guard let position = indexer.index(state) else {
            return nil
        }

        let raw = best[position]
        return raw == SolverWorkspace.noAction ? nil : Action(rawValue: raw)
    }

    /// The pessimistic optimal route from `state`, replayed through the rules
    /// engine. `nil` if Theseus can't escape.
    public func solution(from state: GameState) -> Solution? {
        guard turnsToExit(from: state) != nil else {
            return nil
        }

        var current = state
        var actions: [Action] = []
        var records: [TurnRecord] = []
        var statistics = RouteStatistics(turns: 0, interest: interest(from: state) ?? 0)
        while let action = bestAction(from: current) {
            guard case let .turn(nextState, record) = level.step(current, action) else {
                preconditionFailure("Solver route disagrees with the rules engine at \(current) \(action)")
            }

            if let position = indexer.index(current) {
                statistics.add(edgeInfo: edgeInfo[position * 5 + Int(action.rawValue)])
            }
            actions.append(action)
            records.append(record)
            current = nextState
        }
        statistics.turns = actions.count
        return Solution(start: state, actions: actions, records: records, statistics: statistics)
    }

    /// The solution from the level's own start.
    public var startSolution: Solution? {
        solution(from: level.initialState)
    }

    /// How every possible Minotaur start would play with Theseus on the
    /// entrance, best first (most turns, then most interest).
    public func minotaurStartOptions() -> [MinotaurStartOption] {
        var options: [MinotaurStartOption] = []
        for minotaur in 0 ..< level.tileCount where minotaur != level.entrance && minotaur != level.exit {
            let state = GameState(theseus: UInt8(level.entrance), minotaur: UInt8(minotaur))
            if let turns = turnsToExit(from: state) {
                options.append(MinotaurStartOption(tile: level.tile(at: minotaur), turns: turns, interest: interest(from: state) ?? 0))
            }
        }
        return options.sorted { ($0.turns, $0.interest) > ($1.turns, $1.interest) }
    }
}

/// One optimal route.
public struct Solution: Sendable, Equatable {
    public let start: GameState
    public let actions: [Action]
    public let records: [TurnRecord]
    public let statistics: RouteStatistics

    /// Turns to stand on the exit alive.
    public var turnsToExit: Int {
        actions.count
    }

    /// The player-facing optimal move count, including the step out.
    public var moveCount: Int {
        actions.count + 1
    }

    /// The summary stored in level files.
    public var summary: SolverSummary {
        SolverSummary(
            turnsToExit: statistics.turns,
            interest: statistics.interest,
            minotaurActiveTurns: statistics.minotaurActiveTurns,
            minotaurBlockedSteps: statistics.minotaurBlockedSteps,
            waits: statistics.waits,
            minotaurSpikeBlocks: statistics.minotaurSpikeBlocks,
        )
    }
}

/// How the level plays if the Minotaur starts on `tile`.
public struct MinotaurStartOption: Hashable, Sendable {
    public let tile: Tile
    public let turns: Int
    public let interest: Int
}
