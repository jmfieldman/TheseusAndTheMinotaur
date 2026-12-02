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
import VoxelBoard

/// A level on its own (outside a biome map): a camera, the sky behind, and a
/// ``LevelLayer`` holding the level's whole voxel board (static scenery and
/// moving pieces) and its actors. The biome map embeds ``LevelLayer``s in
/// its own scene instead (`MapSceneController`).
@MainActor
public final class BoardSceneController {
    /// Everything in the scene, camera included.
    public let root = Entity()
    /// Called with a cue's token when its choreography finishes.
    public var onFinished: ((Int) -> Void)? {
        get { layer.onFinished }
        set { layer.onFinished = newValue }
    }

    /// Playback rate (fast-forward when an input is buffered).
    public var speed: Double {
        get { layer.speed }
        set { layer.speed = newValue }
    }

    /// Where a level's voxel board comes from: a saved board file, or
    /// built on the spot. Called off the main thread.
    public var boardSource: @Sendable (Level) -> VoxelBoard = { VoxelBoardBuilder().build($0) }
    /// Called on the main thread when a board is installed, with its sky.
    public var onAtmosphere: ((Atmosphere) -> Void)?

    private let layer = LevelLayer()
    private let camera = Entity()
    private let backdrop: ModelEntity
    private var stage: BoardStage?
    /// View width / height.
    private var aspect: Float = 1
    /// Shares of the view's height covered by the HUD (top) and controls (bottom).
    private var viewport: (top: Float, bottom: Float) = (0, 0)
    private var framing: BoardFraming?
    private var loadGeneration = 0

    public init() {
        camera.components.set(OrthographicCameraComponent())
        root.addChild(camera)
        self.backdrop = ModelEntity(mesh: .generatePlane(width: 400, depth: 400), materials: [UnlitMaterial(color: .black)])
        backdrop.position = SIMD3(0, -2, 0)
        root.addChild(backdrop)
        root.addChild(layer.root)
    }

    /// The color behind the board (display RGB).
    public func setBackdrop(_ color: Int) {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: UIColor(display: color))
        backdrop.model?.materials = [material]
    }

    // MARK: Level

    /// Builds the scene for a level. The board is meshed off the main
    /// thread; playback waits until it's ready.
    public func load(_ stage: BoardStage) {
        layer.reset()
        self.stage = stage
        loadGeneration += 1
        frameCamera()

        let generation = loadGeneration
        let source = boardSource
        Task {
            let prepared = await Task.detached(priority: .userInitiated) { PreparedBoard(source(stage.level)) }.value
            guard generation == self.loadGeneration else {
                return
            }

            self.layer.install(prepared, stage: stage, includeStatic: true)
            self.layer.addActors()
            self.setBackdrop(prepared.board.atmosphere.background)
            self.onAtmosphere?(prepared.board.atmosphere)
        }
    }

    /// Plays a choreography, replacing anything playing. Its token is passed
    /// to ``onFinished`` when it ends.
    public func play(_ choreography: Choreography, token: Int) {
        layer.play(choreography, token: token)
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

    /// Advances playback and effects; call once per rendered frame.
    public func update(deltaTime: Double) {
        layer.update(deltaTime: deltaTime)
        placeCamera()
    }

    // MARK: Camera

    private func frameCamera() {
        guard let stage else {
            return
        }

        let framing = BoardFraming.play(width: stage.geometry.width, height: stage.geometry.height, aspect: Double(aspect), top: Double(viewport.top), bottom: Double(viewport.bottom))
        self.framing = framing
        var component = OrthographicCameraComponent()
        component.scaleDirection = .horizontal
        component.scale = Float(framing.halfWidth)
        component.near = 0.1
        component.far = 200
        camera.components.set(component)
        placeCamera()
    }

    private func placeCamera() {
        guard let stage, let framing else {
            return
        }

        let pitch = Float(VoxelFraming.pitchDegrees) * .pi / 180
        // Board world: x east from the west edge, z south with the south
        // edge at 0, so the north edge is at −height.
        let shake = layer.shakeOffset
        let target = SIMD3(Float(framing.x) + shake.x, 0, Float(framing.z) - Float(stage.geometry.height) - shake.y)
        let eye = target + SIMD3(0, sin(pitch), cos(pitch)) * 60
        camera.look(at: target, from: eye, relativeTo: nil)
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
