//
//  Choreography.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import simd

/// The level facts the renderer and the choreographer share: the compiled
/// rules tables, the doors, and the scene geometry.
public struct BoardStage: Equatable, Sendable {
    public let level: Level
    public let compiled: CompiledLevel
    public let geometry: BoardGeometry

    public init(level: Level) {
        self.level = level
        self.compiled = CompiledLevel(level)
        self.geometry = BoardGeometry(width: level.width, height: level.height)
    }

    /// The world position of a compact tile index.
    public func position(_ tile: Int) -> SIMD3<Float> {
        geometry.center(compiled.tile(at: tile))
    }
}

/// How an actor's game ends, as the renderer shows it.
public enum ActorFate: Equatable, Sendable {
    case alive
    /// The Minotaur caught him (or he walked into the Minotaur).
    case captured
    /// Spikes rose under him.
    case impaled
    /// A Medusa face turned him to stone.
    case petrified
    /// He stepped out through the exit door.
    case escaped
}

/// One actor movement in a timeline.
public struct ActorMove: Equatable, Sendable {
    public enum Easing: Equatable, Sendable {
        case linear
        case easeIn
        case easeInOut
    }

    public var start: Double
    public var duration: Double
    public var from: SIMD3<Float>
    public var to: SIMD3<Float>
    /// Compact tile indices before and after, or -1 off the board. The
    /// actor counts as standing on `toTile` from the move's midpoint, which
    /// is when weight plates react.
    public var fromTile: Int
    public var toTile: Int
    /// Peak height of the hop.
    public var arc: Float
    public var easing: Easing

    public var end: Double {
        start + duration
    }

    public init(start: Double, duration: Double, from: SIMD3<Float>, to: SIMD3<Float>, fromTile: Int, toTile: Int, arc: Float, easing: Easing = .linear) {
        self.start = start
        self.duration = duration
        self.from = from
        self.to = to
        self.fromTile = fromTile
        self.toTile = toTile
        self.arc = arc
        self.easing = easing
    }
}

/// Where everything is at one instant of a choreography.
public struct BoardPose: Equatable, Sendable {
    public var theseus: SIMD3<Float>
    public var minotaur: SIMD3<Float>
    /// The tiles the actors count as standing on (-1 off the board), for
    /// weight-plate doors.
    public var theseusTile: Int
    public var minotaurTile: Int
    /// Compact index of the raised spike trap, or -1.
    public var raisedSpike: Int
    public var fate: ActorFate
    /// 0…1 through the fate animation.
    public var fateProgress: Float
}

/// A turn (or intro, or bump) as a timeline the renderer samples each frame.
///
/// Logic resolves instantly in `GameRules`; this only replays a
/// `TurnRecord` (`docs/game/turn-resolution.md#Animation playback`). It's a
/// pure value, so playback can be fast-forwarded, reversed for undo, and
/// tested without a renderer.
public struct Choreography: Equatable, Sendable {
    public var theseusStart: SIMD3<Float>
    public var theseusStartTile: Int
    public var minotaurStart: SIMD3<Float>
    public var minotaurStartTile: Int
    public var theseusMoves: [ActorMove]
    public var minotaurMoves: [ActorMove]
    public var spikeBefore: Int
    public var spikeAfter: Int
    /// When last turn's spike drops and this turn's rises (the environment phase).
    public var spikeTime: Double
    public var fate: ActorFate
    public var fateStart: Double
    public var fateDuration: Double
    public var duration: Double
    /// Plays the timeline backward (undo).
    public var isReversed: Bool

    /// The pose at `time` seconds into playback.
    public func pose(at time: Double) -> BoardPose {
        let t = isReversed ? duration - time : time
        let theseus = Self.sample(theseusMoves, at: t, start: theseusStart, startTile: theseusStartTile)
        let minotaur = Self.sample(minotaurMoves, at: t, start: minotaurStart, startTile: minotaurStartTile)
        let fateActive = fate != .alive && t >= fateStart
        let progress = fateDuration > 0 ? Float(min(max((t - fateStart) / fateDuration, 0), 1)) : 1
        return BoardPose(
            theseus: theseus.position,
            minotaur: minotaur.position,
            theseusTile: theseus.tile,
            minotaurTile: minotaur.tile,
            raisedSpike: t < spikeTime ? spikeBefore : spikeAfter,
            fate: fateActive ? fate : .alive,
            fateProgress: fateActive ? progress : 0,
        )
    }

    /// The same timeline played backward.
    public func reversed() -> Choreography {
        var copy = self
        copy.isReversed.toggle()
        return copy
    }

    private static func sample(_ moves: [ActorMove], at t: Double, start: SIMD3<Float>, startTile: Int) -> (position: SIMD3<Float>, tile: Int) {
        var position = start
        var tile = startTile
        for move in moves {
            if t >= move.end {
                position = move.to
                tile = move.toTile
                continue
            }
            if t <= move.start {
                break
            }

            let s = Float((t - move.start) / move.duration)
            let eased: Float =
                switch move.easing {
                case .linear: s
                case .easeIn: s * s
                case .easeInOut: s * s * (3 - 2 * s)
                }
            position = simd_mix(move.from, move.to, SIMD3(repeating: eased))
            position.y += 4 * move.arc * s * (1 - s)
            tile = s < 0.5 ? move.fromTile : move.toTile
            break
        }
        return (position, tile)
    }
}

/// Builds choreographies from rules results. Durations follow
/// `docs/game/turn-resolution.md` (SDL 0.15 s, theseustv 0.16/0.27 s).
public enum Choreographer {
    public static let hopDuration = 0.16
    public static let minotaurStepDuration = 0.22
    public static let phaseGap = 0.04
    public static let fateDuration = 0.45
    public static let exitPause = 0.12
    public static let exitDuration = 0.32
    public static let theseusArc: Float = 0.22
    public static let minotaurArc: Float = 0.1

    /// A state shown at rest.
    public static func still(_ state: GameState, in stage: BoardStage) -> Choreography {
        let status = stage.compiled.status(of: state)
        var still = base(theseus: Int(state.theseus), minotaur: Int(state.minotaur), spike: Int(state.raisedSpike), in: stage)
        if status.isLoss {
            still.fate = fate(for: status)
            still.fateStart = 0
            still.fateDuration = 0
        } else if status == .escaped {
            // At rest after a win, Theseus is outside the exit door.
            still.theseusStart = stage.geometry.outside(stage.level.exit)
            still.theseusStartTile = -1
            still.fate = .escaped
            still.fateStart = 0
            still.fateDuration = 0
        }
        return still
    }

    /// The level opening: the Minotaur drops in and Theseus walks in
    /// through the entrance (cosmetic; turn 0 starts when it ends).
    public static func intro(in stage: BoardStage) -> Choreography {
        let state = stage.compiled.initialState
        let entrance = Int(state.theseus)
        let minotaur = Int(state.minotaur)
        var intro = base(theseus: entrance, minotaur: minotaur, spike: -1, in: stage)
        let minotaurAt = stage.position(minotaur)
        intro.minotaurStart = minotaurAt + SIMD3(0, 6, 0)
        intro.minotaurMoves = [ActorMove(start: 0, duration: 0.42, from: intro.minotaurStart, to: minotaurAt, fromTile: minotaur, toTile: minotaur, arc: 0, easing: .easeIn)]
        let outside = stage.geometry.outside(stage.level.entrance)
        intro.theseusStart = outside
        intro.theseusStartTile = -1
        intro.theseusMoves = [ActorMove(start: 0.5, duration: 0.34, from: outside, to: stage.position(entrance), fromTile: -1, toTile: entrance, arc: theseusArc)]
        intro.duration = 0.84
        return intro
    }

    /// Theseus nudging a wall: feedback for a blocked move (no turn passes).
    public static func bump(_ state: GameState, toward direction: Direction, in stage: BoardStage) -> Choreography {
        let tile = Int(state.theseus)
        var bump = base(theseus: tile, minotaur: Int(state.minotaur), spike: Int(state.raisedSpike), in: stage)
        let at = stage.position(tile)
        let nudge = at + BoardGeometry.offset(direction) * 0.18
        bump.theseusMoves = [
            ActorMove(start: 0, duration: 0.07, from: at, to: nudge, fromTile: tile, toTile: tile, arc: 0.04),
            ActorMove(start: 0.07, duration: 0.09, from: nudge, to: at, fromTile: tile, toTile: tile, arc: 0),
        ]
        bump.duration = 0.16
        return bump
    }

    /// One turn: Theseus's move, the environment (spikes), the Minotaur's two
    /// steps, then any death, or the walk out through the exit.
    public static func turn(_ record: TurnRecord, in stage: BoardStage) -> Choreography {
        let from = Int(record.theseusFrom)
        let to = Int(record.theseusTo)
        var turn = base(theseus: from, minotaur: Int(record.minotaurFrom), spike: Int(record.spikeBefore), in: stage)
        turn.spikeAfter = Int(record.spikeAfter)

        var clock = 0.0
        if from != to {
            turn.theseusMoves.append(ActorMove(start: 0, duration: hopDuration, from: stage.position(from), to: stage.position(to), fromTile: from, toTile: to, arc: theseusArc))
            clock = hopDuration
        }

        switch record.status {
        case .petrified:
            return finish(turn, fate: .petrified, at: 0)
        case .captured where to == Int(record.minotaurFrom):
            // He walked into the Minotaur.
            return finish(turn, fate: .captured, at: clock)
        default:
            break
        }

        turn.spikeTime = clock
        if record.status == .impaled {
            return finish(turn, fate: .impaled, at: clock + phaseGap)
        }

        clock += phaseGap
        var minotaur = Int(record.minotaurFrom)
        for next in [Int(record.minotaurAfterStep1), Int(record.minotaurAfterStep2)] where next != minotaur {
            turn.minotaurMoves.append(ActorMove(start: clock, duration: minotaurStepDuration, from: stage.position(minotaur), to: stage.position(next), fromTile: minotaur, toTile: next, arc: minotaurArc, easing: .easeInOut))
            clock += minotaurStepDuration
            minotaur = next
        }

        switch record.status {
        case .captured:
            return finish(turn, fate: .captured, at: clock)

        case .escaped:
            let start = clock + exitPause
            turn.theseusMoves.append(ActorMove(start: start, duration: exitDuration, from: stage.position(to), to: stage.geometry.outside(stage.level.exit), fromTile: to, toTile: -1, arc: theseusArc))
            return finish(turn, fate: .escaped, at: start + exitDuration)

        case .ongoing, .impaled, .petrified:
            // A wait against a stuck Minotaur still reads as a beat.
            turn.duration = max(clock, 0.14)
            return turn
        }
    }

    private static func base(theseus: Int, minotaur: Int, spike: Int, in stage: BoardStage) -> Choreography {
        Choreography(
            theseusStart: stage.position(theseus),
            theseusStartTile: theseus,
            minotaurStart: stage.position(minotaur),
            minotaurStartTile: minotaur,
            theseusMoves: [],
            minotaurMoves: [],
            spikeBefore: spike,
            spikeAfter: spike,
            spikeTime: 0,
            fate: .alive,
            fateStart: 0,
            fateDuration: 0,
            duration: 0,
            isReversed: false,
        )
    }

    private static func finish(_ choreography: Choreography, fate: ActorFate, at start: Double) -> Choreography {
        var finished = choreography
        finished.fate = fate
        finished.fateStart = start
        finished.fateDuration = fateDuration
        finished.duration = start + fateDuration
        return finished
    }

    private static func fate(for status: GameStatus) -> ActorFate {
        switch status {
        case .ongoing: .alive
        case .captured: .captured
        case .impaled: .impaled
        case .petrified: .petrified
        case .escaped: .escaped
        }
    }
}
