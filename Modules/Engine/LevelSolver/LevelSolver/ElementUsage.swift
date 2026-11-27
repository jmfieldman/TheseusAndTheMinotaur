//
//  ElementUsage.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel

/// Which of a level's elements the best route actually uses
/// (`docs/levels/decision-interest.md#unused-elements`). An element that
/// never matters is clutter, so interest is docked for each one.
///
/// - A **spike** is used when, raised, it blocks or diverts a Minotaur step.
/// - A **plate** is used when one of its doors, opened by the plate, lets
///   Theseus or the Minotaur through, or when its doors or gates otherwise
///   change a Minotaur step (blocked by a closed gate, diverted, let through).
/// - A **Medusa face** is used when, on the route, it forbids Theseus a move
///   the walls would allow (it sees him and he must not step toward it).
public struct ElementUsage: Hashable, Sendable {
    public var spikes = 0
    public var usedSpikes = 0
    public var plates = 0
    public var usedPlates = 0
    public var medusas = 0
    public var usedMedusas = 0

    public init() {}

    public var unusedSpikes: Int {
        spikes - usedSpikes
    }

    public var unusedPlates: Int {
        plates - usedPlates
    }

    public var unusedMedusas: Int {
        medusas - usedMedusas
    }

    /// Replays `actions` from `start` through the rules and records which
    /// elements mattered. Stops at the first action that isn't a turn.
    public static func measure(_ level: CompiledLevel, start: GameState, actions: some Sequence<Action>) -> ElementUsage {
        let n = level.tileCount
        var usage = ElementUsage()
        usage.plates = level.plates.count
        var usedSpike = [Bool](repeating: false, count: n)
        var usedPlate = [Bool](repeating: false, count: level.plates.count)
        let hasPlates = level.hasPlates

        // Marks the plates under `theseus` and `minotaur` that flip a bit of `bits` on `tile`.
        func markPlates(tile: Int, bits: UInt8, theseus: Int, minotaur: Int) {
            for under in [theseus, minotaur] {
                let plate = Int(level.plates.plateOf[under])
                if plate >= 0, level.plates.toggles[plate * n + tile] & bits != 0 {
                    usedPlate[plate] = true
                }
            }
        }

        var usedFace = Set<Int>()
        var state = start
        for action in actions {
            let from = Int(state.theseus)
            let minotaur = Int(state.minotaur)
            // Faces that forbid him a move the walls allow, here.
            if level.hasMedusas {
                for direction in Direction.allCases
                    where level.theseusLanding(from: from, Action(direction), raisedSpike: Int(state.raisedSpike), minotaur: minotaur) != nil
                {
                    let face = level.petrifyingFace(theseus: from, direction: direction, minotaur: minotaur)
                    if face >= 0 {
                        usedFace.insert(face)
                    }
                }
            }
            // Theseus walks through a door that's a wall at rest.
            if hasPlates, let direction = action.direction, level.wallMasks[from] & direction.bit != 0 {
                markPlates(tile: from, bits: direction.bit, theseus: from, minotaur: minotaur)
            }
            guard case let .turn(next, record) = level.step(state, action) else {
                break
            }

            if record.minotaurSpikeBlocks > 0, record.spikeAfter >= 0 {
                usedSpike[Int(record.spikeAfter)] = true
            }
            if hasPlates, record.minotaurPlateSteps > 0 {
                let theseus = Int(record.theseusTo)
                var steps = [Int(record.minotaurFrom)]
                if record.minotaurAfterStep1 != record.theseusTo {
                    steps.append(Int(record.minotaurAfterStep1))
                }
                for current in steps {
                    let mask = level.wallMask(current, theseus: theseus, minotaur: current)
                    let rest = level.wallMasks[current]
                    guard mask != rest else {
                        continue
                    }

                    let blocked = Int(record.spikeAfter)
                    let live = level.minotaurStep(minotaur: current, theseus: theseus, blocked: blocked, mask: mask)
                    if live != level.minotaurStep(minotaur: current, theseus: theseus, blocked: blocked, mask: rest) {
                        markPlates(tile: current, bits: mask ^ rest, theseus: theseus, minotaur: current)
                    }
                }
            }
            state = next
        }
        for tile in 0 ..< n where level.isSpike(tile) {
            usage.spikes += 1
            if usedSpike[tile] {
                usage.usedSpikes += 1
            }
        }
        usage.usedPlates = usedPlate.count(where: \.self)
        usage.medusas = level.medusaCount
        usage.usedMedusas = usedFace.count
        return usage
    }
}
