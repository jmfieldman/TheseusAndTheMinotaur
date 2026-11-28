//
//  BoardSceneController.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameRules
import LevelModel
import os
import RealityKit
import simd
import UIKit
import VoxelBoard

/// The RealityKit board: builds a level's entities under ``root`` and plays
/// ``Choreography`` timelines on them, one frame at a time.
///
/// Presentation only: it never decides anything about the game. The look
/// is the voxel study (`docs/design/voxel-art-study.md`): the level's
/// ``VoxelBoard`` meshed with baked light, its moving pieces (spikes,
/// plates, plate bars, the entrance portcullis), ambient motion, and voxel
/// actors. The motion is the SDL prototype's: deformable actors, blob
/// shadows, dust, camera shake, wobbles and the voxel death. Real-time
/// effects (wobbles, dust, shake, the win celebration, ambient motion) run
/// on raw time and outlive the timeline that started them, as in SDL.
@MainActor
public final class BoardSceneController {
    /// Everything in the scene, camera included.
    public let root = Entity()
    /// Called with a cue's token when its choreography finishes.
    public var onFinished: ((Int) -> Void)?
    /// Playback rate (fast-forward when an input is buffered).
    public var speed: Double = 1
    /// Where a level's voxel board comes from: a saved board file, or
    /// built on the spot. Called off the main thread.
    public var boardSource: @Sendable (Level) -> VoxelBoard = { VoxelBoardBuilder().build($0) }
    /// Called once per loaded board, on the first frame after it's installed
    /// (the board is on screen).
    public var onReady: (() -> Void)?
    /// Called whenever the camera is framed (after layout changes).
    public var onFraming: ((BoardFraming) -> Void)?
    /// What the renderer last drew at the board's center (the post-process
    /// probe), if known: the board counts as drawn once this differs from
    /// the empty scene.
    public var drawnColor: (() -> SIMD3<Float>?)?
    private var reportedReady = false
    /// Frames since the board was installed.
    private var framesSinceReady = 0
    /// Consecutive frames the probe has seen the board.
    private var drawnFrames = 0
    /// The backdrop's color (display RGB): what the probe sees before the
    /// board draws.
    private var backdropColor: Int?
    /// Called on the main thread when a board is installed, with its sky.
    public var onAtmosphere: ((Atmosphere) -> Void)?

    /// Camera pitch below the horizon (the study's 66°).
    public var pitchDegrees = Float(VoxelFraming.pitchDegrees) {
        didSet { frameCamera() }
    }

    /// How long the last board load (build or read, then mesh) took (diagnostics).
    public private(set) static var lastBakeSeconds: Double = 0

    private let camera = Entity()
    private var backdrop = ModelEntity()
    private var board = Entity()
    private var stage: BoardStage?
    /// View width / height.
    private var aspect: Float = 1
    /// Shares of the view's height covered by the HUD (top) and controls (bottom).
    private var viewport: (top: Float, bottom: Float) = (0, 0)
    /// How far south of the board's center the camera looks, tiles.
    private var cameraLift: Float = 0
    private var isReady = false
    private var loadGeneration = 0

    // Actors and their shadows.
    private var theseus: VoxelActorBody?
    private var minotaur: VoxelActorBody?
    private let blobShadow = BlobShadow()
    private var theseusShadow = ModelEntity()
    private var minotaurShadow = ModelEntity()
    private var theseusShadowExtent: Float = 0.5
    private var minotaurShadowExtent: Float = 0.6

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
        camera.components.set(OrthographicCameraComponent())
        root.addChild(camera)
        self.backdrop = ModelEntity(mesh: .generatePlane(width: 400, depth: 400), materials: [UnlitMaterial(color: .black)])
        backdrop.position = SIMD3(0, -2, 0)
        root.addChild(backdrop)
    }

    /// Whether a probed color at the board's center is the board: not the
    /// black of a frame drawn before the materials are ready, and not the
    /// backdrop `color` (display or linear, depending on the frame's
    /// format).
    static func isBoard(_ probe: SIMD3<Float>, backdrop color: Int) -> Bool {
        let display = SIMD3<Float>(Float((color >> 16) & 255), Float((color >> 8) & 255), Float(color & 255)) / 255
        let linear = VoxelColor.linear(color)
        let isBackdrop = min(simd_length(probe - display), simd_length(probe - linear)) < 0.03
        return !isBackdrop && max(probe.x, probe.y, probe.z) > 0.02
    }

    /// The color behind the board (display RGB).
    public func setBackdrop(_ color: Int) {
        backdropColor = color
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: UIColor(display: color))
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
        reportedReady = false
        framesSinceReady = 0
        drawnFrames = 0
        loadGeneration += 1
        current = nil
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
        frameCamera()

        let generation = loadGeneration
        let source = boardSource
        let prefetched = BoardPrefetch.take(stage.level)
        Task {
            let started = Date()
            let prepared: PreparedBoard =
                if let prefetched {
                    await prefetched.value
                } else {
                    await Task.detached(priority: .userInitiated) {
                        PreparedBoard(source(stage.level))
                    }.value
                }
            Self.lastBakeSeconds = Date().timeIntervalSince(started)
            guard generation == self.loadGeneration else {
                return
            }

            self.install(prepared, stage: stage)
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

    /// The view's aspect ratio (width / height) and the shares of its height
    /// that overlaid HUD (top) and controls (bottom) cover, for framing.
    public func setViewport(aspect: Float, top: Float = 0, bottom: Float = 0) {
        guard aspect.isFinite, aspect > 0 else {
            return
        }

        let viewport = (top: max(0, min(top, 0.45)), bottom: max(0, min(bottom, 0.45)))
        guard aspect != self.aspect || viewport != self.viewport else {
            return
        }

        self.aspect = aspect
        self.viewport = viewport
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
    /// The most one frame advances the animation clock, seconds.
    static let maximumStep = 1.0 / 30

    public func update(deltaTime rawDelta: Double) {
        // Ready once the board really is on screen: the rendered center
        // pixel is no longer the backdrop (RealityKit can draw frames without
        // a new board while its materials get ready). Without a probe
        // (post-process off), a few frames after install; never later than
        // about 3 s.
        if isReady, !reportedReady {
            framesSinceReady += 1
            let drawn: Bool =
                if let probe = drawnColor, let backdrop = backdropColor {
                    probe().map { Self.isBoard($0, backdrop: backdrop) } ?? false
                } else {
                    framesSinceReady >= 4
                }
            // Several frames in a row, so a single early frame doesn't count.
            drawnFrames = drawn ? drawnFrames + 1 : 0
            if drawnFrames >= 6 || framesSinceReady > 180 {
                reportedReady = true
                onReady?()
            }
        }
        guard isReady else {
            return
        }

        // One frame never advances more than 1/30 s, so a stalled frame
        // slows an animation down rather than skipping it to the end.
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

    private func buildActors(_ atmosphere: Atmosphere) {
        let lighting = VoxelLighting(atmosphere: atmosphere, lights: [])
        let theseus = VoxelActorBody(body: VoxelActors.theseus(), lighting: lighting)
        // The face and horns shrink toward the body as he rolls, then regrow.
        let minotaur = VoxelActorBody(body: VoxelActors.minotaur(), attachments: [
            (VoxelActors.minotaurFace(), SIMD3(6, 5, 12)),
            (VoxelActors.minotaurHorns(), SIMD3(6, 12, 6)),
        ], lighting: lighting)
        board.addChild(theseus.entity)
        board.addChild(minotaur.entity)
        self.theseus = theseus
        self.minotaur = minotaur

        let (theseusTexture, theseusExtent) = SoftTextures.blobShadow(size: ActorSize.theseus, shadow: blobShadow)
        let (minotaurTexture, minotaurExtent) = SoftTextures.blobShadow(size: ActorSize.minotaur, shadow: blobShadow)
        theseusShadowExtent = theseusExtent
        minotaurShadowExtent = minotaurExtent
        theseusShadow = ModelEntity(mesh: .generatePlane(width: 2, depth: 2), materials: [TextureFactory.material(theseusTexture, transparent: true)])
        minotaurShadow = ModelEntity(mesh: .generatePlane(width: 2, depth: 2), materials: [TextureFactory.material(minotaurTexture, transparent: true)])
        board.addChild(theseusShadow)
        board.addChild(minotaurShadow)
    }

    private func install(_ prepared: PreparedBoard, stage: BoardStage) {
        let voxels = prepared.board
        let scale = 1 / Float(VoxelScale.tile)
        // Voxel space to world: x east, y up from the floor, z south.
        let voxelRoot = Entity()
        voxelRoot.scale = SIMD3(repeating: scale)
        voxelRoot.position = SIMD3(
            -Float(voxels.boardOrigin.x) * scale,
            -Float(VoxelScale.floorY) * scale,
            -Float(voxels.boardOrigin.y) * scale - Float(voxels.height),
        )
        board.addChild(voxelRoot)
        if let entity = VoxelRender.entity(prepared.mesh) {
            voxelRoot.addChild(entity)
        }

        var piecePivots: [Int: Entity] = [:]
        for (index, piece) in voxels.pieces.enumerated() {
            let pivot = Entity()
            pivot.position = piece.pivot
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

        buildActors(voxels.atmosphere)
        setBackdrop(voxels.atmosphere.background)
        onAtmosphere?(voxels.atmosphere)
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

        let width = stage.geometry.width, height = stage.geometry.height
        let pitch = pitchDegrees * .pi / 180
        // Fit the width with room beside the board; on a tall board, fit the
        // board into the band between the HUD and the controls instead.
        // On a landscape TV the board takes at most `landscapeBand` of the
        // height, so scenery shows around it (the boards carry enough).
        let free = max(0.3, 1 - viewport.top - viewport.bottom)
        let band = aspect > 1 ? min(free, Float(VoxelFraming.landscapeBand)) : free
        let boardTall = Float(height) * sin(pitch) + 0.3
        var halfHeight = Float(VoxelFraming.viewWidth(width: width, height: height, aspect: Double(1 / aspect), band: Double(band))) / aspect / 2
        halfHeight = max(halfHeight, (boardTall + 0.4) / (2 * band))
        // Center the board in that band: shift the look-at point south so
        // the board rises on screen.
        let centerFromTop = viewport.top + free / 2
        let screenShift = (0.5 - centerFromTop) * 2 * halfHeight
        cameraLift = screenShift / sin(pitch)
        onFraming?(BoardFraming(x: Double(width) / 2, z: Double(height) / 2 + Double(cameraLift), halfWidth: Double(halfHeight * aspect)))
        var component = OrthographicCameraComponent()
        component.scaleDirection = .vertical
        component.scale = halfHeight
        component.near = 0.1
        component.far = 200
        camera.components.set(component)
        placeCamera(offset: .zero)
    }

    private func placeCamera(offset: SIMD2<Float>) {
        guard let stage else {
            return
        }

        let pitch = pitchDegrees * .pi / 180
        // Grid +z is north, so moving the target south is −z here.
        let target = BoardGeometry.world(stage.geometry.boardCenter + SIMD3(offset.x, 0, offset.y - cameraLift))
        let eye = target + SIMD3(0, sin(pitch), cos(pitch)) * 60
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
        minotaur.update(minotaurPose, attachmentScale: hornScale)

        place(theseusShadow, pose: theseusPose, extent: theseusShadowExtent)
        place(minotaurShadow, pose: minotaurPose, extent: minotaurShadowExtent)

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

        updateDeath(pose, stage: stage)
    }

    /// A piece's rest height: the pivot's y when it was installed.
    private func baseY(_ entity: Entity) -> Float {
        if let rest = entity.components[PieceRest.self] {
            return rest.y
        }
        entity.components.set(PieceRest(y: entity.position.y))
        return entity.position.y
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
        ambientTime += Double(dt)
        for animator in ambient {
            animator.update(time: ambientTime)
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

/// A piece's rest height under the voxel root.
private struct PieceRest: Component {
    var y: Float
}

/// A level's voxel board with its meshes, prepared off the main thread.
struct PreparedBoard: Sendable {
    let board: VoxelBoard
    let mesh: VoxelMesh
    let pieceMeshes: [VoxelMesh]

    init(_ board: VoxelBoard) {
        self.board = board
        let mesher = VoxelMesher(lighting: VoxelLighting(atmosphere: board.atmosphere, lights: board.lights), occluder: board.volume)
        self.mesh = mesher.mesh(board.volume)
        self.pieceMeshes = board.pieces.map { mesher.mesh($0.volume) }
    }
}

public extension UIColor {
    internal convenience init(_ rgb: SIMD3<Float>) {
        self.init(red: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: 1)
    }

    /// A `0xRRGGBB` display color.
    convenience init(display hex: Int) {
        self.init(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
