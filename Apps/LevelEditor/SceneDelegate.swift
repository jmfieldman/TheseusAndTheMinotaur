//
//  SceneDelegate.swift
//  Copyright © 2026 Theseus.
//

import EditorSceneDelegation
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    /// All bootstrap lives in `EditorSceneDelegator`, inside the modules
    /// hierarchy, so this file stays a thin forwarder.
    let sceneDelegator = EditorSceneDelegator()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        sceneDelegator.scene(scene, willConnectTo: session, options: connectionOptions)
    }
}
