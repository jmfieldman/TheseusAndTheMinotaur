//
//  Choreography.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import simd

/// The level facts the renderer and the choreographer share.
public struct BoardStage: Equatable, Sendable {
    public let level: Level
    public let compiled: CompiledLevel
    public let geometry: BoardGeometry

    public init(level: Level) {
        self.level = level
        self.compiled = CompiledLevel(level)
        self.geometry = BoardGeometry(width: level.width, height: level.height)
    }

    /// The grid-space center of a compact tile index.
    public func position(_ tile: Int) -> SIMD3<Float> {
        geometry.center(compiled.tile(at: tile))
    }

    /// The direction from one compact tile to an adjacent one.
    public func direction(from: Int, to: Int) -> SIMD2<Float> {
        let a = compiled.tile(at: from)
        let b = compiled.tile(at: to)
        return SIMD2(Float(b.x - a.x), Float(b.y - a.y))
    }
}

/// How the game ended, as the renderer shows it.
public enum ActorFate: Equatable, Sendable {
    case alive
    case captured
    case impaled
    case petrified
    case escaped
}

/// Actor body sizes (`SDL/src/render/actor_render.c`).
public enum ActorSize {
    /// 8 voxels of 16 per tile.
    public static let theseus: Float = 0.5
    /// 12 voxels.
    public static let minotaur: Float = 0.75
}

/// One actor at one instant, in grid space. A local point `p` of the actor
/// (base at `y = 0`) is drawn at `rotation * deform(p) + translation`.
public struct ActorPose: Equatable, Sendable {
    public var translation: SIMD3<Float>
    public var rotation: simd_quatf
    public var deform: Deform
    /// Center of the blob shadow (grid x, z) and its scale.
    public var shadowCenter: SIMD2<Float>
    public var shadowScale: Float
    public var isVisible: Bool
    public var isStone: Bool

    static func standing(at position: SIMD3<Float>, facing: Float = 0, shadowScale: Float) -> ActorPose {
        ActorPose(translation: position, rotation: simd_quatf(angle: facing, axis: [0, 1, 0]), deform: .identity, shadowCenter: SIMD2(position.x, position.z), shadowScale: shadowScale, isVisible: true, isStone: false)
    }
}

/// Everything at one instant of a choreography.
public struct BoardPose: Equatable, Sendable {
    public var theseus: ActorPose
    public var minotaur: ActorPose
    /// 0 while the Minotaur rolls (horns tucked), 1 otherwise.
    public var hornScale: Float
    /// The tiles the actors count as standing on (-1 off the board), for
    /// weight-plate doors.
    public var theseusTile: Int
    public var minotaurTile: Int
    /// Spike heights 0…1 for every spike that is up or moving.
    public var spikeHeights: [Int: Float]
    /// The death burst and how far into it (simulation seconds).
    public var death: DeathPlan?
    public var deathTime: Float
    /// 0…1: the exit gate closing behind an escaped Theseus.
    public var gateProgress: Float
}

/// A moment in a timeline the renderer reacts to with real-time effects
/// (wobbles, dust, camera shake) that outlive the timeline itself.
public struct TimelineEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Theseus finished a hop: start his landing wobble.
        case theseusLanded
        /// The Minotaur finished a step at `position`. `isFinal` starts his
        /// wobble and horn regrowth; `dust` adds a puff and the shake.
        case minotaurLanded(position: SIMD3<Float>, isFinal: Bool, dust: Bool)
        case shake(duration: Float, amplitude: Float)
    }

    public var time: Double
    public var kind: Kind
}

/// A turn (or intro, bump, undo) as a timeline sampled every frame.
///
/// Logic resolves instantly in `GameRules`; this replays a `TurnRecord` with
/// the SDL prototype's motion (`SDL/src/engine/anim_queue.c`,
/// `SDL/src/scene/puzzle_scene.c`): phases run one after another
/// (Theseus, effects, environment, Minotaur steps), with no overlap. It's a
/// pure value, so it can be tested without a renderer.
public struct Choreography: Equatable, Sendable {
    enum TheseusMotion: Equatable, Sendable {
        /// A hop. `arc` is the peak height; `shadowLift` scales the arc for
        /// the shadow (`thop`); `deforms` runs the squash timeline.
        case hop(start: Double, duration: Double, from: SIMD3<Float>, to: SIMD3<Float>, fromTile: Int, toTile: Int, arc: Float, shadowLift: Float, deforms: Bool)
        /// A nudge against something immovable, back to `at`.
        case bump(start: Double, duration: Double, at: SIMD3<Float>, direction: SIMD2<Float>, reach: Float)
        /// The stretch before a hazard death.
        case taffy(start: Double, duration: Double)
        /// Turning to stone, or back (undo).
        case look(start: Double, stone: Bool)

        var start: Double {
            switch self {
            case let .hop(start, _, _, _, _, _, _, _, _), let .bump(start, _, _, _, _), let .taffy(start, _), let .look(start, _): start
            }
        }
    }

    enum MinotaurMotion: Equatable, Sendable {
        case roll(start: Double, duration: Double, from: SIMD3<Float>, fromTile: Int, toTile: Int, direction: SIMD2<Float>, retractsHorns: Bool)
        case drop(start: Double, duration: Double, from: SIMD3<Float>, to: SIMD3<Float>, tile: Int)
        case recoil(start: Double)
    }

    struct SpikeChange: Equatable, Sendable {
        var tile: Int
        var raising: Bool
        var start: Double
        var duration: Double
    }

    struct DeathSegment: Equatable, Sendable {
        var plan: DeathPlan
        var start: Double
        /// Rewinding (undo): plays the burst backward from `settleTime`.
        var rewindFrom: Float?
    }

    var theseusStart: SIMD3<Float>
    var theseusStartTile: Int
    var theseusStartsHidden = false
    var theseusStartsStone = false
    var minotaurStart: SIMD3<Float>
    var minotaurStartTile: Int
    var facingStart: Float
    var facingEnd: Float
    var theseusMotions: [TheseusMotion] = []
    var minotaurMotions: [MinotaurMotion] = []
    var spikeStart: Int
    var spikeChanges: [SpikeChange] = []
    var deathSegment: DeathSegment?
    var gate: (start: Double, duration: Double)?
    public internal(set) var events: [TimelineEvent] = []
    public internal(set) var duration: Double = 0
    /// How the turn ended.
    public internal(set) var fate: ActorFate = .alive
    /// Played backward (undo).
    public internal(set) var isReversed = false
    /// The win is optimal: celebrate with a spin.
    public internal(set) var celebratesWithSpin = false

    /// How many Theseus moves and Minotaur steps the timeline has.
    public var theseusMoveCount: Int {
        theseusMotions.count {
            if case .hop = $0 {
                true
            } else {
                false
            }
        }
    }

    public var minotaurStepCount: Int {
        minotaurMotions.count {
            if case .roll = $0 {
                true
            } else {
                false
            }
        }
    }

    public static func == (lhs: Choreography, rhs: Choreography) -> Bool {
        lhs.theseusMotions == rhs.theseusMotions && lhs.minotaurMotions == rhs.minotaurMotions && lhs.spikeChanges == rhs.spikeChanges && lhs.deathSegment == rhs.deathSegment && lhs.duration == rhs.duration && lhs.theseusStart == rhs.theseusStart && lhs.minotaurStart == rhs.minotaurStart && lhs.events == rhs.events && lhs.isReversed == rhs.isReversed && lhs.gate?.start == rhs.gate?.start
    }

    // MARK: Sampling

    /// The pose at `time` seconds into playback.
    public func pose(at time: Double) -> BoardPose {
        let theseus = sampleTheseus(time)
        let minotaur = sampleMinotaur(time)
        var pose = BoardPose(
            theseus: theseus.pose,
            minotaur: minotaur.pose,
            hornScale: minotaur.horns,
            theseusTile: theseus.tile,
            minotaurTile: minotaur.tile,
            spikeHeights: sampleSpikes(time),
            death: nil,
            deathTime: 0,
            gateProgress: 0,
        )
        if let death = deathSegment, time >= death.start {
            pose.death = death.plan
            let elapsed = Float(time - death.start)
            if let settle = death.rewindFrom {
                pose.deathTime = settle * (1 - Ease.smooth(elapsed / DeathSimulation.rewindDuration))
                pose.theseus.isVisible = elapsed >= DeathSimulation.rewindDuration
                if !pose.theseus.isVisible {
                    pose.theseus.shadowScale = 0
                } else {
                    pose.death = nil
                }
            } else {
                pose.deathTime = elapsed
                pose.theseus.isVisible = false
                pose.theseus.shadowScale = 0
            }
        }
        if let gate, time >= gate.start {
            pose.gateProgress = Ease.outQuad(Ease.clamp01(Float((time - gate.start) / gate.duration)))
        }
        return pose
    }

    private func sampleTheseus(_ t: Double) -> (pose: ActorPose, tile: Int) {
        var position = theseusStart
        var tile = theseusStartTile
        var deform = Deform.identity
        var lift: Float = 0
        var isStone = theseusStartsStone
        var isVisible = !theseusStartsHidden
        for motion in theseusMotions {
            switch motion {
            case let .hop(start, duration, from, to, fromTile, toTile, arc, shadowLift, deforms):
                if t >= start + duration {
                    position = to
                    tile = toTile
                    continue
                }
                guard t > start else {
                    break
                }

                let u = Float((t - start) / duration)
                let travel = Ease.outCubic(u)
                let a = Ease.parabolicArc(u)
                position = simd_mix(from, to, SIMD3(repeating: travel))
                position.y = from.y + (to.y - from.y) * travel + arc * a
                tile = u < 0.5 ? fromTile : toTile
                lift = a * shadowLift
                if deforms {
                    let direction = simd_length(SIMD2(to.x - from.x, to.z - from.z)) > 0.001 ? simd_normalize(SIMD2(to.x - from.x, to.z - from.z)) : SIMD2<Float>.zero
                    deform = Self.hopDeform(u, direction: direction)
                }

            case let .bump(start, duration, at, direction, reach):
                guard t > start, t < start + duration else {
                    continue
                }

                let u = Float((t - start) / duration)
                let (offset, bumpDeform) = Self.bump(u, direction: direction, reach: reach)
                position = at + SIMD3(direction.x, 0, direction.y) * offset
                deform = bumpDeform

            case let .taffy(start, duration):
                guard t > start else {
                    continue
                }

                let u = Ease.clamp01(Float((t - start) / duration))
                deform = .taffy(1 + 2 * u * u)

            case let .look(start, stone):
                if t >= start {
                    isStone = stone
                }
            }
        }
        if theseusStartsHidden, let first = theseusMotions.first, t >= first.start {
            isVisible = true
        }
        let pose = ActorPose(
            translation: position,
            rotation: simd_quatf(angle: 0, axis: [0, 1, 0]),
            deform: deform,
            shadowCenter: SIMD2(position.x, position.z),
            shadowScale: 1 - lift * 0.5,
            isVisible: isVisible,
            isStone: isStone,
        )
        return (pose, tile)
    }

    private func sampleMinotaur(_ t: Double) -> (pose: ActorPose, tile: Int, horns: Float) {
        var pose = ActorPose.standing(at: minotaurStart, facing: facingStart, shadowScale: 0.85)
        var tile = minotaurStartTile
        let half = ActorSize.minotaur / 2
        let rolls = minotaurMotions.filter {
            if case .roll = $0 {
                true
            } else {
                false
            }
        }
        var horns: Float = 1
        for motion in minotaurMotions {
            switch motion {
            case let .roll(start, duration, from, fromTile, toTile, direction, _):
                let end = start + duration
                let d = SIMD3(direction.x, 0, direction.y)
                if t >= end {
                    pose = .standing(at: from + d, facing: Self.facing(direction), shadowScale: 0.85)
                    tile = toTile
                    continue
                }
                guard t > start else {
                    break
                }

                let u = Float((t - start) / duration)
                if u < 0.08 {
                    // Anticipation squat on the spot.
                    let s = Ease.smooth(u / 0.08)
                    pose.deform = Deform(squash: 1 - 0.08 * s, flare: 0.04 * s)
                    tile = fromTile
                } else {
                    // Tip over the leading bottom edge.
                    let rt = (u - 0.08) / 0.92
                    let et = 1 - (1 - rt) * (1 - rt)
                    let arc = 0.10 * Ease.parabolicArc(rt)
                    let pivot = d * half
                    let residual = et * (1 - ActorSize.minotaur)
                    let rotation = simd_quatf(angle: et * .pi / 2, axis: simd_cross(SIMD3<Float>(0, 1, 0), d))
                    let target = from + pivot + d * residual + SIMD3(0, arc, 0)
                    pose.rotation = rotation
                    pose.translation = target - rotation.act(pivot)
                    pose.deform = .identity
                    let center = pose.translation + rotation.act(SIMD3(0, half, 0))
                    pose.shadowCenter = SIMD2(center.x, center.z)
                    pose.shadowScale = 0.85 * (1 - 1.5 * arc)
                    tile = rt < 0.5 ? fromTile : toTile
                }

            case let .drop(start, duration, from, to, dropTile):
                if t >= start + duration {
                    pose.translation = to
                    tile = dropTile
                    continue
                }
                let u = t > start ? Ease.inQuad(Float((t - start) / duration)) : 0
                pose.translation = simd_mix(from, to, SIMD3(repeating: u))
                pose.shadowScale = 0.85 * Ease.clamp01(1 - (pose.translation.y - to.y) / 6)

            case let .recoil(start):
                guard t > start, t < start + 0.15 else {
                    continue
                }

                let pulse = sin(.pi * Float((t - start) / 0.15)) * 0.08
                pose.deform = Deform(squash: 1 + pulse, flare: -0.3 * pulse)
            }
        }
        // Horns tuck in as his first step starts and stay tucked until the
        // last one lands; the renderer regrows them during his wobble.
        if case let .roll(firstStart, firstDuration, _, _, _, _, retracts)? = rolls.first,
           case let .roll(lastStart, lastDuration, _, _, _, _, _)? = rolls.last
        {
            let lastEnd = lastStart + lastDuration
            if t > firstStart, t < lastEnd {
                let u = Float((t - firstStart) / firstDuration)
                horns = retracts && u < 0.06 ? 1 - (u / 0.06) * (u / 0.06) : 0
            } else {
                horns = 1
            }
            if t >= lastEnd {
                pose.rotation = simd_quatf(angle: facingEnd, axis: [0, 1, 0])
            }
        }
        return (pose, tile, horns)
    }

    private func sampleSpikes(_ t: Double) -> [Int: Float] {
        var heights: [Int: Float] = [:]
        if spikeStart >= 0 {
            heights[spikeStart] = 1
        }
        for change in spikeChanges {
            let u = Ease.smooth(Float((t - change.start) / change.duration))
            heights[change.tile] = change.raising ? u : 1 - u
        }
        return heights.filter { $0.value > 0.0001 }
    }

    // MARK: SDL curves

    /// Theseus's hop squash, flare and lean by linear progress
    /// (`puzzle_scene.c:3141-3210`).
    static func hopDeform(_ t: Float, direction: SIMD2<Float>) -> Deform {
        var squash: Float
        var flare: Float
        if t < 0.10 {
            let s = Ease.smooth(t / 0.10)
            squash = 1 - 0.08 * s
            flare = 0.06 * s
        } else if t < 0.50 {
            let s = Ease.smooth((t - 0.10) / 0.40)
            squash = 0.92 + 0.14 * s
            flare = 0.06 * (1 - s)
        } else if t < 0.85 {
            squash = 1.06 - 0.06 * ((t - 0.50) / 0.35)
            flare = 0
        } else {
            let s = Ease.smooth((t - 0.85) / 0.15)
            squash = 1 - 0.10 * s
            flare = 0.12 * s
        }
        let lean: Float =
            if t < 0.10 {
                0
            } else if t < 0.50 {
                0.06 * sin(((t - 0.10) / 0.40) * .pi / 2)
            } else if t < 0.90 {
                0.06 * (1 - (t - 0.50) / 0.40) - 0.03 * ((t - 0.50) / 0.40)
            } else {
                -0.03 * (1 - (t - 0.90) / 0.10)
            }
        return Deform(squash: squash, flare: flare, lean: direction * lean)
    }

    /// The bump against something immovable (`puzzle_scene.c:2919-2940`,
    /// `:3293-3328`): out, hold, back, squishing along the push.
    static func bump(_ t: Float, direction: SIMD2<Float>, reach: Float) -> (offset: Float, deform: Deform) {
        let f: Float
        var deform = Deform(squishDirection: direction)
        if t < 0.30 {
            let s = Ease.smooth(t / 0.30)
            f = s
            deform.squish = 0.18 * s
            deform.lean = direction * 0.04 * s
            deform.squash = 1 - 0.04 * s
            deform.flare = 0.03 * s
        } else if t < 0.60 {
            let u = (t - 0.30) / 0.30
            f = 1 + 0.05 * sin(u * .pi)
            deform.squish = 0.18 + 0.03 * sin(2 * .pi * u)
            deform.lean = direction * 0.04
            deform.squash = 0.96
            deform.flare = 0.03
        } else {
            let s = Ease.smooth((t - 0.60) / 0.40)
            f = 1 - s
            deform.squish = 0.18 * (1 - s) - 0.05 * sin(.pi * s)
            deform.lean = direction * 0.04 * (1 - s)
            deform.squash = 0.96 + 0.04 * s
            deform.flare = 0.03 * (1 - s)
        }
        return (f * reach, deform)
    }

    /// The yaw that turns the Minotaur's face (local −z) toward `direction`.
    static func facing(_ direction: SIMD2<Float>) -> Float {
        atan2(-direction.x, -direction.y)
    }
}

/// Builds choreographies from rules results, with the SDL durations
/// (`SDL/src/engine/anim_queue.h:61-90`).
public enum Choreographer {
    public static let hopDuration = 0.15
    public static let minotaurStepDuration = 0.15
    public static let environmentPause = 0.10
    public static let spikeDuration = 0.25
    public static let plateDuration = 0.10
    public static let exitDuration = 0.15
    public static let gateDuration = 0.30
    public static let bumpDuration = 0.40
    public static let taffyDuration = 0.15
    /// How long a death plays before the turn counts as finished.
    public static let deathDisplay = 1.4
    /// Undo plays at twice the speed.
    public static let reverseSpeed = 2.0
    /// Normal hop peak (`0.3 × 0.3`: the SDL renderer scaled the arc twice).
    public static let hopArc: Float = 0.09
    public static let exitArc: Float = 0.3
    /// How far a blocked bump reaches before the wall stops it.
    public static let bumpReach: Float = 0.15

    // MARK: Facing

    /// The way the Minotaur faces after `records` (his last step), or south.
    public static func minotaurFacing(after records: ArraySlice<TurnRecord>, in stage: BoardStage) -> Float {
        for record in records.reversed() {
            let tiles = [Int(record.minotaurFrom), Int(record.minotaurAfterStep1), Int(record.minotaurAfterStep2)]
            for (a, b) in zip(tiles.dropLast().reversed(), tiles.dropFirst().reversed()) where a != b {
                return Choreography.facing(stage.direction(from: a, to: b))
            }
        }
        return 0
    }

    // MARK: Builders

    private static func base(theseus: Int, minotaur: Int, spike: Int, facing: Float, in stage: BoardStage) -> Choreography {
        Choreography(
            theseusStart: stage.position(theseus),
            theseusStartTile: theseus,
            minotaurStart: stage.position(minotaur),
            minotaurStartTile: minotaur,
            facingStart: facing,
            facingEnd: facing,
            spikeStart: spike,
        )
    }

    /// A state shown at rest.
    public static func still(_ state: GameState, facing: Float = 0, in stage: BoardStage) -> Choreography {
        var still = base(theseus: Int(state.theseus), minotaur: Int(state.minotaur), spike: Int(state.raisedSpike), facing: facing, in: stage)
        let status = stage.compiled.status(of: state)
        switch status {
        case .escaped:
            still.theseusStart = stage.geometry.outside(stage.level.exit)
            still.theseusStartTile = -1
            still.fate = .escaped

        case .petrified:
            still.theseusStartsStone = true
            still.fate = .petrified

        case .captured, .impaled, .fell: // .fell: placeholder until the game draws chasm falls
            still.theseusStartsHidden = true
            still.fate = status == .captured ? .captured : .impaled

        case .ongoing:
            break
        }
        return still
    }

    /// The level opening (not in the SDL build; it follows the design docs
    /// with SDL motion): the Minotaur drops in with a thud, then Theseus hops
    /// in through the entrance.
    public static func intro(in stage: BoardStage) -> Choreography {
        let state = stage.compiled.initialState
        let entrance = Int(state.theseus)
        let minotaur = Int(state.minotaur)
        var intro = base(theseus: entrance, minotaur: minotaur, spike: -1, facing: 0, in: stage)
        let landing = stage.position(minotaur)
        intro.minotaurStart = landing + SIMD3(0, 6, 0)
        intro.minotaurMotions = [.drop(start: 0, duration: 0.42, from: intro.minotaurStart, to: landing, tile: minotaur)]
        intro.events.append(TimelineEvent(time: 0.42, kind: .minotaurLanded(position: landing, isFinal: true, dust: true)))
        intro.events.append(TimelineEvent(time: 0.42, kind: .shake(duration: 0.15, amplitude: 0.03)))
        let outside = stage.geometry.outside(stage.level.entrance)
        intro.theseusStart = outside
        intro.theseusStartTile = -1
        intro.theseusMotions = [.hop(start: 0.6, duration: hopDuration, from: outside, to: stage.position(entrance), fromTile: -1, toTile: entrance, arc: hopArc, shadowLift: 0.3, deforms: true)]
        intro.events.append(TimelineEvent(time: 0.75, kind: .theseusLanded))
        intro.duration = 0.75
        return intro
    }

    /// Theseus nudging a wall: feedback for a blocked move (no turn passes).
    /// SDL only bumped immovable boxes; walls use the same motion, shorter.
    public static func bump(_ state: GameState, toward direction: Direction, facing: Float, in stage: BoardStage) -> Choreography {
        let tile = Int(state.theseus)
        var bump = base(theseus: tile, minotaur: Int(state.minotaur), spike: Int(state.raisedSpike), facing: facing, in: stage)
        bump.theseusMotions = [.bump(start: 0, duration: bumpDuration, at: stage.position(tile), direction: SIMD2(Float(direction.dx), Float(direction.dy)), reach: bumpReach)]
        bump.duration = bumpDuration
        return bump
    }

    /// One turn, forward: Theseus's move, the effects and environment
    /// phases, the Minotaur's steps, then any death, or the walk out.
    public static func turn(_ record: TurnRecord, facing: Float, isOptimal: Bool = false, in stage: BoardStage) -> Choreography {
        let from = Int(record.theseusFrom)
        let to = Int(record.theseusTo)
        let minotaurFrom = Int(record.minotaurFrom)
        var turn = base(theseus: from, minotaur: minotaurFrom, spike: Int(record.spikeBefore), facing: facing, in: stage)
        var clock = 0.0

        if record.status == .petrified {
            turn.theseusMotions = [.look(start: 0.05, stone: true)]
            turn.events.append(TimelineEvent(time: 0.05, kind: .shake(duration: 0.25, amplitude: 0.05)))
            turn.fate = .petrified
            turn.duration = 0.8
            return turn
        }

        let moveDirection = from != to ? stage.direction(from: from, to: to) : .zero
        if from != to {
            turn.theseusMotions.append(.hop(start: 0, duration: hopDuration, from: stage.position(from), to: stage.position(to), fromTile: from, toTile: to, arc: hopArc, shadowLift: 0.3, deforms: true))
            if record.status == .captured, to == minotaurFrom {
                // He hopped into the Minotaur: he bursts mid-hop.
                let deathTime = hopDuration / 2
                let origin = turn.pose(at: deathTime).theseus.translation
                turn.theseusMotions = [.hop(start: 0, duration: hopDuration, from: stage.position(from), to: stage.position(to), fromTile: from, toTile: from, arc: hopArc, shadowLift: 0.3, deforms: true)]
                turn.minotaurMotions.append(.recoil(start: deathTime))
                turn.deathSegment = .init(plan: plan(.walkInto, at: origin, move: moveDirection, away: moveDirection, record: record), start: deathTime)
                turn.events.append(TimelineEvent(time: deathTime, kind: .shake(duration: 0.25, amplitude: 0.05)))
                turn.fate = .captured
                turn.duration = deathTime + deathDisplay
                return turn
            }
            turn.events.append(TimelineEvent(time: hopDuration, kind: .theseusLanded))
            clock = hopDuration
        }

        // Effects: a weight plate pressed or released by Theseus.
        if from != to, stage.compiled.isPlate(from) || stage.compiled.isPlate(to) {
            clock += plateDuration
        }

        // Environment: last turn's spike drops, the one he left rises.
        let before = Int(record.spikeBefore)
        let after = Int(record.spikeAfter)
        var environment = false
        if before >= 0, before != after {
            turn.spikeChanges.append(.init(tile: before, raising: false, start: clock, duration: spikeDuration))
            clock += spikeDuration
            environment = true
        }
        if after >= 0, after != before {
            turn.spikeChanges.append(.init(tile: after, raising: true, start: clock, duration: spikeDuration))
            clock += spikeDuration
            environment = true
        }
        if !environment {
            clock += environmentPause
        }

        if record.status == .impaled {
            turn.theseusMotions.append(.taffy(start: clock, duration: taffyDuration))
            clock += taffyDuration
            turn.deathSegment = .init(plan: plan(.spike, at: stage.position(to), move: .zero, away: .zero, record: record), start: clock)
            turn.events.append(TimelineEvent(time: clock, kind: .shake(duration: 0.25, amplitude: 0.05)))
            turn.fate = .impaled
            turn.duration = clock + deathDisplay
            return turn
        }

        // The Minotaur's steps: only the ones he takes, back to back.
        let tiles = [minotaurFrom, Int(record.minotaurAfterStep1), Int(record.minotaurAfterStep2)]
        let steps = zip(tiles, tiles.dropFirst()).filter { $0.0 != $0.1 }
        for (index, step) in steps.enumerated() {
            let direction = stage.direction(from: step.0, to: step.1)
            turn.minotaurMotions.append(.roll(start: clock, duration: minotaurStepDuration, from: stage.position(step.0), fromTile: step.0, toTile: step.1, direction: direction, retractsHorns: index == 0))
            clock += minotaurStepDuration
            let isFinal = index == steps.count - 1
            turn.events.append(TimelineEvent(time: clock, kind: .minotaurLanded(position: stage.position(step.1), isFinal: isFinal, dust: true)))
            turn.events.append(TimelineEvent(time: clock, kind: .shake(duration: isFinal ? 0.15 : 0.10, amplitude: 0.03)))
            turn.facingEnd = Choreography.facing(direction)
            if record.status == .captured, step.1 == to {
                turn.deathSegment = .init(plan: plan(.squish, at: stage.position(to), move: moveDirection, away: direction, record: record), start: clock)
                turn.events.append(TimelineEvent(time: clock, kind: .shake(duration: 0.25, amplitude: 0.05)))
                turn.fate = .captured
                turn.duration = clock + deathDisplay
                return turn
            }
        }

        if record.status == .escaped {
            let outside = stage.geometry.outside(stage.level.exit)
            turn.theseusMotions.append(.hop(start: clock, duration: exitDuration, from: stage.position(to), to: outside, fromTile: to, toTile: -1, arc: exitArc, shadowLift: 1, deforms: false))
            clock += exitDuration
            turn.gate = (clock, gateDuration)
            clock += gateDuration
            turn.fate = .escaped
            turn.celebratesWithSpin = isOptimal
        }
        turn.duration = clock
        return turn
    }

    /// Undoing a turn: the SDL reverse playback (`anim_queue.c:520-958`).
    /// Phases run in reverse order at twice the speed with positions swapped,
    /// but the curves still run forward (Theseus squats at the tile he
    /// leaves). A death first rewinds its burst.
    public static func undo(_ record: TurnRecord, facingBefore: Float, in stage: BoardStage) -> Choreography {
        let from = Int(record.theseusFrom)
        let to = Int(record.theseusTo)
        let minotaurFrom = Int(record.minotaurFrom)
        let minotaurTo = Int(record.minotaurAfterStep2)
        let facingAfter = minotaurFacingAfter(record, before: facingBefore, in: stage)
        let theseusEnd = record.status == .escaped ? -1 : to
        var undo = base(theseus: max(theseusEnd, from), minotaur: minotaurTo, spike: Int(record.spikeAfter), facing: facingAfter, in: stage)
        undo.isReversed = true
        undo.facingEnd = facingBefore
        let speed = reverseSpeed
        var clock = 0.0

        switch record.status {
        case .captured, .impaled, .fell: // .fell: placeholder until the game draws chasm falls
            // Rebuild the forward burst to know where it settled.
            let forward = turn(record, facing: facingBefore, in: stage)
            if let death = forward.deathSegment {
                let simulation = DeathSimulation(plan: death.plan, level: stage.compiled)
                undo.deathSegment = .init(plan: death.plan, start: 0, rewindFrom: simulation.settleTime)
                undo.theseusStartsHidden = true
                clock = Double(DeathSimulation.rewindDuration)
            }

        case .petrified:
            undo.theseusStartsStone = true

        case .escaped:
            let outside = stage.geometry.outside(stage.level.exit)
            undo.theseusStart = outside
            undo.theseusStartTile = -1
            undo.theseusMotions.append(.hop(start: 0, duration: exitDuration / speed, from: outside, to: stage.position(to), fromTile: -1, toTile: to, arc: exitArc, shadowLift: 1, deforms: false))
            clock = exitDuration / speed

        case .ongoing:
            break
        }

        let walkedIntoMinotaur = record.status == .captured && to == minotaurFrom
        if !walkedIntoMinotaur, record.status != .petrified {
            // Minotaur steps, last first, rolling backward.
            let tiles = [minotaurFrom, Int(record.minotaurAfterStep1), Int(record.minotaurAfterStep2)]
            let steps = Array(zip(tiles, tiles.dropFirst()).filter { $0.0 != $0.1 }.reversed())
            for (index, step) in steps.enumerated() {
                let direction = stage.direction(from: step.1, to: step.0)
                undo.minotaurMotions.append(.roll(start: clock, duration: minotaurStepDuration / speed, from: stage.position(step.1), fromTile: step.1, toTile: step.0, direction: direction, retractsHorns: index == 0))
                clock += minotaurStepDuration / speed
                undo.events.append(TimelineEvent(time: clock, kind: .minotaurLanded(position: stage.position(step.0), isFinal: index == steps.count - 1, dust: false)))
            }

            // Environment, reversed: the spike that rose drops, the one that dropped rises.
            let before = Int(record.spikeBefore)
            let after = Int(record.spikeAfter)
            var environment = false
            if after >= 0, after != before {
                undo.spikeChanges.append(.init(tile: after, raising: false, start: clock, duration: spikeDuration / speed))
                clock += spikeDuration / speed
                environment = true
            }
            if before >= 0, before != after {
                undo.spikeChanges.append(.init(tile: before, raising: true, start: clock, duration: spikeDuration / speed))
                clock += spikeDuration / speed
                environment = true
            }
            if !environment {
                clock += environmentPause / speed
            }
            if from != to, stage.compiled.isPlate(from) || stage.compiled.isPlate(to) {
                clock += plateDuration / speed
            }
        }

        if from != to {
            // A walk-into death starts back from where he burst, mid-hop.
            let start = walkedIntoMinotaur ? simd_mix(stage.position(from), stage.position(to), SIMD3(repeating: Ease.outCubic(0.5))) + SIMD3(0, hopArc, 0) : stage.position(to)
            undo.theseusStart = start
            undo.theseusStartTile = walkedIntoMinotaur ? from : to
            undo.theseusMotions.append(.hop(start: clock, duration: hopDuration / speed, from: start, to: stage.position(from), fromTile: to, toTile: from, arc: hopArc, shadowLift: 0.3, deforms: true))
            clock += hopDuration / speed
            undo.events.append(TimelineEvent(time: clock, kind: .theseusLanded))
        }
        if record.status == .petrified {
            undo.theseusMotions = [.look(start: 0.2, stone: false)]
            clock = 0.25
        }
        undo.duration = clock
        return undo
    }

    private static func minotaurFacingAfter(_ record: TurnRecord, before: Float, in stage: BoardStage) -> Float {
        let tiles = [Int(record.minotaurFrom), Int(record.minotaurAfterStep1), Int(record.minotaurAfterStep2)]
        for (a, b) in zip(tiles.dropLast(), tiles.dropFirst()).reversed() where a != b {
            return Choreography.facing(stage.direction(from: a, to: b))
        }
        return before
    }

    private static func plan(_ kind: DeathKind, at origin: SIMD3<Float>, move: SIMD2<Float>, away: SIMD2<Float>, record: TurnRecord) -> DeathPlan {
        let seed = UInt32(record.theseusTo) &* 2_654_435_761 &+ UInt32(record.minotaurAfterStep2) &* 40503 &+ 17
        return DeathPlan(kind: kind, origin: SIMD3(origin.x, 0, origin.z), size: ActorSize.theseus, moveDirection: move, awayDirection: away, seed: seed)
    }
}
