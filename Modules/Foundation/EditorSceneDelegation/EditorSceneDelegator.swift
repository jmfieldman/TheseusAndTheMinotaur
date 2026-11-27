//
//  EditorSceneDelegator.swift
//  Copyright © 2026 Theseus.
//

import AppEnvironment
import Foundation
import Inject
import Injection
import LevelEditorUI
import Logging
import UIKit

/// The level editor's real bootstrap. `SceneDelegate` in the app target
/// forwards here, so this is the one place that knows every top-level module.
@MainActor
public final class EditorSceneDelegator {
    var window: UIWindow?

    public init() {}

    public func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else {
            return
        }

        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" {
            return
        }

        #if DEBUG
        InjectionManager.detectResolutionCycles = true
        #endif
        let environment = AppEnvironment.live()
        InjectionManager.register(AppEnvironment.self) { environment }
        InjectionManager.registerInjections()
        BuilderManager.registerBuilders()
        Log(.system, .info, "Levels folder: \(environment.levelsDirectory.path)")

        windowScene.sizeRestrictions?.minimumSize = CGSize(width: 1360, height: 900)
        #if targetEnvironment(macCatalyst)
        windowScene.titlebar?.titleVisibility = .hidden
        windowScene.titlebar?.toolbar = nil
        #endif

        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = LevelWorkspaceScreenBuilder().build()
        window?.makeKeyAndVisible()
        InjectionManager.activateInjections()
    }
}
