//
//  Rules.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// The full dynamic state of a level: where the two actors stand (compact
/// tile indices) and which spike trap, if any, is raised.
public struct GameState: Hashable, Sendable, CustomStringConvertible {
    public var theseus: UInt8
    public var minotaur: UInt8
    /// Compact index of the raised spike trap, or -1. At most one spike is
    /// ever up: the tile Theseus left this turn (`docs/features/spike-trap.md`).
    public var raisedSpike: Int16

    public init(theseus: UInt8, minotaur: UInt8, raisedSpike: Int16 = -1) {
        self.theseus = theseus
        self.minotaur = minotaur
        self.raisedSpike = raisedSpike
    }

    public var description: String {
        raisedSpike < 0 ? "T\(theseus) M\(minotaur)" : "T\(theseus) M\(minotaur) S\(raisedSpike)"
    }
}

/// What Theseus can do on his turn.
public enum Action: UInt8, CaseIterable, Sendable, Codable {
    case north = 0
    case east = 1
    case south = 2
    case west = 3
    case wait = 4

    /// The direction moved, or `nil` for `.wait`.
    @inlinable
    public var direction: Direction? {
        Direction(rawValue: rawValue)
    }

    @inlinable
    public init(_ direction: Direction) {
        self = Action(rawValue: direction.rawValue) ?? .wait
    }
}

/// Where a state stands in the game.
public enum GameStatus: UInt8, Sendable {
    /// The game continues.
    case ongoing
    /// The Minotaur and Theseus share a tile.
    case captured
    /// Spikes rose under Theseus (he waited on a spike trap).
    case impaled
    /// Theseus is on the exit tile, alive after the Minotaur's reply, and
    /// will step out through the door. This is the win.
    case escaped

    public var isLoss: Bool {
        self == .captured || self == .impaled
    }
}

/// Everything that happened in one turn, for animation and analysis.
public struct TurnRecord: Hashable, Sendable {
    public let action: Action
    public let theseusFrom: UInt8
    public let theseusTo: UInt8
    public let minotaurFrom: UInt8
    public let minotaurAfterStep1: UInt8
    public let minotaurAfterStep2: UInt8
    /// Minotaur steps actually taken (0–2).
    public let minotaurSteps: UInt8
    /// Minotaur steps forfeited because every closing move was blocked.
    public let minotaurBlockedSteps: UInt8
    /// Minotaur steps that raised spikes blocked or diverted.
    public let minotaurSpikeBlocks: UInt8
    /// The raised spike before the turn (lowered this turn), or -1.
    public let spikeBefore: Int16
    /// The raised spike after the turn, or -1.
    public let spikeAfter: Int16
    public let status: GameStatus

    public init(
        action: Action,
        theseusFrom: UInt8,
        theseusTo: UInt8,
        minotaurFrom: UInt8,
        minotaurAfterStep1: UInt8,
        minotaurAfterStep2: UInt8,
        minotaurSteps: UInt8,
        minotaurBlockedSteps: UInt8,
        minotaurSpikeBlocks: UInt8 = 0,
        spikeBefore: Int16 = -1,
        spikeAfter: Int16 = -1,
        status: GameStatus,
    ) {
        self.action = action
        self.theseusFrom = theseusFrom
        self.theseusTo = theseusTo
        self.minotaurFrom = minotaurFrom
        self.minotaurAfterStep1 = minotaurAfterStep1
        self.minotaurAfterStep2 = minotaurAfterStep2
        self.minotaurSteps = minotaurSteps
        self.minotaurBlockedSteps = minotaurBlockedSteps
        self.minotaurSpikeBlocks = minotaurSpikeBlocks
        self.spikeBefore = spikeBefore
        self.spikeAfter = spikeAfter
        self.status = status
    }
}

/// The result of asking the rules to apply an action.
public enum StepResult: Hashable, Sendable {
    /// A wall or raised spikes block the move. No turn passes.
    case blocked
    /// The action would leave the state unchanged (e.g. waiting while the
    /// Minotaur is stuck). No turn passes and it isn't counted.
    case noOp
    /// The game is already over; nothing can be done.
    case gameOver
    /// A turn passed.
    case turn(GameState, TurnRecord)
}

/// The Minotaur's reply to Theseus's position, packed for table storage:
/// bits 0–7 the Minotaur's new tile, bit 8 capture, bits 9–10 steps taken,
/// bits 11–12 steps forfeited, bits 13–14 steps blocked or diverted by spikes.
public struct MinotaurReply: Hashable, Sendable {
    public let raw: UInt16

    @inlinable
    public init(raw: UInt16) {
        self.raw = raw
    }

    @inlinable
    public init(minotaur: Int, captured: Bool, steps: Int, blockedSteps: Int, spikeBlocks: Int = 0) {
        self.raw = UInt16(minotaur) | (captured ? 0x100 : 0) | UInt16(steps << 9) | UInt16(blockedSteps << 11) | UInt16(spikeBlocks << 13)
    }

    @inlinable public var minotaur: Int {
        Int(raw & 0xFF)
    }

    @inlinable public var captured: Bool {
        raw & 0x100 != 0
    }

    @inlinable public var steps: Int {
        Int((raw >> 9) & 0b11)
    }

    @inlinable public var blockedSteps: Int {
        Int((raw >> 11) & 0b11)
    }

    @inlinable public var spikeBlocks: Int {
        Int((raw >> 13) & 0b11)
    }
}

public extension CompiledLevel {
    /// The game status of a state.
    @inlinable
    func status(of state: GameState) -> GameStatus {
        if state.theseus == state.minotaur {
            return .captured
        }
        if Int(state.raisedSpike) == Int(state.theseus) {
            return .impaled
        }
        if Int(state.theseus) == exit {
            return .escaped
        }
        return .ongoing
    }

    /// Where Theseus would land moving `direction` from `tile`, or `nil` if a
    /// wall (or the boundary) blocks him. Ignores spikes.
    @inlinable
    func theseusMove(from tile: Int, _ direction: Direction) -> Int? {
        wallMasks[tile] & direction.bit == 0 ? tile + offset(direction) : nil
    }

    /// Where Theseus lands taking `action` from `tile` while `raisedSpike`
    /// is up (-1 for none), or `nil` if a wall or the raised spike blocks him.
    @inlinable
    func theseusLanding(from tile: Int, _ action: Action, raisedSpike: Int) -> Int? {
        guard let direction = action.direction else {
            return tile
        }

        guard let landed = theseusMove(from: tile, direction), landed != raisedSpike else {
            return nil
        }

        return landed
    }

    /// The spike raised by a turn that Theseus started on `from`: that tile
    /// if it's a spike trap, else -1.
    @inlinable
    func spikeRaised(leaving from: Int) -> Int {
        isSpike(from) ? from : -1
    }

    /// One Minotaur step: toward Theseus's column if the way is open, else
    /// toward his row, else nowhere. `blocked` is a tile he can't enter
    /// (raised spikes; -1 for none). Returns his tile afterward.
    @inlinable
    func minotaurStep(minotaur: Int, theseus: Int, blocked: Int = -1) -> Int {
        let mask = wallMasks[minotaur]
        let mx = columns[minotaur], tx = columns[theseus]
        if tx < mx, mask & Direction.west.bit == 0, minotaur - 1 != blocked {
            return minotaur - 1
        }
        if tx > mx, mask & Direction.east.bit == 0, minotaur + 1 != blocked {
            return minotaur + 1
        }
        let my = rows[minotaur], ty = rows[theseus]
        if ty < my, mask & Direction.south.bit == 0, minotaur - width != blocked {
            return minotaur - width
        }
        if ty > my, mask & Direction.north.bit == 0, minotaur + width != blocked {
            return minotaur + width
        }
        return minotaur
    }

    /// The Minotaur's full two-step reply to Theseus standing on `theseus`,
    /// with `blocked` (raised spikes) impassable. Stops early on capture.
    @inlinable
    func minotaurReply(minotaur: Int, theseus: Int, blocked: Int = -1) -> MinotaurReply {
        var current = minotaur
        var steps = 0
        var forfeited = 0
        var spikeBlocks = 0
        for _ in 0 ..< 2 {
            let next = minotaurStep(minotaur: current, theseus: theseus, blocked: blocked)
            if blocked >= 0, next != minotaurStep(minotaur: current, theseus: theseus) {
                spikeBlocks += 1
            }
            if next == current {
                forfeited += 1
            } else {
                steps += 1
                current = next
                if current == theseus {
                    return MinotaurReply(minotaur: current, captured: true, steps: steps, blockedSteps: forfeited, spikeBlocks: spikeBlocks)
                }
            }
        }
        return MinotaurReply(minotaur: current, captured: false, steps: steps, blockedSteps: forfeited, spikeBlocks: spikeBlocks)
    }

    /// Applies one action. This is the single source of truth for the game's
    /// turn: the solver's tables, the editor's play board and the game all
    /// agree with it (the solver tests check that).
    ///
    /// Order: Theseus moves (walls and raised spikes block); walking into the
    /// Minotaur is capture. Environment: last turn's spike drops, and the
    /// spike Theseus started on (if any) rises; rising under him (a wait) is
    /// death. Then the Minotaur takes two steps, with raised spikes blocking.
    func step(_ state: GameState, _ action: Action) -> StepResult {
        guard status(of: state) == .ongoing else {
            return .gameOver
        }

        let from = Int(state.theseus)
        guard let to = theseusLanding(from: from, action, raisedSpike: Int(state.raisedSpike)) else {
            return .blocked
        }

        let minotaur = Int(state.minotaur)

        // Walking into the Minotaur: captured before anything else happens.
        if to == minotaur {
            let next = GameState(theseus: UInt8(to), minotaur: state.minotaur, raisedSpike: state.raisedSpike)
            return .turn(next, record(action, state, next, step1: minotaur, step2: minotaur, reply: nil, status: .captured))
        }

        // Environment: only the spike Theseus just left (or waited on) is up.
        let raised = spikeRaised(leaving: from)
        if raised == to {
            let next = GameState(theseus: UInt8(to), minotaur: state.minotaur, raisedSpike: Int16(raised))
            return .turn(next, record(action, state, next, step1: minotaur, step2: minotaur, reply: nil, status: .impaled))
        }

        let step1 = minotaurStep(minotaur: minotaur, theseus: to, blocked: raised)
        let step2 = step1 == to ? step1 : minotaurStep(minotaur: step1, theseus: to, blocked: raised)
        let reply = minotaurReply(minotaur: minotaur, theseus: to, blocked: raised)
        let next = GameState(theseus: UInt8(to), minotaur: UInt8(reply.minotaur), raisedSpike: Int16(raised))
        if next == state {
            return .noOp
        }
        return .turn(next, record(action, state, next, step1: step1, step2: step2, reply: reply, status: status(of: next)))
    }

    /// Every action that passes a turn from `state`, with its result.
    func legalTurns(from state: GameState) -> [(Action, GameState, TurnRecord)] {
        Action.allCases.compactMap { action in
            if case let .turn(next, record) = step(state, action) {
                return (action, next, record)
            }
            return nil
        }
    }

    private func record(_ action: Action, _ before: GameState, _ after: GameState, step1: Int, step2: Int, reply: MinotaurReply?, status: GameStatus) -> TurnRecord {
        TurnRecord(
            action: action,
            theseusFrom: before.theseus,
            theseusTo: after.theseus,
            minotaurFrom: before.minotaur,
            minotaurAfterStep1: UInt8(step1),
            minotaurAfterStep2: UInt8(step2),
            minotaurSteps: UInt8(reply?.steps ?? 0),
            minotaurBlockedSteps: UInt8(reply?.blockedSteps ?? 0),
            minotaurSpikeBlocks: UInt8(reply?.spikeBlocks ?? 0),
            spikeBefore: before.raisedSpike,
            spikeAfter: after.raisedSpike,
            status: status,
        )
    }
}
