//
//  SceneDelegate.swift
//  Copyright © 2026 Theseus.
//

import GameSceneDelegation
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    /// All bootstrap lives in `GameSceneDelegator`, inside the modules
    /// hierarchy, so this file stays a thin forwarder.
    let sceneDelegator = GameSceneDelegator()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        sceneDelegator.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        sceneDelegator.sceneDidEnterBackground(scene)
    }
}
