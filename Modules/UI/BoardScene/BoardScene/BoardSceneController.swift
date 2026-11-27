//
//  BoardSceneController.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameRules
import LevelModel
import RealityKit
import simd
import UIKit

/// The RealityKit board: builds a level's entities under ``root`` and plays
/// ``Choreography`` timelines on them, one frame at a time.
///
/// Presentation only: it never decides anything about the game. The look
/// and motion follow the SDL prototype: a baked procedural board (wall
/// slabs, floor washes, lightmap shadows, half-Lambert light), deformable
/// actor cubes, blob shadows, dust, camera shake, wobbles and the voxel
/// death. Real-time effects (wobbles, dust, shake, the win celebration) run
/// on raw time and outlive the timeline that started them, as in SDL.
@MainActor
public final class BoardSceneController {
    /// Everything in the scene, camera included.
    public let root = Entity()
    /// Called with a cue's token when its choreography finishes.
    public var onFinished: ((Int) -> Void)?
    /// Playback rate (fast-forward when an input is buffered).
    public var speed: Double = 1
    /// The biome look.
    public var style = BoardStyle.stoneLabyrinth

    /// Camera pitch below the horizon (SDL default 65°).
    public var pitchDegrees: Float = 65 {
        didSet { frameCamera() }
    }

    /// How long the last board bake took (diagnostics).
    public private(set) static var lastBakeSeconds: Double = 0

    private let camera = Entity()
    private var backdrop = ModelEntity()
    private var board = Entity()
    private var stage: BoardStage?
    private var aspect: Float = 1
    private var isReady = false
    private var loadGeneration = 0

    // Actors and their shadows.
    private var theseus: ActorBody?
    private var minotaur: ActorBody?
    private var horns = Entity()
    private var theseusShadow = ModelEntity()
    private var minotaurShadow = ModelEntity()
    private var theseusShadowExtent: Float = 0.5
    private var minotaurShadowExtent: Float = 0.6

    // Moving board pieces.
    private var spikes: [Int: Entity] = [:]
    private var plates: [Int: Entity] = [:]
    private var linkedWalls: [(entity: Entity, tile: Int, bit: UInt8)] = []
    private var gate: Entity?
    private var plateLevels: [Int: Float] = [:]
    private var wallLevels: [Float] = []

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
        camera.components.set(OrthographicCameraComponent())
        root.addChild(camera)
        self.backdrop = ModelEntity(mesh: .generatePlane(width: 400, depth: 400), materials: [UnlitMaterial(color: UIColor(SceneLighting.background))])
        backdrop.position = SIMD3(0, -1, 0)
        root.addChild(backdrop)
    }

    /// The color behind the board: the SDL dark, or paper under watercolor.
    public func setBackdrop(_ color: SIMD3<Float>) {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: UIColor(color))
        backdrop.model?.materials = [material]
    }

    // MARK: Level

    /// Builds the scene for a level. The board is baked off the main thread;
    /// playback waits until it's ready.
    public func load(_ stage: BoardStage) {
        board.removeFromParent()
        board = Entity()
        board.isEnabled = false
        root.addChild(board)
        self.stage = stage
        isReady = false
        loadGeneration += 1
        current = nil
        pose = nil
        spikes = [:]
        plates = [:]
        linkedWalls = []
        plateLevels = [:]
        wallLevels = []
        gate = nil
        clearEffects()
        buildActors()
        frameCamera()

        let generation = loadGeneration
        let style = style
        Task {
            let started = Date()
            let bake = await Task.detached(priority: .userInitiated) {
                BoardBake.make(stage, style: style)
            }.value
            Self.lastBakeSeconds = Date().timeIntervalSince(started)
            guard generation == self.loadGeneration else {
                return
            }

            self.install(bake, stage: stage)
        }
    }

    /// Plays a choreography, replacing anything playing. Its token is passed
    /// to ``onFinished`` when it ends.
    public func play(_ choreography: Choreography, token: Int) {
        guard isReady else {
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
        apply(choreography.pose(at: 0), dt: 0, snap: pose == nil)
        if choreography.duration <= 0 {
            finishCurrent()
        }
    }

    /// The view's aspect ratio (width / height), for framing.
    public func setAspect(_ aspect: Float) {
        guard aspect.isFinite, aspect > 0, aspect != self.aspect else {
            return
        }

        self.aspect = aspect
        frameCamera()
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

    /// Advances playback and effects; call once per rendered frame.
    public func update(deltaTime rawDelta: Double) {
        guard isReady else {
            return
        }

        let deltaTime = rawDelta * Self.debugTimeScale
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
        } else if let pose {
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

    // MARK: Building

    private func buildActors() {
        let theseus = ActorBody(size: ActorSize.theseus, color: SIMD3(80, 168, 251) / 255)
        let minotaur = ActorBody(size: ActorSize.minotaur, color: SIMD3(239, 34, 34) / 255)
        board.addChild(theseus.entity)
        board.addChild(minotaur.entity)
        self.theseus = theseus
        self.minotaur = minotaur

        // Horns: white pyramids on the Minotaur's crown, toward his face
        // (grid −z, `actor_render.c:177-230`).
        var builder = AtlasBuilder()
        let size = ActorSize.minotaur
        for side in [-1, 1] as [Float] {
            let center = SIMD3(side * 0.24, size, -0.08)
            let corners = [center + SIMD3(-0.08, 0, -0.07), center + SIMD3(0.08, 0, -0.07), center + SIMD3(0.08, 0, 0.07), center + SIMD3(-0.08, 0, 0.07)]
            let apex = center + SIMD3(0, 0.25, 0)
            for i in 0 ..< 4 {
                let a = corners[i]
                let b = corners[(i + 1) % 4]
                let mid = (a + b) / 2
                let outward = simd_normalize(SIMD3(mid.x - center.x, 0, mid.z - center.z))
                let normal = simd_normalize(outward * 0.25 + SIMD3(0, simd_length(SIMD2(mid.x - center.x, mid.z - center.z)), 0))
                builder.addTriangle(a, b, apex, normal: normal, color: SceneLighting.shade(.one, normal: normal))
            }
        }
        horns = TextureFactory.entity(builder.bake(maxWidth: 64)) ?? Entity()
        minotaur.entity.addChild(horns)

        let (theseusTexture, theseusExtent) = SoftTextures.blobShadow(size: ActorSize.theseus, shadow: style.actorShadow)
        let (minotaurTexture, minotaurExtent) = SoftTextures.blobShadow(size: ActorSize.minotaur, shadow: style.actorShadow)
        theseusShadowExtent = theseusExtent
        minotaurShadowExtent = minotaurExtent
        theseusShadow = ModelEntity(mesh: .generatePlane(width: 2, depth: 2), materials: [TextureFactory.material(theseusTexture, transparent: true)])
        minotaurShadow = ModelEntity(mesh: .generatePlane(width: 2, depth: 2), materials: [TextureFactory.material(minotaurTexture, transparent: true)])
        board.addChild(theseusShadow)
        board.addChild(minotaurShadow)
    }

    private func install(_ bake: BoardBake, stage: BoardStage) {
        if let entity = TextureFactory.entity(bake.board) {
            board.addChild(entity)
        }
        for wall in bake.linkedWalls {
            guard let model = TextureFactory.entity(wall.mesh) else {
                continue
            }

            let pivot = Entity()
            pivot.position = wall.pivot
            pivot.addChild(model)
            board.addChild(pivot)
            linkedWalls.append((pivot, wall.tile, wall.bit))
        }
        wallLevels = linkedWalls.map { _ in 1 }

        if let spikeModel = TextureFactory.entity(bake.spike) {
            for tile in stage.level.features.tiles(with: .spikes) {
                let entity = spikeModel.clone(recursive: true)
                entity.position = BoardGeometry.world(stage.geometry.center(tile))
                board.addChild(entity)
                spikes[stage.compiled.tileIndex(tile)] = entity
            }
        }
        if let plateModel = TextureFactory.entity(bake.plate) {
            for tile in stage.level.features.plates {
                let entity = plateModel.clone(recursive: true)
                entity.position = BoardGeometry.world(stage.geometry.center(tile))
                board.addChild(entity)
                let index = stage.compiled.tileIndex(tile)
                plates[index] = entity
                plateLevels[index] = 0
            }
        }
        if let gateModel = TextureFactory.entity(bake.gate) {
            let pivot = Entity()
            pivot.position = bake.gatePivot
            pivot.addChild(gateModel)
            pivot.isEnabled = false
            board.addChild(pivot)
            gate = pivot
        }

        board.isEnabled = true
        isReady = true
        if let pending {
            self.pending = nil
            start(pending.choreography, token: pending.token)
        }
    }

    // MARK: Camera

    private func frameCamera() {
        guard let stage else {
            return
        }

        let columns = Float(stage.geometry.width)
        let rows = Float(stage.geometry.height)
        // SDL framing: half-height 0.7 × the larger side, widened to fit.
        let halfHeight = max(max(columns, rows) * 0.7, (columns / 2 + 1.1) / aspect)
        var component = OrthographicCameraComponent()
        component.scaleDirection = .vertical
        component.scale = halfHeight
        component.near = 0.1
        component.far = 100
        camera.components.set(component)
        placeCamera(offset: .zero)
    }

    private func placeCamera(offset: SIMD2<Float>) {
        guard let stage else {
            return
        }

        let pitch = pitchDegrees * .pi / 180
        let target = BoardGeometry.world(stage.geometry.boardCenter + SIMD3(offset.x, 0, offset.y))
        let eye = target + SIMD3(0, sin(pitch), cos(pitch)) * 40
        camera.look(at: target, from: eye, relativeTo: nil)
    }

    // MARK: Posing

    private func apply(_ pose: BoardPose, dt: Float, snap: Bool) {
        self.pose = pose
        guard let stage, let theseus, let minotaur else {
            return
        }

        // Theseus: the timeline's deformation, else his landing wobble, or
        // the victory hops once he's out.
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
        minotaur.update(minotaurPose)
        horns.scale = SIMD3(1, max(hornScale, 0.001), 1)
        horns.isEnabled = hornScale > 0.001

        place(theseusShadow, pose: theseusPose, extent: theseusShadowExtent)
        place(minotaurShadow, pose: minotaurPose, extent: minotaurShadowExtent)

        for (index, entity) in spikes {
            let height = pose.spikeHeights[index] ?? 0
            entity.position.y = -(1 - height) * (BoardBake.spikeTop + 0.02)
        }

        let rate = snap ? 1 : min(1, dt * 22)
        for (index, plate) in plates {
            let pressed: Float = pose.theseusTile == index || pose.minotaurTile == index ? 1 : 0
            let level = (plateLevels[index] ?? 0) + (pressed - (plateLevels[index] ?? 0)) * rate
            plateLevels[index] = level
            plate.position.y = -0.02 * level
        }
        if !linkedWalls.isEmpty {
            // Off the board an actor stands on no plate: ask with the other
            // actor's tile for both.
            let t = pose.theseusTile >= 0 ? pose.theseusTile : pose.minotaurTile
            let m = pose.minotaurTile >= 0 ? pose.minotaurTile : t
            for (i, wall) in linkedWalls.enumerated() {
                let closed = t >= 0 && m >= 0 ? stage.compiled.wallMask(wall.tile, theseus: t, minotaur: m) & wall.bit != 0 : stage.compiled.wallMasks[wall.tile] & wall.bit != 0
                wallLevels[i] += ((closed ? 1 : 0) - wallLevels[i]) * rate
                wall.entity.scale = SIMD3(1, max(0.04, wallLevels[i]), 1)
            }
        }

        if let gate {
            gate.isEnabled = pose.gateProgress > 0.001
            gate.scale = SIMD3(1, max(pose.gateProgress, 0.001), 1)
        }

        updateDeath(pose, stage: stage)
    }

    private func place(_ shadow: ModelEntity, pose: ActorPose, extent: Float) {
        shadow.isEnabled = pose.isVisible && pose.shadowScale > 0.01
        let offset = style.actorShadow.offset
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
                SceneLighting.shade(color, normal: n)
            }
            let template = TextureFactory.entity(builder.bake(maxWidth: 64)) ?? ModelEntity()
            let voxels = (0 ..< simulation.frames[0].count).map { _ in template.clone(recursive: true) }
            voxels.forEach { board.addChild($0) }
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

        // Camera shake (`puzzle_scene.c:4253-4271`).
        if let active = shake {
            let elapsed = active.elapsed + dt
            if elapsed >= active.duration {
                shake = nil
                placeCamera(offset: .zero)
            } else {
                shake = (elapsed, active.duration, active.amplitude)
                let amplitude = active.amplitude * exp(-elapsed * 8)
                placeCamera(offset: SIMD2(amplitude * sin(elapsed * 18), amplitude * sin(elapsed * 22)))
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
            board.addChild(entity)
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

extension UIColor {
    convenience init(_ rgb: SIMD3<Float>) {
        self.init(red: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: 1)
    }
}
