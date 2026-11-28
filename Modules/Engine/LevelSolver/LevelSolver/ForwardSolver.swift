//
//  ForwardSolver.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel

extension LevelSolver {
    /// Solves a level with the newer mechanics. Their state (`GameState.mech`)
    /// is too large for dense tables, so this enumerates the states
    /// reachable from every Minotaur start, resolving each action with the
    /// rules engine itself (`CompiledLevel.resolve`), then runs the same
    /// backward BFS, choices and interest DP as the dense solver.
    static func solveForward(_ level: CompiledLevel, weights: InterestWeights, into workspace: SolverWorkspace) {
        let none = SolverWorkspace.noState
        var index = SparseIndex()
        var next: [UInt32] = []
        var info: [UInt8] = []
        var gaze: [Bool] = []
        var escaped: [Int] = []

        for minotaur in startCandidates(level) {
            _ = index.insert(level.initialState(minotaur: minotaur))
        }

        var head = 0
        var overflowed = false
        expansion: while head < index.count {
            let state = index.state(head)
            next.append(contentsOf: repeatElement(none, count: 5))
            info.append(contentsOf: repeatElement(0, count: 5))
            gaze.append(false)
            let status = level.status(of: state)
            if status == .escaped {
                escaped.append(head)
            }
            if status != .ongoing {
                head += 1
                continue
            }
            for action in Action.allCases {
                var tracer = SilentTracer()
                let resolution = level.resolve(state, action, tracer: &tracer)
                guard resolution.kind == .turn else {
                    continue
                }

                if resolution.status == .petrified {
                    gaze[head] = true
                    continue
                }
                if resolution.status.isLoss {
                    continue
                }
                let (successor, isNew) = index.insert(resolution.next)
                if isNew, index.count > SolverWorkspace.maxStates {
                    overflowed = true
                    break expansion
                }
                let edge = head * 5 + Int(action.rawValue)
                next[edge] = UInt32(truncatingIfNeeded: successor)
                info[edge] = EdgeInfo.make(
                    blocked: Int(resolution.minotaurBlockedSteps),
                    isWait: action == .wait,
                    spikeBlocks: Int(resolution.minotaurSpikeBlocks),
                    plateSteps: Int(resolution.minotaurPlateSteps),
                )
            }
            head += 1
        }

        guard !overflowed else {
            workspace.prepare(for: level, sparse: SparseIndex(), states: 0)
            workspace.overflowed = true
            propagate(workspace, states: 0, escaped: [], weights: weights)
            return
        }

        let states = index.count
        workspace.prepare(for: level, sparse: index, states: states)
        let nextBuffer = workspace.next
        let infoBuffer = workspace.edgeInfo
        let inStart = workspace.inStart
        inStart.initialize(repeating: 0, count: states + 1)
        for state in 0 ..< states {
            workspace.dist[state] = SolverWorkspace.unreachable
            workspace.best[state] = SolverWorkspace.noAction
            workspace.interest[state] = 0
            workspace.choice[state] = gaze[state] ? ChoiceInfo.gazeBit : 0
            for action in 0 ..< 5 {
                let edge = state * 5 + action
                let successor = next[edge]
                nextBuffer[edge] = successor
                infoBuffer[edge] = info[edge]
                if successor != none {
                    inStart[Int(successor) + 1] &+= 1
                }
            }
        }
        propagate(workspace, states: states, escaped: escaped, weights: weights)
    }

    /// Tiles the Minotaur may start on: not the entrance or exit, and not
    /// a chasm or a box at the start.
    static func startCandidates(_ level: CompiledLevel) -> [Int] {
        let mech = level.mechanics?.initialMech ?? 0
        var tiles = (0 ..< level.tileCount).filter { tile in
            tile != level.entrance && tile != level.exit && !level.isBlockedTile(tile, mech: mech)
        }
        if !tiles.contains(level.minotaurStart), !level.isBlockedTile(level.minotaurStart, mech: mech), level.minotaurStart != level.entrance {
            tiles.append(level.minotaurStart)
        }
        return tiles
    }
}
