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
    /// Newer mechanisms: crumbling floors, ice tiles, conveyors, teleporter
    /// pairs, toggle groups, gates, groove boxes, turnstiles,
    /// auto-turnstiles, and the moving floors (together, one element).
    public var mechanisms = 0
    public var usedMechanisms = 0

    public init() {}

    public var unusedMechanisms: Int {
        mechanisms - usedMechanisms
    }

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
        var mechanismUse = MechanismUse()
        var state = start
        for action in actions {
            let from = Int(state.theseus)
            let minotaur = Int(state.minotaur)
            // Faces that forbid him a move the walls allow, here.
            if level.hasMedusas {
                for direction in Direction.allCases
                    where level.theseusLanding(from: from, Action(direction), minotaur: minotaur) != nil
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

            if level.mechanics != nil {
                mechanismUse.record(record, level: level)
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
        if level.mechanics != nil {
            (usage.mechanisms, usage.usedMechanisms) = mechanismUse.totals(level)
        }
        return usage
    }
}

/// Tracks which newer mechanisms a replayed route touches.
private struct MechanismUse {
    var tiles = Set<Int>()
    var teleporters = Set<Int>()
    var toggles = Set<Int>()
    var gates = Set<Int>()
    var grooves = Set<Int>()
    var turnstiles = Set<Int>()
    var rotors = Set<Int>()
    var rodeFloor = false

    mutating func record(_ record: TurnRecord, level: CompiledLevel) {
        guard let mechanics = level.mechanics else {
            return
        }

        for event in record.events {
            switch event {
            case let .crumbled(tile): tiles.insert(Int(tile))
            case let .gateLocked(gate): gates.insert(gate)
            case let .togglePressed(group, _): toggles.insert(group)
            case let .boxMoved(groove, _, _): grooves.insert(groove)
            case let .turnstileTurned(turnstile, _, _): turnstiles.insert(turnstile)
            case .clockTicked: break
            }
        }
        for (start, moves) in [(record.theseusFrom, record.theseusMoves), (record.minotaurFrom, record.minotaurMoves)] {
            var previous = Int(start)
            for move in moves {
                let tile = Int(move.tile)
                switch move.kind {
                case .slide:
                    tiles.insert(previous)
                    tiles.insert(tile)

                case .teleport:
                    teleporters.insert(min(previous, tile))

                case .conveyor:
                    tiles.insert(previous)

                case .carried:
                    if let rotor = mechanics.rotor(at: previous) {
                        rotors.insert(rotor)
                    } else {
                        rodeFloor = true
                    }

                case .step, .push:
                    break
                }
                previous = tile
            }
        }
    }

    /// (mechanisms, used ones).
    func totals(_ level: CompiledLevel) -> (Int, Int) {
        guard let mechanics = level.mechanics else {
            return (0, 0)
        }

        let kinds = TileFeatures.crumbling.rawValue | TileFeatures.ice.rawValue | TileFeatures.conveyor.rawValue
        var total = 0
        var used = 0
        for tile in 0 ..< level.tileCount where level.tileFlags[tile] & kinds != 0 {
            total += 1
            if tiles.contains(tile) {
                used += 1
            }
        }
        for tile in 0 ..< level.tileCount {
            if let partner = mechanics.teleporterPartner(of: tile), tile < partner {
                total += 1
                if teleporters.contains(tile) {
                    used += 1
                }
            }
        }
        total += mechanics.toggleGroupCount + mechanics.gateCount + mechanics.grooveCount + mechanics.turnstileCount + mechanics.rotorCount
        used += toggles.count + gates.count + grooves.count + turnstiles.count + rotors.count
        if mechanics.hasMovingFloors {
            total += 1
            if rodeFloor {
                used += 1
            }
        }
        return (total, used)
    }
}
