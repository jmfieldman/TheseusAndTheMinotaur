//
//  LevelLayer.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameRules
import LevelModel
import RealityKit
import simd
import UIKit
import VoxelBoard

/// One level's live layer in a RealityKit scene: its moving pieces (spikes,
/// plates, plate bars, the entrance portcullis), optionally its static board,
/// the voxel actors, and the effects, playing ``Choreography`` timelines one
/// frame at a time. It has no camera: a host places ``root`` in its scene
/// (the level screen at the origin, a biome map at the level's spot) and
/// applies ``shakeOffset`` to its own camera.
///
/// Space under ``root`` is board world space: one unit per tile, the floor
/// at y = 0, x east from the board's west edge, z south with the board's
/// south edge at z = 0 (``BoardGeometry/world(_:)``).
///
/// Presentation only: it never decides anything about the game. The motion
/// is the SDL prototype's: deformable actors, blob shadows, dust, camera
/// shake, wobbles and the voxel death. Real-time effects run on raw time and
/// outlive the timeline that started them, as in SDL.
@MainActor
public final class LevelLayer {
    public let root = Entity()
    /// Called with a cue's token when its choreography finishes.
    public var onFinished: ((Int) -> Void)?
    /// Playback rate (fast-forward when an input is buffered).
    public var speed: Double = 1
    /// The camera shake right now, tiles (x east, y north), for the host.
    public private(set) var shakeOffset: SIMD2<Float> = .zero

    public private(set) var stage: BoardStage?
    /// Whether the actors are in the scene (a level being played).
    public private(set) var hasActors = false
    private var isReady = false
    private var content = Entity()

    // Actors and their shadows.
    private var theseus: VoxelActorBody?
    private var minotaur: VoxelActorBody?
    private let blobShadow = BlobShadow()
    private var theseusShadow = ModelEntity()
    private var minotaurShadow = ModelEntity()
    private var theseusShadowExtent: Float = 0.5
    private var minotaurShadowExtent: Float = 0.6
    private var atmosphere: Atmosphere?

    // Moving board pieces.
    private var spikes: [Int: Entity] = [:]
    private var plates: [Int: Entity] = [:]
    private var linkedWalls: [(entity: Entity, tile: Int, bit: UInt8)] = []
    private var entranceGate: Entity?
    private var entranceGateLevel: Float = 0
    private var plateLevels: [Int: Float] = [:]
    private var wallLevels: [Float] = []
    private var ambient: [any AmbientAnimator] = []
    private var ambientTime: Double = 0

    // Playback.
    private var current: (token: Int, choreography: Choreography)?
    private var pending: (token: Int, choreography: Choreography)?
    private var time: Double = 0
    private var pose: BoardPose?
    private var lastChoreography: Choreography?

    // Real-time effects.
    private var theseusWobble: Float?
    private var minotaurWobble: Float?
    private var regrowHorns = false
    private var lastHornScale: Float = 1
    private var shake: (elapsed: Float, duration: Float, amplitude: Float)?
    private var celebration: Float?
    private var dust: [DustParticle] = []
    private var dustTexture: TextureResource?
    private var dustMesh: MeshResource?
    private var death: (plan: DeathPlan, simulation: DeathSimulation, voxels: [ModelEntity])?

    public init() {
        root.addChild(content)
    }

    /// Debug slow motion for inspecting animation (SDL had it on the P key):
    /// launch with `THESEUS_TIME_SCALE=0.1`.
    static let debugTimeScale: Double = {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["THESEUS_TIME_SCALE"], let scale = Double(value), scale > 0 {
            return scale
        }
        #endif
        return 1
    }()

    /// The most one frame advances the animation clock, seconds: a stalled
    /// frame slows an animation down rather than skipping it to the end.
    static let maximumStep = 1.0 / 30

    // MARK: Building

    /// Builds the layer from a prepared board (its static mesh if
    /// `includeStatic`, its pieces and effects), posed at rest, without
    /// actors.
    func install(_ prepared: PreparedBoard, stage: BoardStage, includeStatic: Bool) {
        reset()
        self.stage = stage
        let voxels = prepared.board
        atmosphere = voxels.atmosphere
        let scale = 1 / Float(VoxelScale.tile)
        // Voxel space to board world: x east, y up from the floor, z south.
        let voxelRoot = Entity()
        voxelRoot.scale = SIMD3(repeating: scale)
        voxelRoot.position = SIMD3(
            -Float(voxels.boardOrigin.x) * scale,
            -Float(VoxelScale.floorY) * scale,
            -Float(voxels.boardOrigin.y) * scale - Float(voxels.height),
        )
        content.addChild(voxelRoot)
        if includeStatic, let entity = VoxelRender.entity(prepared.mesh) {
            voxelRoot.addChild(entity)
        }

        var piecePivots: [Int: Entity] = [:]
        for (index, piece) in voxels.pieces.enumerated() {
            let pivot = Entity()
            pivot.position = piece.pivot
            pivot.components.set(PieceRest(y: piece.pivot.y))
            if let model = VoxelRender.entity(prepared.pieceMeshes[index]) {
                model.position = -piece.pivot
                pivot.addChild(model)
            }
            voxelRoot.addChild(pivot)
            piecePivots[index] = pivot
            switch piece.role {
            case let .spikes(tile):
                spikes[stage.compiled.tileIndex(tile)] = pivot

            case let .plate(tile):
                let tileIndex = stage.compiled.tileIndex(tile)
                plates[tileIndex] = pivot
                plateLevels[tileIndex] = 0

            case let .linkedEdge(edge):
                linkedWalls.append((pivot, stage.compiled.tileIndex(edge.tile), edge.side.bit))

            case .entranceGate:
                entranceGate = pivot
                pivot.isEnabled = false

            case .ambient:
                break
            }
        }
        wallLevels = linkedWalls.map { _ in 1 }
        for effect in voxels.effects {
            if let animator = AmbientAnimatorRegistry.make(effect, pivot: effect.piece.flatMap { piecePivots[$0] }, layer: voxelRoot) {
                ambient.append(animator)
            }
        }
        isReady = true
        showRest()
    }

    /// Clears everything (pieces, actors, playback, effects).
    func reset() {
        content.removeFromParent()
        content = Entity()
        root.addChild(content)
        stage = nil
        isReady = false
        hasActors = false
        current = nil
        pending = nil
        pose = nil
        spikes = [:]
        plates = [:]
        linkedWalls = []
        plateLevels = [:]
        wallLevels = []
        entranceGate = nil
        entranceGateLevel = 0
        theseus = nil
        minotaur = nil
        ambient = []
        ambientTime = 0
        clearEffects()
    }

    /// Adds the actors (the level is being played).
    public func addActors() {
        guard !hasActors, let atmosphere else {
            return
        }

        let lighting = VoxelLighting(atmosphere: atmosphere, lights: [])
        let theseus = VoxelActorBody(body: VoxelActors.theseus(), lighting: lighting)
        // The face and horns shrink toward the body as he rolls, then regrow.
        let minotaur = VoxelActorBody(body: VoxelActors.minotaur(), attachments: [
            (VoxelActors.minotaurFace(), SIMD3(6, 5, 12)),
            (VoxelActors.minotaurHorns(), SIMD3(6, 12, 6)),
        ], lighting: lighting)
        content.addChild(theseus.entity)
        content.addChild(minotaur.entity)
        self.theseus = theseus
        self.minotaur = minotaur

        let (theseusTexture, theseusExtent) = SoftTextures.blobShadow(size: ActorSize.theseus, shadow: blobShadow)
        let (minotaurTexture, minotaurExtent) = SoftTextures.blobShadow(size: ActorSize.minotaur, shadow: blobShadow)
        theseusShadowExtent = theseusExtent
        minotaurShadowExtent = minotaurExtent
        theseusShadow = ModelEntity(mesh: .generatePlane(width: 2, depth: 2), materials: [TextureFactory.material(theseusTexture, transparent: true)])
        minotaurShadow = ModelEntity(mesh: .generatePlane(width: 2, depth: 2), materials: [TextureFactory.material(minotaurTexture, transparent: true)])
        content.addChild(theseusShadow)
        content.addChild(minotaurShadow)
        hasActors = true
        if let pending {
            self.pending = nil
            start(pending.choreography, token: pending.token)
        }
    }

    /// Takes the actors away and poses the pieces at rest (the level was
    /// left; it's part of the map again).
    public func removeActors() {
        guard hasActors else {
            return
        }

        theseus?.entity.removeFromParent()
        minotaur?.entity.removeFromParent()
        theseusShadow.removeFromParent()
        minotaurShadow.removeFromParent()
        theseus = nil
        minotaur = nil
        hasActors = false
        current = nil
        pending = nil
        lastChoreography = nil
        clearEffects()
        showRest()
    }

    /// The pieces as the level starts, with nobody on the board: spikes
    /// down, plates up, plate doors at rest, the portcullis open.
    func showRest() {
        guard let stage else {
            return
        }

        var rest = Choreographer.still(stage.compiled.initialState, in: stage).pose(at: 0)
        rest.theseusTile = -1
        rest.minotaurTile = -1
        apply(rest, dt: 0, snap: true)
    }

    // MARK: Playback

    /// Plays a choreography, replacing anything playing. Its token is passed
    /// to ``onFinished`` when it ends.
    public func play(_ choreography: Choreography, token: Int) {
        guard isReady, hasActors else {
            pending = (token, choreography)
            return
        }

        start(choreography, token: token)
    }

    private func start(_ choreography: Choreography, token: Int) {
        current = (token, choreography)
        lastChoreography = choreography
        celebration = nil
        time = 0
        apply(choreography.pose(at: 0), dt: 0, snap: pose == nil || !hasActors)
        if choreography.duration <= 0 {
            finishCurrent()
        }
    }

    /// Advances playback and effects; call once per rendered frame.
    public func update(deltaTime rawDelta: Double) {
        guard isReady else {
            return
        }

        let deltaTime = min(rawDelta, Self.maximumStep) * Self.debugTimeScale
        let dt = Float(deltaTime)
        if let current {
            let previous = time
            time += deltaTime * speed
            for event in current.choreography.events where event.time > previous || (previous == 0 && event.time == 0) {
                if event.time <= time {
                    fire(event, reversed: current.choreography.isReversed)
                }
            }
            apply(current.choreography.pose(at: min(time, current.choreography.duration)), dt: dt, snap: false)
            if time >= current.choreography.duration {
                finishCurrent()
            }
        } else if hasActors, let pose {
            apply(pose, dt: dt, snap: false)
        }
        updateEffects(dt)
    }

    private func finishCurrent() {
        guard let current else {
            return
        }

        self.current = nil
        if current.choreography.fate == .escaped, !current.choreography.isReversed {
            celebration = 0
        }
        onFinished?(current.token)
    }

    // MARK: Posing

    private func apply(_ pose: BoardPose, dt: Float, snap: Bool) {
        self.pose = pose
        guard let stage else {
            return
        }

        if let theseus, let minotaur {
            // Theseus: the timeline's deformation, else his landing wobble,
            // or the victory hops once he's out.
            var theseusPose = pose.theseus
            if let celebration, current == nil {
                theseusPose = celebrate(theseusPose, time: celebration)
            } else if theseusPose.deform == .identity, let wobble = theseusWobble {
                theseusPose.deform = .theseusWobble(wobble)
            }
            theseus.update(theseusPose)

            var minotaurPose = pose.minotaur
            var hornScale = pose.hornScale
            if minotaurPose.deform == .identity, let wobble = minotaurWobble {
                minotaurPose.deform = .minotaurWobble(wobble)
                if regrowHorns {
                    hornScale = min(hornScale, Ease.outQuad(min(wobble / 0.08, 1)))
                }
            }
            if hornScale < 0.5 {
                regrowHorns = true
            }
            lastHornScale = hornScale
            minotaur.update(minotaurPose, attachmentScale: hornScale)

            place(theseusShadow, pose: theseusPose, extent: theseusShadowExtent)
            place(minotaurShadow, pose: minotaurPose, extent: minotaurShadowExtent)
        }

        // Piece offsets are in voxels (the pieces live under the voxel root).
        for (index, entity) in spikes {
            let height = pose.spikeHeights[index] ?? 0
            entity.position.y = baseY(entity) - (1 - height) * 4.5
        }

        let rate = snap ? 1 : min(1, dt * 22)
        for (index, plate) in plates {
            let pressed: Float = pose.theseusTile == index || pose.minotaurTile == index ? 1 : 0
            let level = (plateLevels[index] ?? 0) + (pressed - (plateLevels[index] ?? 0)) * rate
            plateLevels[index] = level
            plate.position.y = baseY(plate) - level
        }
        if !linkedWalls.isEmpty {
            // Off the board an actor stands on no plate: ask with the other
            // actor's tile for both.
            let t = pose.theseusTile >= 0 ? pose.theseusTile : pose.minotaurTile
            let m = pose.minotaurTile >= 0 ? pose.minotaurTile : t
            for (i, wall) in linkedWalls.enumerated() {
                let closed = t >= 0 && m >= 0 ? stage.compiled.wallMask(wall.tile, theseus: t, minotaur: m) & wall.bit != 0 : stage.compiled.wallMasks[wall.tile] & wall.bit != 0
                let target: Float = closed ? 1 : 0
                wallLevels[i] += (target - wallLevels[i]) * rate
                let sink = Float(VoxelScale.wallHeight) + 0.3
                wall.entity.position.y = baseY(wall.entity) - (1 - wallLevels[i]) * sink
            }
        }

        // The entrance portcullis rises out of its slots once Theseus is in.
        if let entranceGate {
            let target: Float = pose.theseusTile >= 0 ? 1 : 0
            entranceGateLevel = snap ? target : entranceGateLevel + (target - entranceGateLevel) * min(1, dt * 9)
            entranceGate.isEnabled = entranceGateLevel > 0.01
            entranceGate.position.y = baseY(entranceGate) - (1 - entranceGateLevel) * Float(VoxelScale.portcullisHeight + 3)
        }

        if hasActors {
            updateDeath(pose, stage: stage)
        }
    }

    /// A piece's rest height: the pivot's y when it was installed.
    private func baseY(_ entity: Entity) -> Float {
        entity.components[PieceRest.self]?.y ?? entity.position.y
    }

    private func place(_ shadow: ModelEntity, pose: ActorPose, extent: Float) {
        shadow.isEnabled = pose.isVisible && pose.shadowScale > 0.01
        let offset = blobShadow.offset
        shadow.position = BoardGeometry.world(SIMD3(pose.shadowCenter.x + offset.x, 0.01, pose.shadowCenter.y + offset.y))
        shadow.scale = SIMD3(repeating: extent * pose.shadowScale)
    }

    // MARK: Death

    private func updateDeath(_ pose: BoardPose, stage: BoardStage) {
        guard let plan = pose.death else {
            death?.voxels.forEach { $0.isEnabled = false }
            return
        }

        if death?.plan != plan {
            death?.voxels.forEach { $0.removeFromParent() }
            let simulation = DeathSimulation(plan: plan, level: stage.compiled)
            var builder = AtlasBuilder()
            let color = SIMD3<Float>(80, 168, 251) / 255
            let s = simulation.voxelSize
            builder.addBox(min: SIMD3(repeating: -s / 2), size: SIMD3(repeating: s), texelsPerUnit: 4) { _, n, _ in
                color * (n.y > 0.5 ? 1 : n.y < -0.5 ? 0.55 : 0.78)
            }
            let template = TextureFactory.entity(builder.bake(maxWidth: 64)) ?? ModelEntity()
            let voxels = (0 ..< simulation.frames[0].count).map { _ in template.clone(recursive: true) }
            voxels.forEach { content.addChild($0) }
            death = (plan, simulation, voxels)
        }
        guard let death else {
            return
        }

        let states = death.simulation.voxels(at: pose.deathTime)
        for (entity, voxel) in zip(death.voxels, states) {
            entity.isEnabled = true
            entity.position = BoardGeometry.world(voxel.position)
            entity.orientation = BoardGeometry.world(voxel.orientation)
        }
    }

    // MARK: Effects

    private func fire(_ event: TimelineEvent, reversed: Bool) {
        switch event.kind {
        case .theseusLanded:
            theseusWobble = 0

        case let .minotaurLanded(position, isFinal, hasDust):
            if isFinal {
                minotaurWobble = 0
                regrowHorns = lastHornScale < 0.5
            }
            if hasDust, !reversed {
                spawnDust(at: position)
            }

        case let .shake(duration, amplitude):
            if !reversed {
                shake = (0, duration, amplitude)
            }
        }
    }

    private func updateEffects(_ dt: Float) {
        if let wobble = theseusWobble {
            theseusWobble = wobble + dt < Deform.theseusWobbleDuration ? wobble + dt : nil
        }
        if let wobble = minotaurWobble {
            minotaurWobble = wobble + dt < Deform.minotaurWobbleDuration ? wobble + dt : nil
            if minotaurWobble == nil {
                regrowHorns = false
            }
        }
        if let celebration {
            self.celebration = celebration + dt
        }
        ambientTime += Double(dt)
        for animator in ambient {
            animator.update(time: ambientTime)
        }

        // Camera shake (`puzzle_scene.c:4253-4271`).
        if let active = shake {
            let elapsed = active.elapsed + dt
            if elapsed >= active.duration {
                shake = nil
                shakeOffset = .zero
            } else {
                shake = (elapsed, active.duration, active.amplitude)
                let amplitude = active.amplitude * exp(-elapsed * 8)
                shakeOffset = SIMD2(amplitude * sin(elapsed * 18), amplitude * sin(elapsed * 22))
            }
        }

        // Dust (`dust_puff.c:275-331`).
        dust.removeAll { particle in
            particle.age += dt
            guard particle.age < particle.life else {
                particle.entity.removeFromParent()
                return true
            }

            particle.position += particle.velocity * dt
            particle.velocity.x *= exp(-14 * dt)
            particle.velocity.z *= exp(-14 * dt)
            particle.velocity.y *= exp(-8 * dt)
            particle.rotation += particle.spin * dt
            let t = particle.age / particle.life
            var opacity: Float = t > 0.3 ? 1 - (t - 0.3) / 0.7 : 1
            if t < 0.1 {
                opacity *= t / 0.1
            }
            let half = (0.06 + (0.22 - 0.06) * t) * particle.variation
            particle.entity.position = BoardGeometry.world(particle.position)
            particle.entity.scale = SIMD3(repeating: half * 2)
            particle.entity.components.set(OpacityComponent(opacity: opacity))
            if let child = particle.entity.children.first {
                child.orientation = simd_quatf(angle: particle.rotation, axis: [0, 0, 1])
            }
            return false
        }
    }

    private func spawnDust(at position: SIMD3<Float>) {
        if dustTexture == nil {
            dustTexture = SoftTextures.dust()
            dustMesh = .generatePlane(width: 1, height: 1)
        }
        guard let dustMesh else {
            return
        }

        var random = SimRandom(seed: UInt32(truncatingIfNeeded: Int(position.x * 97 + position.z * 131) &+ dust.count &* 7919 &+ 1))
        for _ in 0 ..< 8 {
            let angle = random.float() * 2 * .pi
            let radius = 0.15 * random.range(0.5, 1)
            let direction = SIMD3(cos(angle), 0, sin(angle))
            let entity = Entity()
            entity.components.set(BillboardComponent())
            let quad = ModelEntity(mesh: dustMesh, materials: [TextureFactory.material(dustTexture, transparent: true)])
            entity.addChild(quad)
            content.addChild(entity)
            let particle = DustParticle(
                entity: entity,
                position: position + direction * radius + SIMD3(0, 0.02, 0),
                velocity: direction * 2.5 * random.range(0.7, 1.3) + SIMD3(0, 0.8 * random.range(0.6, 1.4), 0),
                life: random.range(0.35, 0.55),
                variation: random.range(0.8, 1.2),
                rotation: random.float() * 2 * .pi,
                spin: random.range(1.5, 4) * (random.float() < 0.5 ? -1 : 1),
            )
            dust.append(particle)
        }
    }

    private func clearEffects() {
        dust.forEach { $0.entity.removeFromParent() }
        dust = []
        theseusWobble = nil
        minotaurWobble = nil
        shake = nil
        shakeOffset = .zero
        celebration = nil
        death?.voxels.forEach { $0.removeFromParent() }
        death = nil
    }

    /// The looping victory hop (`puzzle_scene.c:2897-2908`, `:3211-3260`):
    /// 0.70 s jumps with 0.35 s rests, a half spin when the win was optimal.
    private func celebrate(_ base: ActorPose, time: Float) -> ActorPose {
        var pose = base
        let cycle: Float = 0.70 + 0.35
        let phase = time.truncatingRemainder(dividingBy: cycle)
        guard phase < 0.70 else {
            return pose
        }

        let ct = phase / 0.70
        if ct >= 0.15, ct <= 0.80 {
            let u = (ct - 0.15) / 0.65
            pose.translation.y = 0.3 * Ease.parabolicArc(u)
            pose.shadowScale = 1 - Ease.parabolicArc(u) * 0.5
        }
        func ramp(_ a: Float, _ b: Float, _ from: Float, _ to: Float) -> Float {
            from + (to - from) * Ease.smooth((ct - a) / (b - a))
        }
        let squash: Float
        let flare: Float
        switch ct {
        case ..<0.15: squash = ramp(0, 0.15, 1, 0.82)
            flare = ramp(0, 0.15, 0, 0.12)

        case ..<0.35: squash = ramp(0.15, 0.35, 0.82, 1.12)
            flare = ramp(0.15, 0.35, 0.12, 0)

        case ..<0.65: squash = ramp(0.35, 0.65, 1.12, 1.0)
            flare = 0

        case ..<0.80: squash = ramp(0.65, 0.80, 1.0, 1.08)
            flare = 0

        case ..<0.90: squash = ramp(0.80, 0.90, 1.08, 0.88)
            flare = ramp(0.80, 0.90, 0, 0.10)

        default: squash = ramp(0.90, 1.0, 0.88, 1.0)
            flare = ramp(0.90, 1.0, 0.10, 0)
        }
        pose.deform = Deform(squash: squash, flare: flare)
        if lastChoreography?.celebratesWithSpin == true {
            pose.rotation = simd_quatf(angle: Ease.smooth((ct - 0.25) / 0.5) * .pi, axis: [0, 1, 0])
        }
        return pose
    }
}

/// One dust puff particle (`SDL/src/render/dust_puff.c`).
private final class DustParticle {
    let entity: Entity
    var position: SIMD3<Float>
    var velocity: SIMD3<Float>
    let life: Float
    var age: Float = 0
    let variation: Float
    var rotation: Float
    let spin: Float

    init(entity: Entity, position: SIMD3<Float>, velocity: SIMD3<Float>, life: Float, variation: Float, rotation: Float, spin: Float) {
        self.entity = entity
        self.position = position
        self.velocity = velocity
        self.life = life
        self.variation = variation
        self.rotation = rotation
        self.spin = spin
    }
}

/// A piece's rest height under the voxel root.
private struct PieceRest: Component {
    var y: Float
}

/// A level's voxel board with its meshes, prepared off the main thread.
struct PreparedBoard: Sendable {
    let board: VoxelBoard
    let mesh: VoxelMesh
    let pieceMeshes: [VoxelMesh]

    /// `blend`: the light of the zone below across a climb band (z in
    /// voxels, as the board's volume).
    init(_ board: VoxelBoard, blend: (atmosphere: Atmosphere, z: Range<Float>)? = nil) {
        self.board = board
        let mesher = VoxelMesher(
            lighting: VoxelLighting(atmosphere: board.atmosphere, lights: board.lights),
            occluder: board.volume,
            blend: blend.map { VoxelMesher.Blend(lighting: VoxelLighting(atmosphere: $0.atmosphere, lights: []), z0: $0.z.lowerBound, z1: $0.z.upperBound) },
        )
        self.mesh = mesher.mesh(board.volume)
        self.pieceMeshes = board.pieces.map { mesher.mesh($0.volume) }
    }
}

/// Where the level screen's camera looks for a board: the half width in
/// view and the floor point at the middle of the screen. Shared by the level
/// screen and the biome map, so the map at play zoom is exactly the level
/// screen.
public extension BoardFraming {
    /// - Parameters:
    ///   - aspect: view width / height.
    ///   - top, bottom: shares of the view's height covered by the HUD and
    ///     the controls.
    static func play(width: Int, height: Int, aspect: Double, top: Double, bottom: Double) -> BoardFraming {
        let pitch = VoxelFraming.pitchDegrees * .pi / 180
        // Fit the width with room beside the board; on a tall board, fit the
        // board into the band between the HUD and the controls instead. On a
        // landscape TV the board takes at most `landscapeBand` of the height.
        let free = max(0.3, 1 - top - bottom)
        let band = aspect > 1 ? min(free, VoxelFraming.landscapeBand) : free
        let boardTall = Double(height) * sin(pitch) + 0.3
        var halfHeight = VoxelFraming.viewWidth(width: width, height: height, aspect: 1 / aspect, band: band) / aspect / 2
        halfHeight = max(halfHeight, (boardTall + 0.4) / (2 * band))
        // Center the board in that band: look further south so the board
        // rises on screen.
        let centerFromTop = top + free / 2
        let lift = (0.5 - centerFromTop) * 2 * halfHeight / sin(pitch)
        return BoardFraming(x: Double(width) / 2, z: Double(height) / 2 + lift, halfWidth: halfHeight * aspect)
    }
}
