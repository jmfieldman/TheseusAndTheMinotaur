//
//  MechanicsSolverTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Testing

/// Every state reachable from any Minotaur start by legal, non-fatal turns
/// (what the forward solver indexes), found through `CompiledLevel.step`.
private func reachableStates(_ level: CompiledLevel, limit: Int) -> [GameState]? {
    let mech = level.mechanics?.initialMech ?? 0
    var seeds = (0 ..< level.tileCount).filter { $0 != level.entrance && $0 != level.exit && !level.isBlockedTile($0, mech: mech) }
    if !seeds.contains(level.minotaurStart), !level.isBlockedTile(level.minotaurStart, mech: mech), level.minotaurStart != level.entrance {
        seeds.append(level.minotaurStart)
    }
    var queue = seeds.map { level.initialState(minotaur: $0) }
    var seen = Set(queue)
    var head = 0
    while head < queue.count {
        let state = queue[head]
        head += 1
        guard level.status(of: state) == .ongoing else {
            continue
        }

        for (_, next, record) in level.legalTurns(from: state) where !record.status.isLoss && seen.insert(next).inserted {
            queue.append(next)
            if queue.count > limit {
                return nil
            }
        }
    }
    return queue
}

/// A hang fails after a minute instead of stalling the run.
@Suite(.timeLimit(.minutes(1)))
struct MechanicsSolverTests {
    /// The forward solver must agree with the oracle on every reachable
    /// state of random levels with the newer mechanics.
    @Test(arguments: 0 ..< 48)
    func matchesReferenceSolver(seed: Int) throws {
        let mechanics = Level.RandomMechanic.allCases
        // Each seed favours one mechanic, plus a couple of random ones.
        let featured = mechanics[seed % mechanics.count]
        var authored = Level.randomMechanics(seed: UInt64(seed), mechanics: [featured], count: 2)
        authored = Level.randomMechanics(seed: UInt64(seed + 1000), mechanics: mechanics, count: 1).mergingMechanics(into: authored)
        try #require(authored.issues.isEmpty, "\(authored.issues)")
        let level = CompiledLevel(authored)
        guard level.mechanics != nil, let states = reachableStates(level, limit: 25000) else {
            return
        }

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
        let reference = ReferenceSolver(level: level, weights: weights, states: states)
        #expect(table.stateCount == states.count, "state count")
        for state in states {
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

    /// The cross-check's random levels really contain every mechanic, with
    /// solvable state spaces the reference can handle.
    @Test func randomLevelsCoverEveryMechanic() {
        var seen: [Level.RandomMechanic: Int] = [:]
        var checked = 0
        var winnable = 0
        for seed in 0 ..< 48 {
            let mechanics = Level.RandomMechanic.allCases
            let featured = mechanics[seed % mechanics.count]
            var authored = Level.randomMechanics(seed: UInt64(seed), mechanics: [featured], count: 2)
            authored = Level.randomMechanics(seed: UInt64(seed + 1000), mechanics: mechanics, count: 1).mergingMechanics(into: authored)
            let level = CompiledLevel(authored)
            guard level.mechanics != nil, let states = reachableStates(level, limit: 25000) else {
                continue
            }

            checked += 1
            if LevelSolver.solve(level).startSolution != nil {
                winnable += 1
            }
            _ = states
            let features = authored.features
            let mech = features.mechanisms
            let present: [Level.RandomMechanic: Bool] = [
                .pit: !features.tiles(with: .pit).isEmpty && mech.movingFloors.isEmpty,
                .crumbling: !features.tiles(with: .crumbling).isEmpty,
                .ice: !features.tiles(with: .ice).isEmpty,
                .conveyor: !features.conveyors.isEmpty,
                .teleporter: !features.teleporters.isEmpty,
                .toggle: !features.togglePlates.isEmpty,
                .gate: !mech.gates.isEmpty,
                .groove: !mech.grooves.isEmpty,
                .turnstile: !mech.turnstiles.isEmpty,
                .rotor: !mech.rotors.isEmpty,
                .movingFloor: !mech.movingFloors.isEmpty,
            ]
            for (kind, isPresent) in present where isPresent {
                seen[kind, default: 0] += 1
            }
        }
        #expect(checked >= 36, "levels checked: \(checked)")
        #expect(winnable >= 6, "winnable levels: \(winnable)")
        for kind in Level.RandomMechanic.allCases {
            #expect(seen[kind, default: 0] >= 2, "\(kind) appears in \(seen[kind, default: 0]) levels")
        }
    }

    /// Optimal routes replay through the rules engine to an escape.
    @Test(arguments: 0 ..< 24)
    func routesReplay(seed: Int) {
        let authored = Level.randomMechanics(seed: UInt64(seed + 500), count: 3)
        let level = CompiledLevel(authored)
        let table = LevelSolver.solve(level)
        guard let solution = table.startSolution else {
            return
        }

        var state = level.initialState
        for action in solution.actions {
            guard case let .turn(next, _) = level.step(state, action) else {
                Issue.record("Route action \(action) isn't a turn at \(state)")
                return
            }

            state = next
        }
        #expect(level.status(of: state) == .escaped)
        #expect(solution.actions.count == table.turnsToExit(from: level.initialState))
    }
}

private extension Level {
    /// Adds this level's mechanisms to `other` if it stays valid (a crude
    /// mix for variety); otherwise returns `other` unchanged.
    func mergingMechanics(into other: Level) -> Level {
        guard width == other.width, height == other.height else {
            return other
        }

        var merged = other
        for tile in features.occupiedTiles where merged.features[tile].isEmpty && features[tile] != .spikes && features[tile] != .plate {
            merged.features[tile] = features[tile].subtracting([.conveyor, .teleporter, .toggle])
            if let direction = features.conveyor(at: tile) {
                merged.features.setConveyor(tile, direction)
            }
        }
        merged.features.mechanisms.gates += features.mechanisms.gates.filter { !merged.edges.hasWall($0.edge) }
        return merged.issues.isEmpty ? merged : other
    }
}
