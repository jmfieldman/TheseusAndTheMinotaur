//
//  BoardSceneView.swift
//  Copyright © 2026 Theseus.
//

import RealityKit
import SwiftUI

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
    let onFinished: (Int) -> Void

    @State private var controller = BoardSceneController()
    @State private var loadedStage: BoardStage?
    @State private var subscription: EventSubscription?

    public init(cue: BoardCue?, speed: Double, onFinished: @escaping (Int) -> Void) {
        self.cue = cue
        self.speed = speed
        self.onFinished = onFinished
    }

    public var body: some View {
        RealityView { content in
            content.camera = .virtual
            content.add(controller.root)
            let controller = controller
            subscription = content.subscribe(to: SceneEvents.Update.self) { event in
                let delta = event.deltaTime
                MainActor.assumeIsolated {
                    controller.update(deltaTime: delta)
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            controller.setAspect(Float(size.width / max(size.height, 1)))
        }
        .onChange(of: cue?.token, initial: true) {
            controller.onFinished = onFinished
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
    }
}
