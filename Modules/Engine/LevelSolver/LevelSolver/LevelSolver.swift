//
//  LevelSolver.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel

/// Solves levels exactly, for every possible state at once.
///
/// The state space is every `(aux, theseus, minotaur)` triple (see
/// ``SolverWorkspace`` for the encoding), held in dense tables:
///
/// 1. **Reply table.** The Minotaur's two-step reply for every state, with
///    the state's raised spike blocking him, computed with the rules
///    engine's own `minotaurReply`.
/// 2. **Landing table.** Theseus's wall-only move per tile and action, from
///    the rules engine's `theseusMove`. With weight plates his walls also
///    depend on where the Minotaur stands, so landings are computed per
///    state instead.
/// 3. **Forward edges.** For each non-terminal state and each action, the
///    successor state, or none if the action is blocked (a wall), suicidal
///    (into the Minotaur or raised spikes, or waiting on a spike), captured,
///    or a no-op. Built only from rules-engine primitives, so the solver
///    can't drift from the game (the tests replay every route through
///    `CompiledLevel.step` and cross-check every state against a naive
///    reference solver).
/// 4. **Reverse CSR + BFS** backward from every escaped state gives the
///    optimal turn count for every state.
/// 5. **Choices.** Every winnable state's real options (successors) are
///    sorted into optimal, slower and doomed by the successors' distances,
///    marking decision turns and trap options (`docs/levels/decision-interest.md`).
/// 6. **Interest DP** in BFS order gives, for every state, the *minimum*
///    interest over its optimal routes, plus the state's own decision
///    points. That's the pessimistic score: a player may take the dullest
///    optimal route, so a level is only as interesting as that route.
///
/// Because every state is solved, the best Minotaur start for a fixed
/// entrance costs one extra scan, not one solve per candidate.
public enum LevelSolver {
    /// Solves `level` into `workspace`. Afterward the workspace answers
    /// queries about any state until the next solve.
    public static func solve(_ level: CompiledLevel, weights: InterestWeights = .standard, into workspace: SolverWorkspace) {
        if level.mechanics != nil {
            solveForward(level, weights: weights, into: workspace)
            return
        }
        let n = level.tileCount
        let plane = n * n
        workspace.prepare(for: level)
        let auxCount = workspace.auxCount
        let states = workspace.stateCount
        let exit = level.exit

        let reply = workspace.reply
        let landing = workspace.landing
        let next = workspace.next
        let edgeInfo = workspace.edgeInfo
        let dist = workspace.dist
        let interest = workspace.interest
        let best = workspace.best
        let choice = workspace.choice
        let inStart = workspace.inStart
        let none = SolverWorkspace.noState
        let unreachable = SolverWorkspace.unreachable

        // 1. Reply table: the state's aux names the spike blocking him.
        for aux in 0 ..< auxCount {
            for theseus in 0 ..< n {
                let blocked = workspace.auxTile(aux, of: theseus)
                let row = aux * plane + theseus * n
                for minotaur in 0 ..< n {
                    reply[row + minotaur] = level.minotaurReply(minotaur: minotaur, theseus: theseus, blocked: blocked).raw
                }
            }
        }

        // 2. Landing table (walls only; the raised spike is checked per state).
        let directions = Direction.allCases
        for theseus in 0 ..< n {
            for action in 0 ..< 4 {
                landing[theseus * 5 + action] = Int16(level.theseusMove(from: theseus, directions[action]) ?? -1)
            }
            landing[theseus * 5 + 4] = Int16(theseus)
        }

        // 3. Forward edges, and in-degree counts for the reverse CSR.
        inStart.initialize(repeating: 0, count: states + 1)
        let hasPlates = level.hasPlates
        let hasMedusas = level.hasMedusas
        for aux in 0 ..< auxCount {
            for theseus in 0 ..< n {
                let raisedNow = workspace.auxTile(aux, of: theseus)
                // A spike rises behind Theseus if he starts this turn on one.
                let leavesSpike = level.isSpike(theseus)
                let terminalRow = theseus == exit || (aux > 0 && raisedNow < 0)
                for minotaur in 0 ..< n {
                    let state = aux * plane + theseus * n + minotaur
                    let base = state * 5
                    dist[state] = unreachable
                    best[state] = SolverWorkspace.noAction
                    interest[state] = 0
                    choice[state] = 0
                    if terminalRow || theseus == minotaur {
                        for action in 0 ..< 5 {
                            next[base + action] = none
                        }
                        continue
                    }
                    for action in 0 ..< 5 {
                        // With plates, a plate under the Minotaur can open or
                        // close Theseus's walls, so ask the rules per state.
                        let landed = hasPlates && action < 4
                            ? level.theseusMove(from: theseus, directions[action], minotaur: minotaur) ?? -1
                            : Int(landing[theseus * 5 + action])
                        // Blocked by a wall; walking into him.
                        if landed < 0 || landed == minotaur {
                            next[base + action] = none
                            continue
                        }
                        // Waiting on a spike: it rises under him.
                        if leavesSpike, action == 4 {
                            next[base + action] = none
                            continue
                        }
                        // Stepping toward a Medusa face that sees him: stone.
                        // A move walls allow but a face forbids is a gaze turn.
                        if hasMedusas, action < 4, level.petrifyingFace(theseus: theseus, direction: directions[action], minotaur: minotaur) >= 0 {
                            next[base + action] = none
                            choice[state] |= ChoiceInfo.gazeBit
                            continue
                        }
                        // Walking onto the raised spike (checked after Medusa,
                        // as in the rules): impaled.
                        if landed == raisedNow {
                            next[base + action] = none
                            continue
                        }
                        // The raised spike (Theseus's old tile) is behind him:
                        // opposite to the way he moved.
                        let nextAux = leavesSpike ? Int(directions[action].opposite.rawValue) + 1 : 0
                        let answer = MinotaurReply(raw: reply[nextAux * plane + landed * n + minotaur])
                        let successor = nextAux * plane + landed * n + answer.minotaur
                        if answer.captured || successor == state {
                            next[base + action] = none
                            continue
                        }
                        next[base + action] = UInt32(truncatingIfNeeded: successor)
                        edgeInfo[base + action] = EdgeInfo.make(blocked: answer.blockedSteps, isWait: action == 4, spikeBlocks: answer.spikeBlocks, plateSteps: answer.plateSteps)
                        inStart[successor + 1] &+= 1
                    }
                }
            }
        }

        var escaped: [Int] = []
        for aux in 0 ..< auxCount where aux == 0 || workspace.auxTile(aux, of: exit) >= 0 {
            for minotaur in 0 ..< n where minotaur != exit {
                escaped.append(aux * plane + exit * n + minotaur)
            }
        }
        propagate(workspace, states: states, escaped: escaped, weights: weights)
    }

    /// Steps 4–6, shared by the dense and forward solvers: reverse CSR,
    /// backward BFS from `escaped`, choices and the pessimistic interest DP.
    /// `next`, `edgeInfo`, `choice` (gaze bits), `dist` (unreachable),
    /// `best`, `interest` and the in-degree counts in `inStart` must be
    /// filled for `states` states.
    static func propagate(_ workspace: SolverWorkspace, states: Int, escaped: [Int], weights: InterestWeights) {
        let next = workspace.next
        let edgeInfo = workspace.edgeInfo
        let dist = workspace.dist
        let interest = workspace.interest
        let best = workspace.best
        let choice = workspace.choice
        let inStart = workspace.inStart
        let inCursor = workspace.inCursor
        let preds = workspace.preds
        let queue = workspace.queue
        let none = SolverWorkspace.noState
        let unreachable = SolverWorkspace.unreachable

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
                    preds[slot] = UInt32(truncatingIfNeeded: state)
                    inCursor[Int(successor)] = UInt32(slot + 1)
                }
            }
        }

        // 4b. BFS backward from every escaped state.
        var tail = 0
        for state in escaped {
            dist[state] = 0
            queue[tail] = UInt32(truncatingIfNeeded: state)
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
                    queue[tail] = UInt32(truncatingIfNeeded: predecessor)
                    tail += 1
                }
            }
        }
        workspace.queueCount = tail

        // 5–6. Choices and pessimistic interest, in non-decreasing distance
        //      order so every optimal successor is final before its
        //      predecessors read it.
        let junction = weights.junctionOptions
        for position in 0 ..< tail {
            let state = Int(queue[position])
            let distance = dist[state]
            if distance == 0 {
                continue
            }
            let base = state * 5

            // Real options: neither blocked, fatal nor a no-op (those have no
            // successor). Every successor is at least distance - 1 away.
            var moving = 0
            var wrong = 0
            var traps = 0
            var movingOptimal = false
            var waitOptimal = false
            for action in 0 ..< 5 {
                let successor = next[base + action]
                if successor == none {
                    continue
                }
                let target = dist[Int(successor)]
                if action < 4 {
                    moving += 1
                }
                if target == distance - 1 {
                    if action < 4 {
                        movingOptimal = true
                    } else {
                        waitOptimal = true
                    }
                } else {
                    wrong += 1
                    if target == unreachable {
                        traps += 1
                    }
                }
            }
            // A junction with a wrong option, or a spot where only waiting works.
            let isDecision = wrong > 0 && (moving >= junction || (waitOptimal && !movingOptimal))
            let info = ChoiceInfo.make(decision: isDecision, traps: traps, moving: moving) | (choice[state] & ChoiceInfo.gazeBit)
            choice[state] = info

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
            interest[state] = bestValue &+ weights.weight(choice: info)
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
