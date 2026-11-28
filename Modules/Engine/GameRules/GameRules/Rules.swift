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
    /// Theseus was turned to stone by a Medusa face (a terminal state; the
    /// solver never stores it).
    public var isPetrified: Bool
    /// The newer mechanics' dynamic state, laid out by the level's
    /// ``MechanicsTable`` (0 for levels without them).
    public var mech: UInt64

    public init(theseus: UInt8, minotaur: UInt8, raisedSpike: Int16 = -1, isPetrified: Bool = false, mech: UInt64 = 0) {
        self.theseus = theseus
        self.minotaur = minotaur
        self.raisedSpike = raisedSpike
        self.isPetrified = isPetrified
        self.mech = mech
    }

    public var description: String {
        var base = raisedSpike < 0 ? "T\(theseus) M\(minotaur)" : "T\(theseus) M\(minotaur) S\(raisedSpike)"
        if mech != 0 {
            base += " m\(String(mech, radix: 16))"
        }
        return isPetrified ? base + " stone" : base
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
    /// Spikes got Theseus: he waited on a spike trap, or walked onto
    /// raised spikes.
    case impaled
    /// A Medusa face saw Theseus step toward it.
    case petrified
    /// Theseus fell into the chasm: he waited on a crumbling floor.
    case fell
    /// Theseus is on the exit tile, alive after the Minotaur's reply, and
    /// will step out through the door. This is the win.
    case escaped

    public var isLoss: Bool {
        self == .captured || self == .impaled || self == .petrified || self == .fell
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
    /// Minotaur steps that weight-plate doors or gates changed (blocked,
    /// diverted, or let through).
    public let minotaurPlateSteps: UInt8
    /// The raised spike before the turn (lowered this turn), or -1.
    public let spikeBefore: Int16
    /// The raised spike after the turn, or -1.
    public let spikeAfter: Int16
    public let status: GameStatus
    /// Every tile Theseus passed through this turn, in order, with how he
    /// got there (steps, slides, teleports, belts, rides). Empty on levels
    /// without the newer mechanics: there he just goes `theseusFrom` →
    /// `theseusTo`.
    public let theseusMoves: [ActorMove]
    /// The same for the Minotaur (empty without the newer mechanics: there
    /// he goes `minotaurFrom` → step 1 → step 2).
    public let minotaurMoves: [ActorMove]
    /// What changed in the world this turn, in order.
    public let events: [TurnEvent]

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
        minotaurPlateSteps: UInt8 = 0,
        spikeBefore: Int16 = -1,
        spikeAfter: Int16 = -1,
        status: GameStatus,
        theseusMoves: [ActorMove] = [],
        minotaurMoves: [ActorMove] = [],
        events: [TurnEvent] = [],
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
        self.minotaurPlateSteps = minotaurPlateSteps
        self.spikeBefore = spikeBefore
        self.spikeAfter = spikeAfter
        self.status = status
        self.theseusMoves = theseusMoves
        self.minotaurMoves = minotaurMoves
        self.events = events
    }

    /// Theseus's tiles this turn, start included.
    public var theseusTiles: [UInt8] {
        theseusMoves.isEmpty ? [theseusFrom, theseusTo] : [theseusFrom] + theseusMoves.map(\.tile)
    }

    /// The Minotaur's tiles this turn, start included.
    public var minotaurTiles: [UInt8] {
        minotaurMoves.isEmpty ? [minotaurFrom, minotaurAfterStep1, minotaurAfterStep2] : [minotaurFrom] + minotaurMoves.map(\.tile)
    }
}

/// How an actor reached a tile during a turn.
public enum MoveKind: UInt8, Hashable, Sendable {
    /// Walked (Theseus's move, a Minotaur step).
    case step
    /// Slid across ice.
    case slide
    /// Teleported.
    case teleport
    /// Pushed by a conveyor.
    case conveyor
    /// Carried by an auto-turnstile or a moving floor.
    case carried
    /// Stepped into the tile a pushed box left.
    case push
}

/// One tile an actor reached during a turn.
public struct ActorMove: Hashable, Sendable {
    public let tile: UInt8
    public let kind: MoveKind

    public init(tile: UInt8, kind: MoveKind) {
        self.tile = tile
        self.kind = kind
    }
}

/// A change to the world during a turn, for animation.
public enum TurnEvent: Hashable, Sendable {
    /// A crumbling floor collapsed into a pit.
    case crumbled(tile: UInt8)
    /// A locking gate locked (index into the level's gates).
    case gateLocked(gate: Int)
    /// A toggle plate was pressed (dense group index, 0 = A, 1 = B).
    case togglePressed(group: Int, role: Int)
    /// A groove box slid from one tile to another.
    case boxMoved(groove: Int, from: UInt8, to: UInt8)
    /// A manual turnstile turned (arms after the turn).
    case turnstileTurned(turnstile: Int, clockwise: Bool, arms: UInt8)
    /// The clockwork advanced: auto-turnstiles turned, moving floors moved.
    case clockTicked(phase: Int)
}

/// The result of asking the rules to apply an action.
public enum StepResult: Hashable, Sendable {
    /// A wall (or another blocker) stops the move. No turn passes.
    case blocked
    /// The action would leave the state unchanged (e.g. waiting while the
    /// Minotaur is stuck). No turn passes and it isn't counted.
    case noOp
    /// The game is already over; nothing can be done.
    case gameOver
    /// A turn passed.
    case turn(GameState, TurnRecord)
}

/// The Minotaur's reply to Theseus's position, packed into 16 bits for
/// table storage: bits 0–7 the Minotaur's new tile, bit 8 capture, bits
/// 9–10 the steps forfeited (or, on a capture, the steps taken), bits 11–12
/// steps blocked or diverted by spikes, bits 13–14 steps changed by
/// weight-plate doors. Without a capture both steps are always tried, so
/// steps taken = 2 − forfeited; with one he forfeits none.
public struct MinotaurReply: Hashable, Sendable {
    public let raw: UInt16

    @inlinable
    public init(raw: UInt16) {
        self.raw = raw
    }

    @inlinable
    public init(minotaur: Int, captured: Bool, steps: Int, blockedSteps: Int, spikeBlocks: Int = 0, plateSteps: Int = 0) {
        let counted = captured ? steps : blockedSteps
        self.raw = UInt16(minotaur) | (captured ? 0x100 : 0) | UInt16(counted << 9) | UInt16(spikeBlocks << 11) | UInt16(plateSteps << 13)
    }

    @inlinable public var minotaur: Int {
        Int(raw & 0xFF)
    }

    @inlinable public var captured: Bool {
        raw & 0x100 != 0
    }

    @inlinable public var steps: Int {
        let counted = Int((raw >> 9) & 0b11)
        return captured ? counted : 2 - counted
    }

    @inlinable public var blockedSteps: Int {
        captured ? 0 : Int((raw >> 9) & 0b11)
    }

    @inlinable public var spikeBlocks: Int {
        Int((raw >> 11) & 0b11)
    }

    @inlinable public var plateSteps: Int {
        Int((raw >> 13) & 0b11)
    }
}

public extension CompiledLevel {
    /// The game status of a state.
    @inlinable
    func status(of state: GameState) -> GameStatus {
        if mechanics != nil {
            return mechanicsStatus(of: state)
        }
        if state.isPetrified {
            return .petrified
        }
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
    /// wall (or the boundary) blocks him. Ignores spikes, and plates (see
    /// ``theseusMove(from:_:minotaur:)``).
    @inlinable
    func theseusMove(from tile: Int, _ direction: Direction) -> Int? {
        wallMasks[tile] & direction.bit == 0 ? tile + offset(direction) : nil
    }

    /// Where Theseus would land moving `direction` from `tile` with the
    /// Minotaur on `minotaur` (plates under either of them flip their
    /// doors), or `nil` if a wall blocks him. Ignores spikes.
    @inlinable
    func theseusMove(from tile: Int, _ direction: Direction, minotaur: Int) -> Int? {
        wallMask(tile, theseus: tile, minotaur: minotaur) & direction.bit == 0 ? tile + offset(direction) : nil
    }

    /// Where Theseus lands taking `action` from `tile` while the Minotaur
    /// stands on `minotaur`, or `nil` if a wall or a plate door blocks him.
    /// Raised spikes don't block: walking onto them kills him.
    @inlinable
    func theseusLanding(from tile: Int, _ action: Action, minotaur: Int) -> Int? {
        guard let direction = action.direction else {
            return tile
        }

        return theseusMove(from: tile, direction, minotaur: minotaur)
    }

    /// The spike raised by a turn that Theseus started on `from`: that tile
    /// if it's a spike trap, else -1.
    @inlinable
    func spikeRaised(leaving from: Int) -> Int {
        isSpike(from) ? from : -1
    }

    /// One Minotaur step: toward Theseus's column if the way is open, else
    /// toward his row, else nowhere. `blocked` is a tile he can't enter
    /// (raised spikes; -1 for none). Walls include the doors of plates the
    /// two of them stand on right now. Returns his tile afterward.
    @inlinable
    func minotaurStep(minotaur: Int, theseus: Int, blocked: Int = -1) -> Int {
        minotaurStep(minotaur: minotaur, theseus: theseus, blocked: blocked, mask: wallMask(minotaur, theseus: theseus, minotaur: minotaur))
    }

    /// One Minotaur step against an explicit wall `mask` for his tile.
    @inlinable @inline(__always)
    func minotaurStep(minotaur: Int, theseus: Int, blocked: Int, mask: UInt8) -> Int {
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
    @inlinable @inline(__always)
    func minotaurReply(minotaur: Int, theseus: Int, blocked: Int = -1) -> MinotaurReply {
        var current = minotaur
        var steps = 0
        var forfeited = 0
        var spikeBlocks = 0
        var plateSteps = 0
        // Plate-free levels (most of them) skip the door bookkeeping.
        let hasPlates = plates.count > 0
        for _ in 0 ..< 2 {
            let mask = hasPlates ? wallMask(current, theseus: theseus, minotaur: current) : wallMasks[current]
            let next = minotaurStep(minotaur: current, theseus: theseus, blocked: blocked, mask: mask)
            if blocked >= 0, next != minotaurStep(minotaur: current, theseus: theseus, blocked: -1, mask: mask) {
                spikeBlocks += 1
            }
            if hasPlates, mask != wallMasks[current], next != minotaurStep(minotaur: current, theseus: theseus, blocked: blocked, mask: wallMasks[current]) {
                plateSteps += 1
            }
            if next == current {
                forfeited += 1
            } else {
                steps += 1
                current = next
                if current == theseus {
                    return MinotaurReply(minotaur: current, captured: true, steps: steps, blockedSteps: forfeited, spikeBlocks: spikeBlocks, plateSteps: plateSteps)
                }
            }
        }
        return MinotaurReply(minotaur: current, captured: false, steps: steps, blockedSteps: forfeited, spikeBlocks: spikeBlocks, plateSteps: plateSteps)
    }

    /// Applies one action. This is the single source of truth for the game's
    /// turn: the solver's tables, the editor's play board and the game all
    /// agree with it (the solver tests check that).
    ///
    /// Order: Theseus moves (walls and plate doors block); a move toward a
    /// Medusa face that sees him petrifies him first; walking into the
    /// Minotaur is capture, and onto raised spikes is death. Environment: last turn's spike
    /// drops, and the spike Theseus started on (if any) rises; rising under
    /// him (a wait) is death. Then the Minotaur takes two steps, with raised
    /// spikes blocking. Plate doors are re-read before every movement, with
    /// the actors where they stand at that moment.
    func step(_ state: GameState, _ action: Action) -> StepResult {
        guard status(of: state) == .ongoing else {
            return .gameOver
        }

        if mechanics != nil {
            var tracer = RecordingTracer()
            let resolution = resolve(state, action, tracer: &tracer)
            switch resolution.kind {
            case .blocked:
                return .blocked
            case .noOp:
                return .noOp
            case .turn:
                let next = resolution.next
                let moved = resolution.status == .petrified ? state : next
                return .turn(next, TurnRecord(
                    action: action,
                    theseusFrom: state.theseus,
                    theseusTo: moved.theseus,
                    minotaurFrom: state.minotaur,
                    minotaurAfterStep1: resolution.step1,
                    minotaurAfterStep2: resolution.step2,
                    minotaurSteps: resolution.minotaurSteps,
                    minotaurBlockedSteps: resolution.minotaurBlockedSteps,
                    minotaurSpikeBlocks: resolution.minotaurSpikeBlocks,
                    minotaurPlateSteps: resolution.minotaurPlateSteps,
                    spikeBefore: state.raisedSpike,
                    spikeAfter: next.raisedSpike,
                    status: resolution.status,
                    theseusMoves: tracer.theseusMoves,
                    minotaurMoves: tracer.minotaurMoves,
                    events: tracer.events,
                ))
            }
        }

        let from = Int(state.theseus)
        let minotaur = Int(state.minotaur)
        guard let to = theseusLanding(from: from, action, minotaur: minotaur) else {
            return .blocked
        }

        // Stepping toward a Medusa face that sees him: stone, before he moves.
        if let direction = action.direction, petrifyingFace(theseus: from, direction: direction, minotaur: minotaur) >= 0 {
            var next = state
            next.isPetrified = true
            return .turn(next, record(action, state, next, step1: minotaur, step2: minotaur, reply: nil, status: .petrified))
        }

        // Walking into the Minotaur: captured before anything else happens.
        if to == minotaur {
            let next = GameState(theseus: UInt8(to), minotaur: state.minotaur, raisedSpike: state.raisedSpike)
            return .turn(next, record(action, state, next, step1: minotaur, step2: minotaur, reply: nil, status: .captured))
        }

        // Walking onto the raised spike (the tile he left last turn): impaled.
        if action != .wait, to == Int(state.raisedSpike) {
            let next = GameState(theseus: UInt8(to), minotaur: state.minotaur, raisedSpike: state.raisedSpike)
            return .turn(next, record(action, state, next, step1: minotaur, step2: minotaur, reply: nil, status: .impaled))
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
            minotaurPlateSteps: UInt8(reply?.plateSteps ?? 0),
            spikeBefore: before.raisedSpike,
            spikeAfter: after.raisedSpike,
            status: status,
        )
    }
}
