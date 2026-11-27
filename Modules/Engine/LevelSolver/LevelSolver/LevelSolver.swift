//
//  LevelSolver.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel

/// Solves walls-only levels exactly, for every possible state at once.
///
/// The state space is every `(theseus, minotaur)` pair, at most 65 536, so it
/// is held in dense tables (see ``SolverWorkspace``):
///
/// 1. **Reply table.** The Minotaur's two-step reply for every pair, computed
///    once with the rules engine's own `minotaurReply`.
/// 2. **Forward edges.** For each non-terminal state and each action, the
///    successor state, or none if the action is blocked, suicidal, captured,
///    or a no-op. Built only from rules-engine primitives, so the solver
///    can't drift from the game (the tests replay every route through
///    `CompiledLevel.step` to prove it).
/// 3. **Reverse CSR + BFS** backward from every escaped state gives the
///    optimal turn count for every state.
/// 4. **Interest DP** in BFS order gives, for every state, the *minimum*
///    interest over its optimal routes. That's the pessimistic score: a
///    player may take the dullest optimal route, so a level is only as
///    interesting as that route.
///
/// Because every state is solved, the best Minotaur start for a fixed
/// entrance costs one extra scan, not one solve per candidate.
public enum LevelSolver {
    /// Solves `level` into `workspace`. Afterward the workspace answers
    /// queries about any state until the next solve.
    public static func solve(_ level: CompiledLevel, weights: InterestWeights = .standard, into workspace: SolverWorkspace) {
        let n = level.tileCount
        workspace.prepare(tileCount: n)
        let states = n * n
        let exit = level.exit

        let reply = workspace.reply
        let next = workspace.next
        let edgeInfo = workspace.edgeInfo
        let dist = workspace.dist
        let interest = workspace.interest
        let best = workspace.best
        let inStart = workspace.inStart
        let inCursor = workspace.inCursor
        let preds = workspace.preds
        let queue = workspace.queue
        let none = SolverWorkspace.none
        let unreachable = SolverWorkspace.unreachable

        // 1. Reply table, indexed by (theseus, minotaur).
        for theseus in 0 ..< n {
            let row = theseus * n
            for minotaur in 0 ..< n {
                reply[row + minotaur] = level.minotaurReply(minotaur: minotaur, theseus: theseus).raw
            }
        }

        // 2. Theseus's landing tile per (tile, action), from the rules
        //    engine, so the edge loop below is pure table lookups.
        let landing = workspace.landing
        let directions = Direction.allCases
        for theseus in 0 ..< n {
            for action in 0 ..< 4 {
                landing[theseus * 5 + action] = Int16(level.theseusMove(from: theseus, directions[action]) ?? -1)
            }
            landing[theseus * 5 + 4] = Int16(theseus)
        }

        // 3. Forward edges, and in-degree counts for the reverse CSR.
        inStart.initialize(repeating: 0, count: states + 1)
        for theseus in 0 ..< n {
            let rowBase = theseus * n
            let isExit = theseus == exit
            for minotaur in 0 ..< n {
                let state = rowBase + minotaur
                let base = state * 5
                dist[state] = unreachable
                best[state] = SolverWorkspace.noAction
                interest[state] = 0
                if theseus == minotaur || isExit {
                    for action in 0 ..< 5 {
                        next[base + action] = none
                    }
                    continue
                }
                for action in 0 ..< 5 {
                    let landed = Int(landing[theseus * 5 + action])
                    if landed < 0 || landed == minotaur {
                        next[base + action] = none
                        continue
                    }
                    let answer = MinotaurReply(raw: reply[landed * n + minotaur])
                    let successor = landed * n + answer.minotaur
                    if answer.captured || successor == state {
                        next[base + action] = none
                        continue
                    }
                    next[base + action] = UInt16(truncatingIfNeeded: successor)
                    edgeInfo[base + action] = UInt8(answer.steps) | UInt8(answer.blockedSteps << 2) | (action == 4 ? 0x10 : 0)
                    inStart[successor + 1] &+= 1
                }
            }
        }

        // 4a. Reverse CSR.
        for state in 0 ..< states {
            inStart[state + 1] &+= inStart[state]
        }
        for state in 0 ..< states {
            inCursor[state] = inStart[state]
        }
        for state in 0 ..< states {
            let base = state * 5
            for action in 0 ..< 5 {
                let successor = next[base + action]
                if successor != none {
                    let slot = Int(inCursor[Int(successor)])
                    preds[slot] = UInt16(truncatingIfNeeded: state)
                    inCursor[Int(successor)] = UInt32(slot + 1)
                }
            }
        }

        // 4b. BFS backward from every escaped state.
        var tail = 0
        for minotaur in 0 ..< n where minotaur != exit {
            let state = exit * n + minotaur
            dist[state] = 0
            queue[tail] = UInt16(truncatingIfNeeded: state)
            tail += 1
        }
        var head = 0
        while head < tail {
            let state = Int(queue[head])
            head += 1
            let nextDistance = dist[state] &+ 1
            for edge in Int(inStart[state]) ..< Int(inStart[state + 1]) {
                let predecessor = Int(preds[edge])
                if dist[predecessor] == unreachable {
                    dist[predecessor] = nextDistance
                    queue[tail] = UInt16(truncatingIfNeeded: predecessor)
                    tail += 1
                }
            }
        }
        workspace.queueCount = tail

        // 5. Pessimistic interest, in non-decreasing distance order so every
        //    optimal successor is final before its predecessors read it.
        for position in 0 ..< tail {
            let state = Int(queue[position])
            let distance = dist[state]
            if distance == 0 {
                continue
            }
            let base = state * 5
            var bestValue = UInt32.max
            var bestAction = SolverWorkspace.noAction
            for action in 0 ..< 5 {
                let successor = next[base + action]
                if successor == none || dist[Int(successor)] != distance - 1 {
                    continue
                }
                let value = weights.weight(edgeInfo: edgeInfo[base + action]) &+ interest[Int(successor)]
                if value < bestValue {
                    bestValue = value
                    bestAction = UInt8(action)
                }
            }
            interest[state] = bestValue
            best[state] = bestAction
        }
    }

    /// Solves `level` and returns a self-contained, thread-safe table.
    public static func solve(_ level: CompiledLevel, weights: InterestWeights = .standard) -> SolveTable {
        let workspace = SolverWorkspace()
        solve(level, weights: weights, into: workspace)
        return SolveTable(level: level, weights: weights, workspace: workspace)
    }

    /// Solves a `Level` as authored.
    public static func solve(_ level: Level, weights: InterestWeights = .standard) -> SolveTable {
        solve(CompiledLevel(level), weights: weights)
    }
}
