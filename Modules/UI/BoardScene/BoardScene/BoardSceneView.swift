//
//  BoardSceneView.swift
//  Copyright © 2026 Theseus.
//

import LevelModel
import RealityKit
import SwiftUI
import VoxelBoard

/// A choreography to play, tagged so the screen model can tell which one
/// finished.
public struct BoardCue: Equatable, Sendable {
    public let token: Int
    public let stage: BoardStage
    public let choreography: Choreography

    public init(token: Int, stage: BoardStage, choreography: Choreography) {
        self.token = token
        self.stage = stage
        self.choreography = choreography
    }
}

/// The orthographic RealityKit board as a SwiftUI view. It renders through
/// its own camera (`content.camera = .virtual`), so it works the same on
/// iOS and tvOS.
public struct BoardSceneView: View {
    let cue: BoardCue?
    let speed: Double
    let showsPost: Bool
    let boardSource: (@Sendable (Level) -> VoxelBoard)?
    let onFinished: (Int) -> Void

    @State private var controller = BoardSceneController()
    @State private var loadedStage: BoardStage?
    @State private var subscription: EventSubscription?
    @State private var postControl = VoxelPostControl()
    @State private var atmosphere: Atmosphere?

    /// - Parameters:
    ///   - showsPost: glow and vignette (off shows the raw render).
    ///   - boardSource: where level boards come from (default: built on the spot).
    public init(cue: BoardCue?, speed: Double, showsPost: Bool = true, boardSource: (@Sendable (Level) -> VoxelBoard)? = nil, onFinished: @escaping (Int) -> Void) {
        self.cue = cue
        self.speed = speed
        self.showsPost = showsPost
        self.boardSource = boardSource
        self.onFinished = onFinished
    }

    private func applyPost() {
        postControl.style = showsPost ? atmosphere.map(VoxelPostStyle.init(atmosphere:)) ?? VoxelPostStyle() : nil
    }

    public var body: some View {
        RealityView { content in
            content.camera = .virtual
            // Installed once: setting it again later traps in RealityKit.
            content.renderingEffects.customPostProcessing = .effect(VoxelPostEffect(control: postControl))
            content.add(controller.root)
            let controller = controller
            subscription = content.subscribe(to: SceneEvents.Update.self) { event in
                let delta = event.deltaTime
                MainActor.assumeIsolated {
                    controller.update(deltaTime: delta)
                }
            }
        }
        .background(Color(uiColor: UIColor(display: atmosphere?.background ?? 0x0D0D10)))
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            controller.setAspect(Float(size.width / max(size.height, 1)))
        }
        .onChange(of: cue?.token, initial: true) {
            controller.onFinished = onFinished
            controller.onAtmosphere = { atmosphere = $0 }
            if let boardSource {
                controller.boardSource = boardSource
            }
            guard let cue else {
                return
            }

            if loadedStage != cue.stage {
                controller.load(cue.stage)
                loadedStage = cue.stage
            }
            controller.play(cue.choreography, token: cue.token)
        }
        .onChange(of: speed, initial: true) {
            controller.speed = speed
        }
        .onChange(of: showsPost, initial: true) {
            applyPost()
        }
        .onChange(of: atmosphere) {
            applyPost()
        }
    }
}
