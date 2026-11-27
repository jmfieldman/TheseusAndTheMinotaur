//
//  BoardSceneController.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import RealityKit
import simd
import UIKit

/// The RealityKit board: builds a level's entities under ``root`` and plays
/// ``Choreography`` timelines on them, one frame at a time.
///
/// It's presentation only. It never decides anything about the game; the
/// play screen's model hands it choreographies built from `TurnRecord`s.
/// Flat, matte placeholder shading for now; the watercolor pass and biome
/// dressing come later (`docs/design/watercolor-rendering.md`).
@MainActor
public final class BoardSceneController {
    /// Everything in the scene, camera and lights included.
    public let root = Entity()
    /// Called with a cue's token when its choreography finishes.
    public var onFinished: ((Int) -> Void)?
    /// Playback rate (fast-forward when an input is buffered).
    public var speed: Double = 1

    /// Camera pitch above the horizon. The references are 70–90°
    /// (`docs/design/art-direction.md`); this is the slice's starting point.
    public var pitchDegrees: Float = 68 {
        didSet { frameCamera() }
    }

    private let camera = Entity()
    private var board = Entity()
    private var stage: BoardStage?
    private var aspect: Float = 1

    private var theseus = ModelEntity()
    private var minotaur = Entity()
    private var theseusMaterials: (normal: RealityKit.Material, stone: RealityKit.Material, hurt: RealityKit.Material)?
    private var theseusLook = TheseusLook.normal
    private var spikes: [Int: Entity] = [:]
    private var plates: [Int: Entity] = [:]
    private var linkedWalls: [(entity: Entity, tile: Int, bit: UInt8)] = []
    /// Smoothed 0…1 values: spike heights, plate presses, linked-wall heights.
    private var spikeLevels: [Int: Float] = [:]
    private var plateLevels: [Int: Float] = [:]
    private var wallLevels: [Float] = []

    private var current: (token: Int, choreography: Choreography)?
    private var time: Double = 0
    private var pose: BoardPose?

    public init() {
        camera.components.set(OrthographicCameraComponent())
        root.addChild(camera)
        addLights()
    }

    // MARK: Level

    /// Builds the scene for `level` and shows `choreography`'s first frame.
    public func load(_ stage: BoardStage) {
        board.removeFromParent()
        board = Entity()
        root.addChild(board)
        self.stage = stage
        spikes = [:]
        plates = [:]
        linkedWalls = []
        spikeLevels = [:]
        plateLevels = [:]
        current = nil
        buildGround(stage)
        buildFloor(stage)
        buildWalls(stage)
        buildFeatures(stage)
        buildActors()
        wallLevels = linkedWalls.map { _ in 1 }
        frameCamera()
    }

    /// Plays a choreography, replacing anything playing. Its token is passed
    /// to ``onFinished`` when it ends.
    public func play(_ choreography: Choreography, token: Int) {
        current = (token, choreography)
        time = 0
        apply(choreography.pose(at: 0), snap: pose == nil)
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

    /// Advances playback; call once per rendered frame.
    public func update(deltaTime: Double) {
        if let current {
            time += deltaTime * speed
            apply(current.choreography.pose(at: min(time, current.choreography.duration)), snap: false)
            if time >= current.choreography.duration {
                finishCurrent()
            }
        }
        smooth(deltaTime: Float(deltaTime * max(speed, 1)))
    }

    private func finishCurrent() {
        guard let current else {
            return
        }

        self.current = nil
        onFinished?(current.token)
    }

    // MARK: Camera and lights

    private func frameCamera() {
        guard let stage else {
            return
        }

        let pitch = pitchDegrees * .pi / 180
        // Doors put Theseus one tile outside the grid, so frame a tile of margin.
        let spanX = Float(stage.geometry.width) + 2.2
        let spanZ = Float(stage.geometry.height) + 2.2
        let visibleHeight = spanZ * sin(pitch) + BoardGeometry.wallHeight * cos(pitch)
        let height = max(visibleHeight, spanX / aspect)
        var component = OrthographicCameraComponent()
        component.scaleDirection = .vertical
        // `scale` is half the visible extent along `scaleDirection`.
        component.scale = height / 2
        component.near = 0.1
        component.far = 100
        camera.components.set(component)
        let distance: Float = 30
        let eye = SIMD3<Float>(0, sin(pitch), cos(pitch)) * distance
        camera.look(at: .zero, from: eye, relativeTo: nil)
    }

    private func addLights() {
        let key = DirectionalLight()
        key.light.intensity = 2600
        key.shadow = DirectionalLightComponent.Shadow(maximumDistance: 40, depthBias: 2)
        key.look(at: .zero, from: SIMD3(-4, 10, 6), relativeTo: nil)
        root.addChild(key)

        let fill = DirectionalLight()
        fill.light.intensity = 900
        fill.look(at: .zero, from: SIMD3(5, 6, -3), relativeTo: nil)
        root.addChild(fill)
    }

    // MARK: Building

    private func matte(_ color: UIColor) -> RealityKit.Material {
        SimpleMaterial(color: color, roughness: 0.92, isMetallic: false)
    }

    private func box(_ size: SIMD3<Float>, _ color: UIColor, at position: SIMD3<Float>, cornerRadius: Float = 0) -> ModelEntity {
        let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: cornerRadius), materials: [matte(color)])
        entity.position = position
        return entity
    }

    private func buildGround(_ stage: BoardStage) {
        let ground = ModelEntity(mesh: .generatePlane(width: 80, depth: 80), materials: [UnlitMaterial(color: BoardPalette.ground)])
        ground.position = SIMD3(0, -0.32, 0)
        board.addChild(ground)

        let w = Float(stage.geometry.width)
        let h = Float(stage.geometry.height)
        board.addChild(box(SIMD3(w + 0.5, 0.3, h + 0.5), BoardPalette.slab, at: SIMD3(0, -0.2, 0), cornerRadius: 0.05))
    }

    private func buildFloor(_ stage: BoardStage) {
        let level = stage.level
        for y in 0 ..< level.height {
            for x in 0 ..< level.width {
                let tile = Tile(x: x, y: y)
                let color =
                    if tile == level.exit.tile {
                        BoardPalette.exitTile
                    } else {
                        (x + y).isMultiple(of: 2) ? BoardPalette.floorDark : BoardPalette.floorLight
                    }
                board.addChild(box(SIMD3(0.98, 0.1, 0.98), color, at: stage.geometry.center(tile) - SIMD3(0, 0.05, 0)))
            }
        }

        // Thresholds outside the doors: a dark doorway in, a glowing step out.
        let entrance = box(SIMD3(0.8, 0.06, 0.8), BoardPalette.entrance, at: stage.geometry.outside(level.entrance) - SIMD3(0, 0.03, 0))
        board.addChild(entrance)
        let exit = ModelEntity(mesh: .generateBox(size: SIMD3(0.8, 0.06, 0.8)), materials: [UnlitMaterial(color: BoardPalette.exit)])
        exit.position = stage.geometry.outside(level.exit) - SIMD3(0, 0.03, 0)
        board.addChild(exit)
    }

    private func buildWalls(_ stage: BoardStage) {
        let level = stage.level
        let geometry = stage.geometry
        let linked = Set(level.features.links.map(\.edge))
        var posts = Set<SIMD2<Int>>()

        func segment(_ tile: Tile, _ side: Direction, color: UIColor) -> ModelEntity {
            let length = 1 - BoardGeometry.wallThickness
            let size: SIMD3<Float> =
                switch side {
                case .north, .south: SIMD3(length, BoardGeometry.wallHeight, BoardGeometry.wallThickness)
                case .east, .west: SIMD3(BoardGeometry.wallThickness, BoardGeometry.wallHeight, length)
                }
            let entity = box(size, color, at: geometry.edgeCenter(tile, side: side) + SIMD3(0, BoardGeometry.wallHeight / 2, 0))
            board.addChild(entity)
            for corner in Self.corners(tile, side) {
                posts.insert(corner)
            }
            return entity
        }

        // Interior walls, with plate-linked edges built separately so they can move.
        for edge in level.edges.interiorEdges {
            if linked.contains(edge) {
                let entity = segment(edge.tile, edge.side, color: BoardPalette.linkedWall)
                // Pivot from the floor so scaling lowers it into the ground.
                let pivot = Entity()
                pivot.position = geometry.edgeCenter(edge.tile, side: edge.side)
                board.addChild(pivot)
                entity.position = SIMD3(0, BoardGeometry.wallHeight / 2, 0)
                pivot.addChild(entity)
                linkedWalls.append((pivot, stage.compiled.tileIndex(edge.tile), edge.side.bit))
            } else if level.edges.hasWall(edge) {
                _ = segment(edge.tile, edge.side, color: BoardPalette.wall)
            }
        }

        // The boundary, open at the two doors.
        for y in 0 ..< level.height {
            for x in 0 ..< level.width {
                let tile = Tile(x: x, y: y)
                for side in level.boundarySides(of: tile) {
                    let door = Door(tile: tile, side: side)
                    if door == level.entrance || door == level.exit {
                        Self.corners(tile, side).forEach { posts.insert($0) }
                        continue
                    }
                    _ = segment(tile, side, color: BoardPalette.wall)
                }
            }
        }

        let w = Float(level.width)
        let h = Float(level.height)
        let postHeight = BoardGeometry.wallHeight + 0.03
        for post in posts {
            let position = SIMD3(Float(post.x) - w / 2, postHeight / 2, h / 2 - Float(post.y))
            let size = BoardGeometry.wallThickness + 0.03
            board.addChild(box(SIMD3(size, postHeight, size), BoardPalette.post, at: position))
        }

        // Medusa faces sit on the wall, looking into their tile.
        for face in level.features.medusas {
            let inward = -BoardGeometry.offset(face.side)
            let position = geometry.edgeCenter(face.tile, side: face.side) + inward * (BoardGeometry.wallThickness / 2 + 0.03) + SIMD3(0, BoardGeometry.wallHeight * 0.55, 0)
            let marker = ModelEntity(mesh: .generateSphere(radius: 0.09), materials: [matte(BoardPalette.medusa)])
            marker.position = position
            board.addChild(marker)
        }
    }

    /// The grid vertices at the two ends of a tile side, as (column, row)
    /// corner coordinates with (0, 0) at the board's south-west corner.
    private static func corners(_ tile: Tile, _ side: Direction) -> [SIMD2<Int>] {
        switch side {
        case .north: [SIMD2(tile.x, tile.y + 1), SIMD2(tile.x + 1, tile.y + 1)]
        case .south: [SIMD2(tile.x, tile.y), SIMD2(tile.x + 1, tile.y)]
        case .east: [SIMD2(tile.x + 1, tile.y), SIMD2(tile.x + 1, tile.y + 1)]
        case .west: [SIMD2(tile.x, tile.y), SIMD2(tile.x, tile.y + 1)]
        }
    }

    private func buildFeatures(_ stage: BoardStage) {
        let level = stage.level
        for tile in level.features.tiles(with: .spikes) {
            let index = stage.compiled.tileIndex(tile)
            let center = stage.geometry.center(tile)
            board.addChild(box(SIMD3(0.8, 0.012, 0.8), BoardPalette.spikeBase, at: center + SIMD3(0, 0.006, 0)))
            let cluster = Entity()
            cluster.position = center
            let cone = MeshResource.generateCone(height: 0.3, radius: 0.075)
            let material = SimpleMaterial(color: BoardPalette.spike, roughness: 0.35, isMetallic: true)
            for dx in [-0.24, 0, 0.24] as [Float] {
                for dz in [-0.24, 0, 0.24] as [Float] {
                    let spike = ModelEntity(mesh: cone, materials: [material])
                    spike.position = SIMD3(dx, 0.15, dz)
                    cluster.addChild(spike)
                }
            }
            board.addChild(cluster)
            spikes[index] = cluster
            spikeLevels[index] = 0
        }

        for tile in level.features.plates {
            let index = stage.compiled.tileIndex(tile)
            let plate = ModelEntity(mesh: .generateCylinder(height: 0.05, radius: 0.33), materials: [matte(BoardPalette.plate)])
            plate.position = stage.geometry.center(tile) + SIMD3(0, 0.025, 0)
            board.addChild(plate)
            plates[index] = plate
            plateLevels[index] = 0
        }
    }

    private func buildActors() {
        let normal = matte(BoardPalette.theseus)
        theseusMaterials = (normal, matte(BoardPalette.theseusStone), matte(BoardPalette.theseusHurt))
        theseus = ModelEntity(mesh: .generateBox(size: 0.44, cornerRadius: 0.07), materials: [normal])
        theseusLook = .normal
        board.addChild(theseus)

        minotaur = Entity()
        let body = box(SIMD3(0.62, 0.58, 0.62), BoardPalette.minotaur, at: SIMD3(0, 0.29, 0), cornerRadius: 0.08)
        minotaur.addChild(body)
        let hornMesh = MeshResource.generateCone(height: 0.26, radius: 0.06)
        for side in [-1, 1] as [Float] {
            let horn = ModelEntity(mesh: hornMesh, materials: [matte(BoardPalette.horn)])
            horn.position = SIMD3(side * 0.27, 0.62, 0.05)
            horn.orientation = simd_quatf(angle: -side * 0.6, axis: SIMD3(0, 0, 1))
            minotaur.addChild(horn)
        }
        board.addChild(minotaur)
    }

    // MARK: Posing

    private func apply(_ pose: BoardPose, snap: Bool) {
        self.pose = pose
        theseus.position = pose.theseus + SIMD3(0, 0.22, 0)
        minotaur.position = pose.minotaur
        applyFate(pose)
        if snap {
            smooth(deltaTime: 10)
        }
    }

    private func applyFate(_ pose: BoardPose) {
        guard let materials = theseusMaterials else {
            return
        }

        let p = pose.fateProgress
        var scale = SIMD3<Float>(repeating: 1)
        var look = TheseusLook.normal
        switch pose.fate {
        case .alive:
            break

        case .captured:
            scale = SIMD3(1 + 0.45 * p, 1 - 0.82 * p, 1 + 0.45 * p)
            theseus.position.y = pose.theseus.y + 0.22 * scale.y
            look = p > 0 ? .hurt : .normal

        case .impaled:
            scale = SIMD3(1, 1 - 0.3 * p, 1)
            theseus.position.y += 0.18 * p
            look = p > 0 ? .hurt : .normal

        case .petrified:
            look = p > 0.15 ? .stone : .normal

        case .escaped:
            scale = SIMD3(repeating: max(1 - p, 0.001))
        }
        theseus.scale = scale
        if look != theseusLook {
            theseusLook = look
            theseus.model?.materials =
                switch look {
                case .normal: [materials.normal]
                case .stone: [materials.stone]
                case .hurt: [materials.hurt]
                }
        }
    }

    private enum TheseusLook {
        case normal
        case stone
        case hurt
    }

    /// Eases spikes, plates and plate doors toward what the pose implies.
    private func smooth(deltaTime: Float) {
        guard let pose, let stage else {
            return
        }

        let rate = min(1, deltaTime * 16)
        for (index, cluster) in spikes {
            let target: Float = pose.raisedSpike == index ? 1 : 0
            let level = (spikeLevels[index] ?? 0) + (target - (spikeLevels[index] ?? 0)) * rate
            spikeLevels[index] = level
            cluster.position.y = -0.34 * (1 - level)
        }
        for (index, plate) in plates {
            let pressed = pose.theseusTile == index || pose.minotaurTile == index
            let target: Float = pressed ? 1 : 0
            let level = (plateLevels[index] ?? 0) + (target - (plateLevels[index] ?? 0)) * rate
            plateLevels[index] = level
            plate.position.y = 0.025 - 0.02 * level
        }
        guard !linkedWalls.isEmpty else {
            return
        }

        // Off the board (walking in or out), an actor stands on no plate:
        // ask the rules with the other actor's tile for both.
        let t = pose.theseusTile >= 0 ? pose.theseusTile : pose.minotaurTile
        let m = pose.minotaurTile >= 0 ? pose.minotaurTile : t
        for (i, wall) in linkedWalls.enumerated() {
            let closed = t >= 0 && m >= 0 ? stage.compiled.wallMask(wall.tile, theseus: t, minotaur: m) & wall.bit != 0 : stage.compiled.wallMasks[wall.tile] & wall.bit != 0
            let level = wallLevels[i] + ((closed ? 1 : 0) - wallLevels[i]) * rate
            wallLevels[i] = level
            wall.entity.scale = SIMD3(1, max(0.06, level), 1)
        }
    }
}
