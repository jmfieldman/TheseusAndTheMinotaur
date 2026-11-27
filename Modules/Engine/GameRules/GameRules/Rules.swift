//
//  Rules.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// The full dynamic state of a walls-only level: where the two actors stand,
/// as compact tile indices. Packs into 16 bits.
public struct GameState: Hashable, Sendable, CustomStringConvertible {
    public var theseus: UInt8
    public var minotaur: UInt8

    public init(theseus: UInt8, minotaur: UInt8) {
        self.theseus = theseus
        self.minotaur = minotaur
    }

    public var description: String {
        "T\(theseus) M\(minotaur)"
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
    /// Theseus is on the exit tile, alive after the Minotaur's reply, and
    /// will step out through the door. This is the win.
    case escaped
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
    /// Minotaur steps forfeited because walls blocked every closing move.
    public let minotaurBlockedSteps: UInt8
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
        self.status = status
    }
}

/// The result of asking the rules to apply an action.
public enum StepResult: Hashable, Sendable {
    /// A wall blocks the move. No turn passes.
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
/// bits 11–12 steps forfeited to walls.
public struct MinotaurReply: Hashable, Sendable {
    public let raw: UInt16

    @inlinable
    public init(raw: UInt16) {
        self.raw = raw
    }

    @inlinable
    public init(minotaur: Int, captured: Bool, steps: Int, blockedSteps: Int) {
        self.raw = UInt16(minotaur) | (captured ? 0x100 : 0) | UInt16(steps << 9) | UInt16(blockedSteps << 11)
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
}

public extension CompiledLevel {
    /// The game status of a state.
    @inlinable
    func status(of state: GameState) -> GameStatus {
        if state.theseus == state.minotaur {
            return .captured
        }
        if Int(state.theseus) == exit {
            return .escaped
        }
        return .ongoing
    }

    /// Where Theseus would land moving `direction` from `tile`, or `nil` if a
    /// wall (or the boundary) blocks him.
    @inlinable
    func theseusMove(from tile: Int, _ direction: Direction) -> Int? {
        wallMasks[tile] & direction.bit == 0 ? tile + offset(direction) : nil
    }

    /// One Minotaur step: toward Theseus's column if the way is open, else
    /// toward his row, else nowhere. Returns the Minotaur's tile afterward
    /// (unchanged if the step is forfeited).
    @inlinable
    func minotaurStep(minotaur: Int, theseus: Int) -> Int {
        let mask = wallMasks[minotaur]
        let mx = columns[minotaur], tx = columns[theseus]
        if tx < mx, mask & Direction.west.bit == 0 {
            return minotaur - 1
        }
        if tx > mx, mask & Direction.east.bit == 0 {
            return minotaur + 1
        }
        let my = rows[minotaur], ty = rows[theseus]
        if ty < my, mask & Direction.south.bit == 0 {
            return minotaur - width
        }
        if ty > my, mask & Direction.north.bit == 0 {
            return minotaur + width
        }
        return minotaur
    }

    /// The Minotaur's full two-step reply to Theseus standing on `theseus`.
    /// Stops early on capture.
    @inlinable
    func minotaurReply(minotaur: Int, theseus: Int) -> MinotaurReply {
        var current = minotaur
        var steps = 0
        var blocked = 0
        for _ in 0 ..< 2 {
            let next = minotaurStep(minotaur: current, theseus: theseus)
            if next == current {
                blocked += 1
            } else {
                steps += 1
                current = next
                if current == theseus {
                    return MinotaurReply(minotaur: current, captured: true, steps: steps, blockedSteps: blocked)
                }
            }
        }
        return MinotaurReply(minotaur: current, captured: false, steps: steps, blockedSteps: blocked)
    }

    /// Applies one action. This is the single source of truth for the game's
    /// turn: the solver's tables, the editor's play board and the game all
    /// agree with it (the solver tests check that).
    func step(_ state: GameState, _ action: Action) -> StepResult {
        guard status(of: state) == .ongoing else {
            return .gameOver
        }

        let from = Int(state.theseus)
        var to = from
        if let direction = action.direction {
            guard let landed = theseusMove(from: from, direction) else {
                return .blocked
            }

            to = landed
        }
        let minotaur = Int(state.minotaur)

        // Walking into the Minotaur: captured before he moves.
        if to == minotaur {
            let record = TurnRecord(
                action: action,
                theseusFrom: state.theseus,
                theseusTo: UInt8(to),
                minotaurFrom: state.minotaur,
                minotaurAfterStep1: state.minotaur,
                minotaurAfterStep2: state.minotaur,
                minotaurSteps: 0,
                minotaurBlockedSteps: 0,
                status: .captured,
            )
            return .turn(GameState(theseus: UInt8(to), minotaur: state.minotaur), record)
        }

        let step1 = minotaurStep(minotaur: minotaur, theseus: to)
        let step2 = step1 == to ? step1 : minotaurStep(minotaur: step1, theseus: to)
        let reply = minotaurReply(minotaur: minotaur, theseus: to)
        let next = GameState(theseus: UInt8(to), minotaur: UInt8(reply.minotaur))
        if next == state {
            return .noOp
        }
        let record = TurnRecord(
            action: action,
            theseusFrom: state.theseus,
            theseusTo: UInt8(to),
            minotaurFrom: state.minotaur,
            minotaurAfterStep1: UInt8(step1),
            minotaurAfterStep2: UInt8(step2),
            minotaurSteps: UInt8(reply.steps),
            minotaurBlockedSteps: UInt8(reply.blockedSteps),
            status: status(of: next),
        )
        return .turn(next, record)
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
}
