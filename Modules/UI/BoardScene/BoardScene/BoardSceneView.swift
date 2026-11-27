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
    let watercolor: WatercolorStyle?
    let onFinished: (Int) -> Void

    @State private var controller = BoardSceneController()
    @State private var loadedStage: BoardStage?
    @State private var subscription: EventSubscription?
    @State private var watercolorControl = WatercolorControl()

    /// `watercolor` paints the frame (`nil` shows the plain SDL look).
    public init(cue: BoardCue?, speed: Double, watercolor: WatercolorStyle? = .standard, onFinished: @escaping (Int) -> Void) {
        self.cue = cue
        self.speed = speed
        self.watercolor = watercolor
        self.onFinished = onFinished
    }

    public var body: some View {
        RealityView { content in
            content.camera = .virtual
            // Installed once: setting it again later traps in RealityKit.
            content.renderingEffects.customPostProcessing = .effect(WatercolorEffect(control: watercolorControl))
            content.add(controller.root)
            let controller = controller
            subscription = content.subscribe(to: SceneEvents.Update.self) { event in
                let delta = event.deltaTime
                MainActor.assumeIsolated {
                    controller.update(deltaTime: delta)
                }
            }
        }
        .background(Color(red: Double(SceneLighting.background.x), green: Double(SceneLighting.background.y), blue: Double(SceneLighting.background.z)))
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
        .onChange(of: watercolor, initial: true) {
            watercolorControl.style = watercolor
            controller.setBackdrop(watercolor?.paper ?? SceneLighting.background)
        }
    }
}
