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

/// What covers the board view: heights in points of the HUD over its top
/// and the controls over its bottom. The camera keeps the board clear of
/// them, and the world fades into the sky under them.
public struct BoardInsets: Equatable, Sendable {
    public var top: CGFloat
    public var bottom: CGFloat

    public init(top: CGFloat = 0, bottom: CGFloat = 0) {
        self.top = top
        self.bottom = bottom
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
    let insets: BoardInsets
    let onFinished: (Int) -> Void
    let onReady: () -> Void
    let onFraming: (BoardFraming) -> Void

    @State private var controller = BoardSceneController()
    @State private var loadedStage: BoardStage?
    @State private var subscription: EventSubscription?
    @State private var postControl = VoxelPostControl()
    @State private var atmosphere: Atmosphere?
    @State private var size = CGSize(width: 1, height: 1)

    /// - Parameters:
    ///   - showsPost: glow and vignette (off shows the raw render).
    ///   - boardSource: where level boards come from (default: built on the spot).
    ///   - insets: the HUD and controls laid over the view.
    ///   - onReady: called once a loaded board has been drawn.
    public init(cue: BoardCue?, speed: Double, showsPost: Bool = true, boardSource: (@Sendable (Level) -> VoxelBoard)? = nil, insets: BoardInsets = BoardInsets(), onReady: @escaping () -> Void = {}, onFraming: @escaping (BoardFraming) -> Void = { _ in }, onFinished: @escaping (Int) -> Void) {
        self.cue = cue
        self.speed = speed
        self.showsPost = showsPost
        self.boardSource = boardSource
        self.insets = insets
        self.onFinished = onFinished
        self.onReady = onReady
        self.onFraming = onFraming
    }

    private var topShare: Float {
        Float(insets.top / max(size.height, 1))
    }

    private var bottomShare: Float {
        Float(insets.bottom / max(size.height, 1))
    }

    private func applyPost() {
        guard showsPost, let atmosphere else {
            postControl.style = showsPost ? VoxelPostStyle() : nil
            return
        }

        // Fade under most of the HUD and a little over half of the controls.
        postControl.style = VoxelPostStyle(atmosphere: atmosphere, fadeTop: topShare * 0.85, fadeBottom: bottomShare * 0.6)
    }

    private func applyViewport() {
        controller.onFraming = onFraming
        controller.setViewport(aspect: Float(size.width / max(size.height, 1)), top: topShare, bottom: bottomShare)
        applyPost()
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
        } action: { newSize in
            size = newSize
            applyViewport()
        }
        .onChange(of: insets) {
            applyViewport()
        }
        .onChange(of: cue?.token, initial: true) {
            controller.onFinished = onFinished
            controller.onReady = onReady
            controller.onFraming = onFraming
            controller.drawnColor = { [postControl] in postControl.probe }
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
